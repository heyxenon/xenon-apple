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

    // The secrets of this iPhone's keyboards' doorbells, by keyboard, as Go
    // tells them; kept for a relaunch for a ring, which comes before Go does.
    var keyboards: [String: Data] {
        get {
            guard let kept = try? keys.string(forKey: "doorbells") else { return [:] }
            return (try? JSONDecoder().decode([String: Data].self, from: Data(kept.utf8))) ?? [:]
        }
        set {
            try? keys.setString(String(decoding: try! JSONEncoder().encode(newValue), as: UTF8.self), forKey: "doorbells")
            if newValue.isEmpty {
                stop()
            } else {
                start()
            }
        }
    }

    private let label: (String) -> String // what people call a device
    private var central: CBCentralManager?
    private var doors: [UUID: CBPeripheral] = [:] // the doorbells nearby, connected or connecting

    init(label: @escaping (String) -> String) {
        self.label = label
    }

    // start listens from now on, asking once for Bluetooth and for
    // notifications.
    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "doorbell"])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // stop lets go of every doorbell: this iPhone has no keyboard left.
    private func stop() {
        central?.stopScan()
        for door in doors.values {
            central?.cancelPeripheralConnection(door)
        }
        doors = [:]
    }

    // rang heard "<iphone> <number> <signature>" from door. A ring signed
    // with the secret of one of this iPhone's pairings, which names this
    // iPhone, and later than that keyboard's last, shows its notification;
    // once it shows, xenon writes its signed answer.
    private func rang(_ value: Data, on bell: CBCharacteristic, of door: CBPeripheral) {
        let parts = String(decoding: value, as: UTF8.self).split(separator: " ").map(String.init)
        guard parts.count == 3, let number = Int64(parts[1]),
              let signer = keyboards.first(where: { sign($0.value, "ring", parts[0], number) == parts[2] }) else { return }
        let (keyboard, secret) = (signer.key, signer.value)
        let last = "doorbellRang." + keyboard
        guard number > Int64(UserDefaults.standard.integer(forKey: last)) else { return } // a ring heard again shows nothing
        UserDefaults.standard.set(number, forKey: last)
        let content = UNMutableNotificationContent()
        content.title = Words.Doorbell.title(label(keyboard))
        content.body = Words.Doorbell.body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let answer = Data(sign(secret, "answer", parts[0], number).utf8)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "doorbell", content: content, trigger: nil)) { _ in
            DispatchQueue.main.async { door.writeValue(answer, for: bell, type: .withResponse) }
        }
    }

    // sign is Go's signature (control/bell.go): the first half of HMAC-SHA256
    // of "<what> <iphone> <number>", in hex.
    private func sign(_ secret: Data, _ what: String, _ iphone: String, _ number: Int64) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data("\(what) \(iphone) \(number)".utf8), using: SymmetricKey(data: secret))
        return Data(mac).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private func look(_ central: CBCentralManager) {
        if !keyboards.isEmpty {
            central.scanForPeripherals(withServices: [Self.service])
        }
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
        guard doors[peripheral.identifier] == nil else { return }
        doors[peripheral.identifier] = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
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
