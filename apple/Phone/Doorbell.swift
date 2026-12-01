import CoreBluetooth
import CryptoKit
import UserNotifications
import Valet

// Doorbell lets this iPhone's Bluetooth keyboard wake xenon here. iOS pauses
// xenon once it isn't in front, and only the person, or the keyboard, can
// bring it back. The keyboard serves a small Bluetooth LE service beside its
// keys, and xenon stays subscribed to the bell of every one nearby: iOS wakes
// a paused xenon for each ring (bluetooth-central), and relaunches one it
// ended to free memory (state restoration). Anyone can ring a bell, so xenon
// shows only a ring signed with the secret of one of its keyboards' pairings:
// a notification that opens it, since iOS lets no app come to the front by
// itself. It then signs its answer, for the keyboard to tap the notification.
final class Doorbell: NSObject {
    static let service = CBUUID(string: "C7971390-1DA0-4F59-9690-138E1A4FACC4")
    static let bell = CBUUID(string: "369E7DCB-08B1-42DE-B212-8A8842BBE7BB")

    // Whether the person allowed Bluetooth, so starting asks nothing.
    static var allowed: Bool { CBCentralManager.authorization == .allowedAlways }

    // What Go keeps in the keychain for the doorbell (control/bell.go): this
    // iPhone's name and its keyboards' doorbell secrets. A relaunch for a ring
    // reads it before Go is up.
    private struct Kept: Decodable {
        var device = ""
        var keyboards: [String: Data] = [:]
    }

    private var kept: Kept {
        guard let json = try? keys.string(forKey: "doorbells") else { return Kept() }
        return (try? JSONDecoder().decode(Kept.self, from: Data(json.utf8))) ?? Kept()
    }

    private let label: (String) -> String // what people call a device
    private var central: CBCentralManager?
    private var doors: [UUID: CBPeripheral] = [:] // the doorbells nearby, connected or connecting

    init(label: @escaping (String) -> String) {
        self.label = label
    }

    // start listens for doorbells from now on, asking once for Bluetooth and
    // for notifications.
    func start() {
        if let central {
            return look(central)
        }
        central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "doorbell"])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }


    // rang heard "<number> <signature>" from door. A ring signed for this
    // iPhone with the secret of one of its pairings, and later than that
    // keyboard's last, shows its notification; once it shows, xenon writes
    // its signed answer.
    private func rang(_ value: Data, on bell: CBCharacteristic, of door: CBPeripheral) {
        let parts = String(decoding: value, as: UTF8.self).split(separator: " ").map(String.init)
        let kept = self.kept
        guard parts.count == 2, let number = Int64(parts[0]), let signature = bytes(hex: parts[1]),
              let signer = kept.keyboards.first(where: { same(sign($0.value, "ring", kept.device, number), signature) }) else { return }
        let (keyboard, secret) = (signer.key, signer.value)
        let last = "doorbellRang." + keyboard
        guard number > Int64(UserDefaults.standard.integer(forKey: last)) else { return } // a ring heard again shows nothing
        UserDefaults.standard.set(number, forKey: last)
        let content = UNMutableNotificationContent()
        content.title = Words.Doorbell.title(label(keyboard))
        content.body = Words.Doorbell.body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let answer = Data(hex(sign(secret, "answer", kept.device, number)).utf8)
        let center = UNUserNotificationCenter.current()
        center.add(UNNotificationRequest(identifier: "doorbell", content: content, trigger: nil)) { _ in
            // The keyboard taps the notification blind, so it hears back only once Notification Center holds it.
            center.getDeliveredNotifications { shown in
                guard shown.contains(where: { $0.request.identifier == "doorbell" }) else { return }
                DispatchQueue.main.async { door.writeValue(answer, for: bell, type: .withResponse) }
            }
        }
    }

    // sign is Go's signature (control/bell.go): the first half of
    // HMAC-SHA256 of "<what> <iphone> <number>".
    private func sign(_ secret: Data, _ what: String, _ iphone: String, _ number: Int64) -> Data {
        let mac = HMAC<SHA256>.authenticationCode(for: Data("\(what) \(iphone) \(number)".utf8), using: SymmetricKey(data: secret))
        return Data(Data(mac).prefix(16))
    }

    // same compares two signatures in a time that doesn't tell how much of them matched.
    private func same(_ a: Data, _ b: Data) -> Bool {
        a.count == b.count && zip(a, b).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    private func bytes(hex: String) -> Data? {
        guard hex.count % 2 == 0 else { return nil }
        var data = Data()
        var at = hex.startIndex
        while at < hex.endIndex {
            let next = hex.index(at, offsetBy: 2)
            guard let byte = UInt8(hex[at ..< next], radix: 16) else { return nil }
            data.append(byte)
            at = next
        }
        return data
    }

    private func look(_ central: CBCentralManager) {
        guard central.state == .poweredOn, !kept.keyboards.isEmpty else { return }
        // Doorbells known already, and ones iOS links to for itself, are listened to again too.
        for door in Array(doors.values) + central.retrieveConnectedPeripherals(withServices: [Self.service]) {
            listen(to: door, on: central)
        }
        central.scanForPeripherals(withServices: [Self.service])
    }
}

extension Doorbell: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState state: [String: Any]) {
        for door in state[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? [] {
            door.delegate = self
            doors[door.identifier] = door
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            look(central)
        }
    }

    // Every doorbell nearby is listened to: rings that don't verify are
    // ignored, so a stranger's can't keep this iPhone's keyboard's out.
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        listen(to: peripheral, on: central)
    }

    // listen has door subscribe to its bell: at once when iOS links to it
    // already, as it keeps a bonded keyboard linked and connect() never
    // answers for one, else once connected.
    private func listen(to door: CBPeripheral, on central: CBCentralManager) {
        doors[door.identifier] = door
        door.delegate = self
        switch door.state {
        case .connected:
            door.discoverServices([Self.service])
        case .disconnected:
            central.connect(door)
        default:
            break // connecting
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.service])
    }

    // A keyboard's address changes while it is away, so it is looked for again rather than reconnected.
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        doors[peripheral.identifier] = nil
        look(central)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        doors[peripheral.identifier] = nil
        look(central)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else { return }
        peripheral.discoverCharacteristics([Self.bell], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let bell = service.characteristics?.first(where: { $0.uuid == Self.bell }) else { return }
        peripheral.setNotifyValue(true, for: bell)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let value = characteristic.value {
            rang(value, on: characteristic, of: peripheral)
        }
    }
}
