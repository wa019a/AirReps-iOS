import CoreBluetooth
import Foundation
import WebKit

/// Native CoreBluetooth side of the JS bridge. Commands arrive as JSON objects
/// `{op, ...}` from `window.webkit.messageHandlers.ble`; events go back through
/// `window.airrepsNative.onEvent(json)`. Binary payloads are base64 both ways.
final class BleBridge: NSObject, WKScriptMessageHandler, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let raceService = CBUUID(string: "5052494D-2DAB-0341-6972-6F6861424C45")
    static let raceTx = CBUUID(string: "43484152-2DAB-3241-6972-6F6861424C45")
    static let raceRx = CBUUID(string: "43484152-2DAB-3141-6972-6F6861424C45")

    private weak var webView: WKWebView?
    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var connected: CBPeripheral?
    private var txChar: CBCharacteristic?
    private var rxChar: CBCharacteristic?
    private var writeQueue: [Data] = []
    private var writing = false

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func attach(webView: WKWebView) { self.webView = webView }

    // MARK: JS -> native

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else {
            emit(["type": "error", "message": "malformed bridge message"])
            return
        }
        switch op {
        case "scan": startScan()
        case "connect":
            guard let id = (body["deviceId"] as? String).flatMap(UUID.init(uuidString:)),
                  let p = peripherals[id] else {
                emit(["type": "error", "message": "unknown deviceId; scan first"]); return
            }
            central.stopScan()
            connected = p
            p.delegate = self
            central.connect(p, options: nil)
        case "write":
            guard let b64 = body["data"] as? String, let data = Data(base64Encoded: b64) else {
                emit(["type": "error", "message": "write needs base64 data"]); return
            }
            enqueueWrite(data)
        case "disconnect":
            if let p = connected { central.cancelPeripheralConnection(p) }
        default:
            emit(["type": "error", "message": "unknown op \(op)"])
        }
    }

    private func startScan() {
        guard central.state == .poweredOn else {
            emit(["type": "error", "message": "Bluetooth is not powered on (state \(central.state.rawValue))"])
            return
        }
        peripherals.removeAll()
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            emit(["type": "error", "message": "Bluetooth unavailable (state \(central.state.rawValue))"])
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        peripherals[peripheral.identifier] = peripheral
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        emit(["type": "deviceFound", "deviceId": peripheral.identifier.uuidString, "name": name, "rssi": RSSI.intValue])
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([BleBridge.raceService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        emit(["type": "error", "message": "connect failed: \(error?.localizedDescription ?? "unknown")"])
        connected = nil
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        resetLink()
        emit(["type": "disconnected", "deviceId": peripheral.identifier.uuidString,
              "reason": error?.localizedDescription ?? "requested"])
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { return fail("service discovery: \(error.localizedDescription)") }
        guard let svc = peripheral.services?.first(where: { $0.uuid == BleBridge.raceService }) else {
            return fail("RACE GATT service not found on this device")
        }
        peripheral.discoverCharacteristics([BleBridge.raceTx, BleBridge.raceRx], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error { return fail("characteristic discovery: \(error.localizedDescription)") }
        let chars = service.characteristics ?? []
        txChar = chars.first { $0.uuid == BleBridge.raceTx }
        rxChar = chars.first { $0.uuid == BleBridge.raceRx }
        guard let rx = rxChar, txChar != nil else { return fail("RACE TX/RX characteristics missing") }
        // Subscribe before any command that expects a reply.
        peripheral.setNotifyValue(true, for: rx)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error { return fail("notify subscribe: \(error.localizedDescription)") }
        guard characteristic.isNotifying else { return }
        emit(["type": "connected", "deviceId": peripheral.identifier.uuidString,
              "name": peripheral.name ?? "",
              "maxWriteLength": peripheral.maximumWriteValueLength(for: .withResponse)])
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { return fail("notify read: \(error.localizedDescription)") }
        guard let value = characteristic.value else { return }
        emit(["type": "data", "deviceId": peripheral.identifier.uuidString, "data": value.base64EncodedString()])
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        writing = false
        if let error { return fail("write: \(error.localizedDescription)") }
        drainWriteQueue()
    }

    // MARK: Writes (serialized, chunked to the negotiated length)

    private func enqueueWrite(_ data: Data) {
        guard let p = connected, txChar != nil else {
            emit(["type": "error", "message": "not connected"]); return
        }
        let max = p.maximumWriteValueLength(for: .withResponse)
        var offset = 0
        while offset < data.count {
            let end = min(offset + max, data.count)
            writeQueue.append(data.subdata(in: offset..<end))
            offset = end
        }
        drainWriteQueue()
    }

    private func drainWriteQueue() {
        guard !writing, let p = connected, let tx = txChar, !writeQueue.isEmpty else { return }
        writing = true
        p.writeValue(writeQueue.removeFirst(), for: tx, type: .withResponse)
    }

    // MARK: Helpers

    private func resetLink() {
        connected = nil
        txChar = nil
        rxChar = nil
        writeQueue.removeAll()
        writing = false
    }

    private func fail(_ message: String) {
        emit(["type": "error", "message": message])
    }

    private func emit(_ event: [String: Any]) {
        guard let json = try? JSONSerialization.data(withJSONObject: event),
              let text = String(data: json, encoding: .utf8) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript("window.airrepsNative && window.airrepsNative.onEvent(\(text))")
        }
    }
}
