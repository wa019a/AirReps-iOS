import CoreBluetooth
import Foundation
import UIKit
import WebKit

/// Native CoreBluetooth side of the navigator.bluetooth polyfill (src/native/webble-polyfill.js).
/// Each JS call arrives as `{id, op, ...}` and is answered with `webbleNative.resolve/reject`.
/// Device events go out through `webbleNative.event`. Binary data is base64 in both directions.
final class BleBridge: NSObject, WKScriptMessageHandler, CBCentralManagerDelegate, CBPeripheralDelegate {
    private weak var webView: WKWebView?
    private var central: CBCentralManager!

    private var peripherals: [UUID: CBPeripheral] = [:]
    /// Services requested through optionalServices, keyed by device id.
    private var wantedServices: [UUID: Set<CBUUID>] = [:]
    /// Pending connect / discovery completion per device.
    private var connectJobs: [UUID: ConnectJob] = [:]
    /// Serialized GATT operations per device (one in flight at a time).
    private var queues: [UUID: [GattOp]] = [:]
    private var inFlight: [UUID: GattOp] = [:]

    private var scanning: ScanJob?
    private var waitingForWriteWithoutResponse: [UUID: GattOp] = [:]

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func attach(webView: WKWebView) { self.webView = webView }

    // MARK: - Jobs

    private struct ScanJob {
        let id: Int
        let filters: [[String: Any]]
        let acceptAll: Bool
        let optional: [CBUUID]
        var found: [UUID: (name: String, services: [CBUUID], rssi: Int)] = [:]
    }

    private struct ConnectJob {
        let requestId: Int
        var pendingServices: Int = 0
        var discovered: [[String: Any]] = []
    }

    private enum GattKind {
        case read
        case write(Data, withResponse: Bool)
        case notify(Bool)
    }

    private struct GattOp {
        let requestId: Int
        let deviceId: UUID
        let serviceUUID: CBUUID
        let charUUID: CBUUID
        let kind: GattKind
        var remaining: [Data] = []
    }

    // MARK: - JS -> native

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let id = body["id"] as? Int,
              let op = body["op"] as? String else { return }
        switch op {
        case "requestDevice":
            requestDevice(id: id, body: body)
        case "gattConnect":
            withDevice(id, body) { gattConnect(requestId: id, deviceId: $0) }
        case "gattDisconnect":
            withDevice(id, body) { central.cancelPeripheralConnection(peripherals[$0]!) }
            resolve(id, [:])
        case "readValue":
            enqueueGatt(id: id, body: body, kind: .read)
        case "writeValue":
            guard let b64 = body["data"] as? String, let data = Data(base64Encoded: b64) else {
                return reject(id, "writeValue needs base64 data", name: "TypeError")
            }
            let withResponse = (body["withResponse"] as? Bool) ?? true
            enqueueGatt(id: id, body: body, kind: .write(data, withResponse: withResponse))
        case "startNotifications":
            enqueueGatt(id: id, body: body, kind: .notify(true))
        case "stopNotifications":
            enqueueGatt(id: id, body: body, kind: .notify(false))
        default:
            reject(id, "unsupported op \(op)", name: "NotSupportedError")
        }
    }

    private func deviceId(_ body: [String: Any]) -> UUID? {
        (body["deviceId"] as? String).flatMap(UUID.init(uuidString:))
    }

    private func withDevice(_ id: Int, _ body: [String: Any], _ run: (UUID) -> Void) {
        guard let uuid = deviceId(body), peripherals[uuid] != nil else {
            return reject(id, "unknown device", name: "NotFoundError")
        }
        run(uuid)
    }

    // MARK: - requestDevice (scan, then a native picker, like the Web Bluetooth dialog)

    private func requestDevice(id: Int, body: [String: Any]) {
        guard central.state == .poweredOn else {
            return reject(id, "Bluetooth is off or unavailable", name: "NotAvailableError")
        }
        let acceptAll = (body["acceptAllDevices"] as? Bool) ?? false
        let filters = (body["filters"] as? [[String: Any]]) ?? []
        let optional = ((body["optionalServices"] as? [String]) ?? []).map { CBUUID(string: $0) }
        if scanning != nil { scanning = nil; central.stopScan() }
        scanning = ScanJob(id: id, filters: filters, acceptAll: acceptAll, optional: optional)
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        // A short scan is enough for the picker; devices show up in a few seconds.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.finishScan() }
    }

    private func finishScan() {
        guard let job = scanning else { return }
        scanning = nil
        central.stopScan()

        let matches = job.found.filter { _, info in
            !info.name.isEmpty &&
            (job.acceptAll || job.filters.contains { matchesFilter($0, name: info.name, services: info.services) })
        }
        guard !matches.isEmpty else {
            return reject(job.id, "No matching Bluetooth devices were found.", name: "NotFoundError")
        }
        let sorted = matches.sorted { $0.value.rssi > $1.value.rssi }
        presentPicker(job: job, devices: sorted.map { ($0.key, $0.value.name, $0.value.rssi) })
    }

    private func matchesFilter(_ f: [String: Any], name: String, services: [CBUUID]) -> Bool {
        if let n = f["name"] as? String, n != name { return false }
        if let p = f["namePrefix"] as? String, !name.hasPrefix(p) { return false }
        if let svc = f["services"] as? [String], !svc.isEmpty {
            let wanted = Set(svc.map { CBUUID(string: $0) })
            if wanted.isDisjoint(with: services) { return false }
        }
        return true
    }

    private func presentPicker(job: ScanJob, devices: [(UUID, String, Int)]) {
        let alert = UIAlertController(title: L10n.t("Choose a device", language: L10n.current), message: nil, preferredStyle: .actionSheet)
        for (uuid, name, rssi) in devices {
            let title = name + "  (\(rssi) dBm)"
            alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                guard let self else { return }
                self.wantedServices[uuid, default: []].formUnion(job.optional)
                self.resolve(job.id, ["id": uuid.uuidString, "name": name])
            })
        }
        alert.addAction(UIAlertAction(title: L10n.t("Cancel", language: L10n.current), style: .cancel) { [weak self] _ in
            self?.reject(job.id, "User cancelled the device picker.", name: "NotFoundError")
        })
        topViewController()?.present(alert, animated: true)
    }

    private func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    // MARK: - Connect and discover

    private func gattConnect(requestId: Int, deviceId: UUID) {
        guard let p = peripherals[deviceId] else { return reject(requestId, "unknown device", name: "NotFoundError") }
        connectJobs[deviceId] = ConnectJob(requestId: requestId)
        p.delegate = self
        central.connect(p, options: nil)
        // Without this, a bud that never answers leaves the page stuck on "Searching…".
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.connectJobs[deviceId]?.requestId == requestId else { return }
            self.connectJobs[deviceId] = nil
            self.central.cancelPeripheralConnection(p)
            self.reject(requestId, "Timed out connecting to the earbuds. Keep them close and try again.", name: "TimeoutError")
        }
    }

    private func discoverAfterConnect(_ p: CBPeripheral) {
        let wanted = Array(wantedServices[p.identifier] ?? [])
        p.discoverServices(wanted.isEmpty ? nil : wanted)
    }

    // MARK: - GATT operations (serialized per device)

    private func enqueueGatt(id: Int, body: [String: Any], kind: GattKind) {
        guard let uuid = deviceId(body), peripherals[uuid] != nil,
              let svc = (body["serviceUuid"] as? String).map({ CBUUID(string: $0) }),
              let chr = (body["charUuid"] as? String).map({ CBUUID(string: $0) }) else {
            return reject(id, "unknown device, service or characteristic", name: "NotFoundError")
        }
        var op = GattOp(requestId: id, deviceId: uuid, serviceUUID: svc, charUUID: chr, kind: kind)
        if case .write(let data, _) = kind {
            op.remaining = chunk(data, to: peripherals[uuid]!.maximumWriteValueLength(for: withResponse(kind)))
        }
        queues[uuid, default: []].append(op)
        pump(uuid)
    }

    private func withResponse(_ kind: GattKind) -> CBCharacteristicWriteType {
        if case .write(_, let wr) = kind, !wr { return .withoutResponse }
        return .withResponse
    }

    private func chunk(_ data: Data, to size: Int) -> [Data] {
        let step = max(20, size)
        var out: [Data] = []
        var offset = 0
        while offset < data.count {
            let end = min(offset + step, data.count)
            out.append(data.subdata(in: offset..<end))
            offset = end
        }
        return out.isEmpty ? [Data()] : out
    }

    private func pump(_ uuid: UUID) {
        guard inFlight[uuid] == nil, var queue = queues[uuid], !queue.isEmpty else { return }
        let op = queue.removeFirst()
        queues[uuid] = queue
        inFlight[uuid] = op
        // Each GATT step must answer in time; otherwise the JS promise never settles.
        let requestId = op.requestId
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.inFlight[uuid]?.requestId == requestId else { return }
            self.finish(uuid, error: "The earbuds did not answer in time.", name: "TimeoutError")
        }
        guard let p = peripherals[uuid], p.state == .connected,
              let chr = findCharacteristic(p, service: op.serviceUUID, characteristic: op.charUUID) else {
            return finish(uuid, error: "characteristic not available", name: "NetworkError")
        }
        switch op.kind {
        case .read:
            p.readValue(for: chr)
        case .write(_, let withResponse):
            guard var current = inFlight[uuid] else { return }
            let piece = current.remaining.removeFirst()
            inFlight[uuid] = current
            if withResponse {
                p.writeValue(piece, for: chr, type: .withResponse)
            } else {
                if p.canSendWriteWithoutResponse {
                    p.writeValue(piece, for: chr, type: .withoutResponse)
                    writeWithoutResponseStep(uuid)
                } else {
                    waitingForWriteWithoutResponse[uuid] = op
                }
            }
        case .notify(let on):
            p.setNotifyValue(on, for: chr)
        }
    }

    private func writeWithoutResponseStep(_ uuid: UUID) {
        guard var op = inFlight[uuid] else { return }
        if op.remaining.isEmpty {
            finish(uuid, value: [:])
        } else {
            // Keep the op in flight and send the next piece when the link is ready again.
            inFlight[uuid] = op
            waitingForWriteWithoutResponse[uuid] = op
        }
    }

    private func findCharacteristic(_ p: CBPeripheral, service: CBUUID, characteristic: CBUUID) -> CBCharacteristic? {
        p.services?.first(where: { $0.uuid == service })?.characteristics?.first(where: { $0.uuid == characteristic })
    }

    /// Completes the in-flight op for a device and starts the next one.
    private func finish(_ uuid: UUID, value: [String: Any]? = nil, error: String? = nil, name: String = "NotSupportedError") {
        guard let op = inFlight.removeValue(forKey: uuid) else { return pump(uuid) }
        waitingForWriteWithoutResponse[uuid] = nil
        if let error {
            reject(op.requestId, error, name: name)
        } else {
            resolve(op.requestId, value ?? [:])
        }
        pump(uuid)
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            for uuid in peripherals.keys where peripherals[uuid]?.state == .connected {
                emit(["type": "gattserverdisconnected", "deviceId": uuid.uuidString])
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        peripherals[peripheral.identifier] = peripheral
        guard scanning != nil else { return }
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        scanning?.found[peripheral.identifier] = (name: name, services: services, rssi: RSSI.intValue)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        discoverAfterConnect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let uuid = peripheral.identifier
        if let job = connectJobs.removeValue(forKey: uuid) {
            reject(job.requestId, "connect failed: \(error?.localizedDescription ?? "unknown")", name: "NetworkError")
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let uuid = peripheral.identifier
        connectJobs[uuid] = nil
        if let op = inFlight.removeValue(forKey: uuid) {
            reject(op.requestId, "device disconnected", name: "NetworkError")
        }
        for op in queues.removeValue(forKey: uuid) ?? [] {
            reject(op.requestId, "device disconnected", name: "NetworkError")
        }
        waitingForWriteWithoutResponse[uuid] = nil
        emit(["type": "gattserverdisconnected", "deviceId": uuid.uuidString])
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let uuid = peripheral.identifier
        guard var job = connectJobs[uuid] else { return }
        if let error { connectJobs[uuid] = nil; central.cancelPeripheralConnection(peripheral); return reject(job.requestId, "service discovery: \(error.localizedDescription)", name: "NetworkError") }
        let services = peripheral.services ?? []
        if services.isEmpty { return finishConnect(uuid, peripheral) }
        job.pendingServices = services.count
        connectJobs[uuid] = job
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let uuid = peripheral.identifier
        guard var job = connectJobs[uuid] else { return }
        let chars = (service.characteristics ?? []).map { c -> [String: Any] in
            [
                "uuid": c.uuid.uuidString.lowercased(),
                "properties": [
                    "read": c.properties.contains(.read),
                    "write": c.properties.contains(.write),
                    "writeWithoutResponse": c.properties.contains(.writeWithoutResponse),
                    "notify": c.properties.contains(.notify),
                    "indicate": c.properties.contains(.indicate),
                ],
            ]
        }
        job.discovered.append(["uuid": service.uuid.uuidString.lowercased(), "characteristics": chars])
        job.pendingServices -= 1
        connectJobs[uuid] = job
        if job.pendingServices <= 0 { finishConnect(uuid, peripheral) }
    }

    private func finishConnect(_ uuid: UUID, _ peripheral: CBPeripheral) {
        guard let job = connectJobs.removeValue(forKey: uuid) else { return }
        resolve(job.requestId, ["services": job.discovered])
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let uuid = peripheral.identifier
        if let error {
            return finish(uuid, error: "read: \(error.localizedDescription)", name: "NetworkError")
        }
        let b64 = (characteristic.value ?? Data()).base64EncodedString()
        if let op = inFlight[uuid], case .read = op.kind, op.charUUID == characteristic.uuid {
            return finish(uuid, value: ["data": b64])
        }
        emit(["type": "characteristicvaluechanged", "deviceId": uuid.uuidString,
              "serviceUuid": characteristic.service?.uuid.uuidString.lowercased() ?? "",
              "charUuid": characteristic.uuid.uuidString.lowercased(), "data": b64])
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let uuid = peripheral.identifier
        if let error { return finish(uuid, error: "write: \(error.localizedDescription)", name: "NetworkError") }
        guard var op = inFlight[uuid] else { return }
        if op.remaining.isEmpty {
            finish(uuid)
        } else {
            sendNextChunk(uuid, peripheral, op: &op)
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        let uuid = peripheral.identifier
        guard let op = waitingForWriteWithoutResponse[uuid] ?? inFlight[uuid] else { return }
        waitingForWriteWithoutResponse[uuid] = nil
        guard case .write(_, false) = op.kind, let chr = findCharacteristic(peripheral, service: op.serviceUUID, characteristic: op.charUUID) else { return }
        var current = op
        if current.remaining.isEmpty { return finish(uuid) }
        let piece = current.remaining.removeFirst()
        inFlight[uuid] = current
        peripheral.writeValue(piece, for: chr, type: .withoutResponse)
        writeWithoutResponseStep(uuid)
    }

    private func sendNextChunk(_ uuid: UUID, _ p: CBPeripheral, op: inout GattOp) {
        guard let chr = findCharacteristic(p, service: op.serviceUUID, characteristic: op.charUUID) else {
            return finish(uuid, error: "characteristic not available", name: "NetworkError")
        }
        let piece = op.remaining.removeFirst()
        inFlight[uuid] = op
        p.writeValue(piece, for: chr, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        let uuid = peripheral.identifier
        if let error { return finish(uuid, error: "notify: \(error.localizedDescription)", name: "NetworkError") }
        finish(uuid)
    }

    // MARK: - Helpers

    private func resolve(_ id: Int, _ value: [String: Any]) {
        send("webbleNative.resolve(\(id), \(json(value)))")
    }

    private func reject(_ id: Int, _ message: String, name: String) {
        send("webbleNative.reject(\(id), \(json(message)), \(json(name)))")
    }

    private func emit(_ event: [String: Any]) {
        send("webbleNative.event(\(json(event)))")
    }

    /// Serializes a value as a JS literal. Strings and dictionaries go through a one-element array so
    /// JSONSerialization accepts scalars too.
    private func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let wrapped = String(data: data, encoding: .utf8) else { return "null" }
        return String(wrapped.dropFirst().dropLast())
    }

    private func send(_ script: String) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript("window.webbleNative && \(script)")
        }
    }
}
