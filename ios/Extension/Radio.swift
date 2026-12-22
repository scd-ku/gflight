import Foundation
import CoreBluetooth

typealias Message = [String: Any]
typealias Reply = (Message) -> Void

// All state belongs to one foreground session. Loss of the extension process
// loses the session. A tick cannot initiate a scan or restore a connection.
final class Radio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = Radio()
    private let service = CBUUID(string: "00000201-1c7f-4f9e-947b-43b7c00a9a08")
    private let ids = ["02","03","04"].map { CBUUID(string: "000002" + $0 + "-1c7f-4f9e-947b-43b7c00a9a08") }
    private var central: CBCentralManager?
    private var owner = ""
    private var phase = ""
    private var devices: [String: CBPeripheral] = [:]
    private var selected: CBPeripheral?
    private var characteristics: [String: CBCharacteristic] = [:]
    private var events: [Message] = []
    private var control = false
    private var policy = PacketPolicy()
    private var timer: Timer?
    private var expires: TimeInterval = 0
    private var pending: Reply?
    private var pendingKind = ""
    private var pendingLimit: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func clear(_ reason: String) {
        timer?.invalidate()
        timer = nil
        let callback = pending
        pending = nil
        pendingKind = ""
        central?.stopScan()
        if let device = selected {
            device.delegate = nil
            central?.cancelPeripheralConnection(device)
        }
        selected = nil
        devices.removeAll()
        characteristics.removeAll()
        events.removeAll()
        control = false
        policy = PacketPolicy()
        owner = ""
        phase = ""
        callback?(["error":reason])
    }

    private func checkDeadline() {
        if now > expires || (pending != nil && now > pendingLimit) { clear("BLE 応答期限切れ") }
    }
    private func hold(_ kind: String, _ seconds: Double, _ reply: @escaping Reply) {
        pendingKind = kind
        pending = reply
        pendingLimit = now + seconds
    }
    private func finish(_ kind: String, _ result: Message = ["ok":true]) {
        guard kind == pendingKind else { return }
        let cb = pending
        pending = nil
        pendingKind = ""
        cb?(result)
    }
    private func scanIfReady() {
        guard phase == "scan", let manager = central else { return }
        if manager.state == .poweredOn && !manager.isScanning {
            // Some Crazyflie firmware advertises only a local name.
            manager.scanForPeripherals(withServices: nil, options: nil)
        }
    }
    func handle(_ m: Message, _ reply: @escaping Reply) {
        guard let key = m["owner"] as? String, !key.isEmpty, let op = m["op"] as? String else {
            reply(["error":"リクエスト形式エラー"]); return
        }
        if !owner.isEmpty { checkDeadline() }
        if op == "scan" && owner.isEmpty {
            owner = key
            phase = "scan"
            expires = now + 30
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                self?.checkDeadline()
            }
            if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
            scanIfReady()
            reply(["ok":true]); return
        }
        guard key == owner else { reply(["error":"別の接続中、または接続終了。再検索してください。"]); return }
        if op == "close" { clear("切断"); reply(["ok":true]); return }
        if op == "list" && phase == "scan" {
            if let state = central?.state, [.unauthorized,.unsupported,.poweredOff].contains(state) {
                clear("Bluetooth 無効"); reply(["error":"端末の Bluetooth と利用権限を確認してください"]); return
            }
            let list = devices.keys.sorted().compactMap { id -> [String:String]? in
                guard let name = devices[id]?.name, name.hasPrefix("Crazyflie") else { return nil }
                return ["id":id,"name":String(name.prefix(40))]
            }
            reply(["devices":list]); return
        }
        if op == "open", phase == "scan", let id = m["id"] as? String, let p = devices[id],
           p.name?.hasPrefix("Crazyflie") == true, central?.state == .poweredOn {
            central?.stopScan()
            phase = "opening"
            selected = p
            control = (m["control"] as? Bool) == true
            devices.removeAll()
            expires = now + 11
            hold("open",10,reply)
            p.delegate = self
            central?.connect(p, options:nil)
            return
        }
        guard phase == "open", let p = selected, p.state == .connected else {
            reply(["error":"機体と接続できません"]); return
        }
        if op == "tick" {
            expires = now + 1.5
            let batch = events
            events.removeAll(keepingCapacity:true)
            reply(["events":batch]); return
        }
        guard pending == nil, let uuid = m["uuid"] as? String, let c = characteristics[uuid] else {
            reply(["error":"未対応の特性または処理中"]); return
        }
        if op == "watch", c.uuid != ids[1], c.properties.contains(.notify) {
            hold("watch:"+uuid,2,reply)
            p.setNotifyValue(true, for:c)
            return
        }
        guard op == "tx", c.uuid != ids[2], let raw = m["bytes"] as? [Int],
              raw.count <= 20, raw.allSatisfy({ (0...255).contains($0) }),
              let ack = m["ack"] as? Bool,
              c.properties.contains(ack ? .write : .writeWithoutResponse),
              ack || p.canSendWriteWithoutResponse else {
            reply(["error":"送信不可"]); return
        }
        let bytes = raw.map { UInt8($0) }
        guard policy.allow(bytes,segmented:c.uuid == ids[1],control:control) else {
            reply(["error":"計測専用または対象外の指令です。切断します。"]); return
        }
        if ack { hold("write:"+uuid,1.5,reply) }
        p.writeValue(Data(bytes), for:c, type:ack ? .withResponse : .withoutResponse)
        if !ack { reply(["ok":true]) }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if phase == "scan" { scanIfReady() }
        else if central.state != .poweredOn { clear("Bluetooth が停止しました") }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String:Any], rssi RSSI: NSNumber) {
        guard phase == "scan", devices.count < 32, peripheral.name?.hasPrefix("Crazyflie") == true else { return }
        devices[peripheral.identifier.uuidString] = peripheral
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === selected, phase == "opening" else { central.cancelPeripheralConnection(peripheral); return }
        peripheral.discoverServices([service])
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if peripheral === selected { clear("接続失敗") }
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if peripheral === selected { clear("機体の切断") }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === selected else { return }
        guard error == nil, let s = peripheral.services?.first(where: { $0.uuid == service }) else {
            clear("Crazyflie サービス 0201 なし"); return
        }
        peripheral.discoverCharacteristics(ids,for:s)
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard peripheral === selected, s.uuid == service, phase == "opening" else { return }
        guard error == nil else { clear("特性の確認に失敗"); return }
        var channels: [Message] = []
        for c in s.characteristics ?? [] where ids.contains(c.uuid) {
            let uuid = c.uuid.uuidString.lowercased()
            characteristics[uuid] = c
            channels.append(["uuid":uuid,"write":c.properties.contains(.write),
                             "writeWithoutResponse":c.properties.contains(.writeWithoutResponse),
                             "notify":c.properties.contains(.notify)])
        }
        guard !channels.isEmpty else { clear("対象の特性なし"); return }
        phase = "open"
        expires = now + 2
        finish("open",["channels":channels])
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard peripheral === selected else { return }
        guard error == nil, c.isNotifying else { clear("通知の開始に失敗"); return }
        finish("watch:"+c.uuid.uuidString.lowercased())
    }
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard peripheral === selected else { return }
        guard error == nil else { clear("書き込み失敗"); return }
        finish("write:"+c.uuid.uuidString.lowercased())
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard peripheral === selected, phase == "open", ids.contains(c.uuid) else { return }
        guard error == nil, let data = c.value, (1...32).contains(data.count), events.count < 48 else {
            clear("受信異常または受信過多"); return
        }
        events.append(["uuid":c.uuid.uuidString.lowercased(),"bytes":data.map { Int($0) }])
    }
}
