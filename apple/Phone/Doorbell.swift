import CoreBluetooth
import UserNotifications

// Doorbell lets this iPhone's Bluetooth keyboard wake xenon here. iOS pauses
// xenon once it isn't in front, and only the person, or the keyboard, can
// bring it back. The keyboard serves a small Bluetooth LE service beside its
// keys, and xenon stays subscribed to its bell: iOS wakes a paused xenon for
// each ring (bluetooth-central), and relaunches one it ended to free memory
// (state restoration). Woken, xenon posts a notification that opens it, since
// iOS lets no app come to the front by itself.
final class Doorbell: NSObject {
    static let service = CBUUID(string: "C7971390-1DA0-4F59-9690-138E1A4FACC4")
    static let bell = CBUUID(string: "369E7DCB-08B1-42DE-B212-8A8842BBE7BB")

    // Whether the person allowed Bluetooth, so starting asks nothing.
    static var allowed: Bool { CBCentralManager.authorization == .allowedAlways }

    private let me: () -> String? // this iPhone's name on the network, once known
    private var central: CBCentralManager?
    private var door: CBPeripheral? // the keyboard's service, connected or being connected

    init(me: @escaping () -> String?) {
        self.me = me
    }

    // start listens from now on, asking once for Bluetooth and for
    // notifications. One keyboard rings at a time: the first one found.
    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "doorbell"])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // rang heard "<iphone> <keyboard>": the keyboard wants iphone, which is
    // this one unless the keyboard rings another iPhone it is the keyboard of.
    private func rang(_ value: Data) {
        let words = String(decoding: value, as: UTF8.self).split(separator: " ").map(String.init)
        guard words.count == 2, words[0] == (me() ?? words[0]) else { return }
        let content = UNMutableNotificationContent()
        content.title = Words.Doorbell.title(words[1])
        content.body = Words.Doorbell.body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "doorbell", content: content, trigger: nil))
    }

    private func look(_ central: CBCentralManager) {
        door = nil
        central.scanForPeripherals(withServices: [Self.service])
    }
}

extension Doorbell: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState state: [String: Any]) {
        door = (state[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
        door?.delegate = self
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn, door?.state != .connected {
            look(central)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        central.stopScan()
        door = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.service])
    }

    // The keyboard's address changes while it is away, so it is looked for again rather than reconnected.
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        look(central)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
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
            rang(value)
        }
    }
}
