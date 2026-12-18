import Foundation
import WebKit

/// One toggle/picker control from the web backend: current value plus whether
/// the connected chipset supports writing it.
struct NativeControl: Decodable {
    let supported: Bool
    let value: Value

    enum Value: Decodable, Hashable {
        case bool(Bool)
        case number(Double)
        case string(String)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Bool.self) {
                self = .bool(value)
            } else if let value = try? container.decode(Double.self) {
                self = .number(value)
            } else {
                self = .string(try container.decode(String.self))
            }
        }

        var boolValue: Bool? {
            if case .bool(let value) = self { return value }
            return nil
        }

        var numberValue: Double? {
            if case .number(let value) = self { return value }
            return nil
        }

        var stringValue: String? {
            if case .string(let value) = self { return value }
            return nil
        }
    }
}

/// Decoded mirror of the snapshot posted by src/native/hostBridge.tsx.
struct NativeSnapshot: Decodable {
    let ready: Bool
    let connecting: String?
    let connected: Bool
    let kind: String?
    let chipset: String?
    let chipLabel: String?
    let modelName: String?
    let firmware: String?
    let sdk: String?
    let mac: String?
    let anc: NativeAnc?
    let ancSceneKind: String?
    let controls: [String: NativeControl]?
    let eq: NativeEq?
    let eqEditor: NativeEqEditor?
    let identity: NativeIdentity?
    let dumpPresets: [NativeDumpPreset]?
    let battery: BatteryLevels?
    let batteryCharging: BatteryCharging?
    let batteryUpdatedAt: Double
    let connectError: String?
    let connectFailure: String?
    let logs: [NativeLogLine]
    let toasts: [NativeToast]
    let pending: [String: Bool]
    let fotaLock: Bool
    let tab: String

    /// Huilian reports its off state as "wind"; the bridge normalises to "off".
    var ancMode: String? { anc?.mode }

    struct NativeAnc: Decodable {
        let mode: String?
        let supported: Bool
        let adaptiveSupported: Bool
    }

    struct NativeEq: Decodable {
        struct Preset: Decodable, Identifiable {
            let id: Int
            let label: String
        }

        let presets: [Preset]
        let current: Int?
    }

    struct NativeEqBand: Decodable {
        let freq: Double
        let gain: Double
        let q: Double
        let type: String
        let enabled: Bool
    }

    struct NativeIdentity: Decodable {
        let btName: String?
        let nameMismatch: Bool
        let serial: String?
        let serialLeft: String?
        let serialRight: String?
    }

    struct NativeDumpPreset: Decodable, Identifiable {
        let id: String
        let label: String
        let description: String
        let startAddr: Double
        let length: Double
    }

    struct NativeEqEditor: Decodable {
        struct Preset: Decodable, Identifiable {
            let id: String
            let name: String
            let description: String
            let gains: [Double]
        }

        let name: String
        let bands: [NativeEqBand]
        let presets: [Preset]
    }

    struct BatteryLevels: Decodable {
        let left: Int?
        let right: Int?
        let `case`: Int?
        let hasLR: Bool
        let primary: Int?
        let partner: Int?
    }

    struct BatteryCharging: Decodable {
        let left: Bool?
        let right: Bool?
        let `case`: Bool?
    }

    struct NativeLogLine: Decodable, Identifiable {
        var id: String { "\(ts)-\(dir)-\(cmd)-\(hex)" }
        let ts: Double
        let dir: String
        let cmd: Int
        let hex: String
    }

    struct NativeToast: Decodable, Identifiable {
        let id: Int
        let tone: String
        let title: String
        let body: String?
    }
}

struct NativeDumpProgress: Decodable {
    let pagesRead: Int?
    let pagesTotal: Int?
    let bytesRead: Int?
    let bytesTotal: Int?
    let percent: Double?

    var fraction: Double {
        if let percent { return min(1, max(0, percent / 100)) }
        guard let read = pagesRead, let total = pagesTotal, total > 0 else { return 0 }
        return min(1, Double(read) / Double(total))
    }
}

/// Owns the hidden WKWebView that runs Studio. The web app remains the backend: it holds
/// the session, RACE protocol and BLE transport; SwiftUI only drives and observes it.
@MainActor
final class StudioBackend: NSObject, ObservableObject, WKScriptMessageHandler {
    @Published var snapshot: NativeSnapshot?

    /// Picks shown before the buds confirm them (ANC mode, EQ preset), keyed by control. Shown at once; the spinner
    /// follows only if the buds take a moment; a newer pick on the same key wins.
    @Published var picks: [String: String] = [:]
    @Published var pickSpinning: Set<String> = []
    private var pickGeneration: [String: Int] = [:]

    func pick(_ key: String, _ id: String, send: @escaping () async -> Bool, confirmed: @escaping () -> Bool) {
        let token = (pickGeneration[key] ?? 0) + 1
        pickGeneration[key] = token
        picks[key] = id
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            if pickGeneration[key] == token, picks[key] != nil { pickSpinning.insert(key) }
        }
        Task { @MainActor in
            let accepted = await send()
            // The buds refused the command: show the old value again at once.
            if !accepted {
                guard pickGeneration[key] == token else { return }
                picks[key] = nil
                pickSpinning.remove(key)
                return
            }
            for _ in 0..<30 {
                if confirmed() { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard pickGeneration[key] == token else { return }
            picks[key] = nil
            pickSpinning.remove(key)
        }
    }
    @Published var isReady = false
    /// The error the user dismissed with the banner's X. Errors from the web bridge live in the
    /// snapshot, so clearing `lastError` alone never hides them.
    @Published var dismissedError: String?
    @Published var lastError: String? {
        didSet { if lastError != nil { dismissedError = nil } }
    }
    /// Progress of a running flash dump (pagesRead/pagesTotal posted by the bridge).
    @Published var dumpProgress: NativeDumpProgress?

    private let webView: WKWebView
    private let ble: BleBridge
    private var pendingCalls: [Int: CheckedContinuation<Any?, Error>] = [:]
    private var sequence = 0

    override init() {
        // Phase 1: build everything that does not touch `self`.
        let config = WKWebViewConfiguration()
        let scripts = WKUserContentController()
        let ble = BleBridge()
        scripts.add(ble, name: "ble")
        if let url = Bundle.main.url(forResource: "webble-polyfill", withExtension: "js"),
           let source = try? String(contentsOf: url, encoding: .utf8) {
            scripts.addUserScript(WKUserScript(source: source,
                                               injectionTime: .atDocumentStart,
                                               forMainFrameOnly: true))
        }
        config.userContentController = scripts
        config.setURLSchemeHandler(StudioSchemeHandler(), forURLScheme: StudioSchemeHandler.scheme)

        let view = WKWebView(frame: .zero, configuration: config)
        view.isInspectable = true

        self.webView = view
        self.ble = ble
        super.init()

        // Phase 2: handlers that capture `self`, then load.
        scripts.add(self, name: "nativeUI")
        ble.attach(webView: view)
        view.load(URLRequest(url: URL(string: "\(StudioSchemeHandler.scheme)://studio/index.html")!))
    }

    nonisolated func userContentController(_ userContentController: WKUserContentController,
                                            didReceive message: WKScriptMessage) {
        guard message.name == "nativeUI" else { return }
        Task { @MainActor in self.receive(message.body) }
    }

    private func receive(_ body: Any) {
        guard let dict = body as? [String: Any], let type = dict["type"] as? String else { return }
        switch type {
        case "ready":
            isReady = true
            syncLocale()
        case "snapshot":
            guard let payload = dict["payload"],
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let decoded = try? JSONDecoder().decode(NativeSnapshot.self, from: data) else { return }
            let wasConnected = snapshot?.connected == true
            // A new bridge error should reappear even if the user dismissed the previous one.
            if decoded.connectError != snapshot?.connectError { dismissedError = nil }
            snapshot = decoded
            // After a reconnect the buds play their stored slot; the Personal Tuning layer goes out again.
            if decoded.connected, !wasConnected {
                Task { await resendTuning() }
            }
        case "dumpProgress":
            guard let payload = dict["payload"],
                  let data = try? JSONSerialization.data(withJSONObject: payload),
                  let progress = try? JSONDecoder().decode(NativeDumpProgress.self, from: data) else { return }
            dumpProgress = progress
        case "callResult":
            guard let id = dict["id"] as? Int, let continuation = pendingCalls.removeValue(forKey: id) else { return }
            if dict["ok"] as? Bool == true {
                continuation.resume(returning: dict["value"])
            } else {
                let message = dict["error"] as? String ?? L10n.t("Studio command failed", language: L10n.current)
                continuation.resume(throwing: NSError(domain: "AirRepsStudio", code: 1,
                                                      userInfo: [NSLocalizedDescriptionKey: message]))
            }
        default:
            break
        }
    }

    /// Keep the hidden web backend on the same language as the native shell.
    func syncLocale() {
        let locale = L10n.current == .chinese ? "zh" : "en"
        let script = "window.dispatchEvent(new CustomEvent('airreps:locale', { detail: { locale: '\(locale)' } }));"
        webView.evaluateJavaScript(script) { _, _ in }
    }

    /// Personal Tuning rides on the live curve, so after a reconnect it goes out again on top of the curve the
    /// bridge has stored. A short pause lets the connection settle before the first live command.
    private func resendTuning() async {
        guard PersonalTuningStore.isEnabled(for: tuningKey),
              let base = snapshot?.eqEditor?.bands.map(\.gain),
              base.count == HearingProfile.bandFrequencies.count else { return }
        try? await Task.sleep(for: .milliseconds(800))
        guard snapshot?.connected == true else { return }
        let curve = PersonalTuningStore.load(for: tuningKey)?.applied(to: base) ?? base
        await setEqPreview(curve)
    }

    /// Call one of window.__airrepsNative's methods and await its result (nil for void actions).
    @discardableResult
    private func call(_ name: String, _ args: [Any] = []) async throws -> Any? {
        sequence += 1
        let id = sequence
        let argsJSON = (try? JSONSerialization.data(withJSONObject: args)) ?? Data("[]".utf8)
        let argsJS = String(data: argsJSON, encoding: .utf8) ?? "[]"
        let script = """
        (function(){
          var id = \(id);
          var p;
          try {
            p = window.__airrepsNative && window.__airrepsNative.call("\(name)", \(argsJS));
            if (!p) throw new Error('Studio backend is not ready yet');
          } catch (e) { p = Promise.reject(e); }
          Promise.resolve(p).then(function(v){
            window.webkit.messageHandlers.nativeUI.postMessage({type:'callResult', id:id, ok:true,
              value: (v === undefined || v === null) ? null : v});
          }).catch(function(e){
            window.webkit.messageHandlers.nativeUI.postMessage({type:'callResult', id:id, ok:false,
              error: String(e && e.message ? e.message : e)});
          });
        })()
        """

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any?, Error>) in
            pendingCalls[id] = continuation
            webView.evaluateJavaScript(script) { _, error in
                Task { @MainActor in
                    if let error, self.pendingCalls.removeValue(forKey: id) != nil {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
        return ()
    }

    func connect(_ kind: String) async {
        do { try await call("connect", [kind]) } catch { lastError = error.localizedDescription }
    }

    func disconnect() async {
        do { try await call("disconnect") } catch { lastError = error.localizedDescription }
    }

    func refreshBattery() async {
        do { try await call("refreshBattery") } catch { lastError = error.localizedDescription }
    }

    func findBuds(_ enable: Bool, target: String = "both", blink: Bool = false) async {
        do { try await call("findBuds", [enable, target, blink]) } catch { lastError = error.localizedDescription }
    }

    /// Returns false when the buds did not accept the command, so the caller can revert what it showed.
    @discardableResult
    func setAncMode(_ mode: String) async -> Bool {
        do { try await call("setAncMode", [mode]); return true } catch { lastError = error.localizedDescription; return false }
    }

    @discardableResult
    func setEqPreset(_ id: Int) async -> Bool {
        do { try await call("setEqPreset", [id]); return true } catch { lastError = error.localizedDescription; return false }
    }

    @discardableResult
    func setControl(_ key: String, _ value: NativeControl.Value) async -> Bool {
        let argument: Any
        switch value {
        case .bool(let bool): argument = bool
        case .number(let number): argument = number
        case .string(let string): argument = string
        }
        do { try await call("setControl", [key, argument]); return true } catch { lastError = error.localizedDescription; return false }
    }

    /// Write the 10-band parametric EQ gains (dB) and preview them live on the buds.
    func setEqBands(_ gains: [Double]) async {
        do { try await call("setEqBands", [gains]) } catch { lastError = error.localizedDescription }
    }

    /// Apply curve gains live without changing the stored curve: the hearing test's flat curve and the
    /// Personal Tuning layer go out this way, so the user's saved curve keeps.
    func setEqPreview(_ gains: [Double]) async {
        do { try await call("setEqPreview", [gains]) } catch { lastError = error.localizedDescription }
    }

    /// Persist the current curve to a flash slot (1...4) and activate it.
    @discardableResult
    func saveEqSlot(_ slot: Int) async -> Bool {
        do {
            try await call("saveEqSlot", [slot])
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func exportEqShareCode() async -> String? {
        do { return try await call("exportEqShareCode") as? String }
        catch { lastError = error.localizedDescription; return nil }
    }

    /// Import an `AIRREPS-EQ1:` code (or AutoEQ text); returns the curve name.
    func importEqShareCode(_ code: String) async -> String? {
        do {
            let value = try await call("importEqShareCode", [code]) as? [String: Any]
            return value?["name"] as? String
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Write the Bluetooth name stored on the buds (1–32 UTF-8 bytes).
    func setBluetoothName(_ name: String) async {
        do { try await call("setBluetoothName", [name]) } catch { lastError = error.localizedDescription }
    }

    /// Write a serial: "case" on YFY/HR, or per-bud on HR.
    func setSerial(_ which: String, _ value: String) async {
        do { try await call("setSerial", [which, value]) } catch { lastError = error.localizedDescription }
    }

    /// Read one NVKEY by id; returns the value as hex, or nil when the key is empty.
    func readNvkey(_ key: Int) async -> String? {
        do { return try await call("readNvkey", [key]) as? String }
        catch { lastError = error.localizedDescription; return nil }
    }

    /// Write NVKEY bytes (hex) with optional partner relay; returns the partner outcome.
    func writeNvkey(_ key: Int, hex: String, relay: Bool) async -> (ok: Bool, partner: String)? {
        do {
            let value = try await call("writeNvkey", [key, hex, relay]) as? [String: Any]
            guard let ok = value?["ok"] as? Bool else { return nil }
            return (ok, value?["partner"] as? String ?? "no-partner")
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// Read a flash region (read-only); returns the bytes as base64.
    func dumpFlash(startAddr: Int, length: Int) async -> Data? {
        do {
            guard let base64 = try await call("dumpFlash", [startAddr, length]) as? String else { return nil }
            return Data(base64Encoded: base64)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func abortDump() async {
        do { try await call("abortDump") } catch {}
    }

    /// The supported-models catalog from the web backend.
    func getModelsRaw() async throws -> [NativeModel] {
        let value = try await call("getModels")
        guard let array = value as? [[String: Any]] else { return [] }
        let data = try JSONSerialization.data(withJSONObject: array)
        return try JSONDecoder().decode([NativeModel].self, from: data)
    }

    /// Capture the buds' settings as the web Studio's JSON backup.
    func exportSettingsBackup() async -> String? {
        do { return try await call("exportSettingsBackup") as? String }
        catch { lastError = error.localizedDescription; return nil }
    }

    /// Restore a backup; returns per-item counts.
    func restoreSettingsBackup(_ json: String) async -> (restored: Int, unchanged: Int, skipped: Int)? {
        do {
            let value = try await call("restoreSettingsBackup", [json]) as? [String: Any]
            guard let restored = value?["restored"] as? Int else { return nil }
            return (restored, value?["unchanged"] as? Int ?? 0, value?["skipped"] as? Int ?? 0)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func clearLogs() async {
        do { try await call("clearLogs") } catch { lastError = error.localizedDescription }
    }

    func dismissToast(_ id: Int) async {
        do { try await call("dismissToast", [id]) } catch { lastError = error.localizedDescription }
    }
}

extension StudioBackend {
    /// Personal Tuning storage key for the connected pair (both bud serials); nil before a device reports them.
    var tuningKey: String? {
        PersonalTuningStore.deviceKey(serialLeft: snapshot?.identity?.serialLeft, serialRight: snapshot?.identity?.serialRight)
    }
}
