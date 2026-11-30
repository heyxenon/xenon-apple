import CoreBluetooth
import UserNotifications

// Doorbell lets this iPhone's Bluetooth keyboard wake xenon here. iOS pauses
// xenon once it isn't in front, and only the person, or the keyboard, can
// bring it back. The keyboard serves a small Bluetooth LE service beside its
// keys, whose bell reads as its address on the network, and xenon stays
// subscribed to the bell of its own keyboards: iOS wakes a paused xenon for
// each ring (bluetooth-central), and relaunches one it ended to free memory
// (state restoration). Woken, xenon shows a notification that opens it, since
// iOS lets no app come to the front by itself, and answers the bell.
final class Doorbell: NSObject {
    static let service = CBUUID(string: "C7971390-1DA0-4F59-9690-138E1A4FACC4")
    static let bell = CBUUID(string: "369E7DCB-08B1-42DE-B212-8A8842BBE7BB")

    // Whether the person allowed Bluetooth, so starting asks nothing.
    static var allowed: Bool { CBCentralManager.authorization == .allowedAlways }

    // The addresses of this iPhone's keyboards, kept for a relaunch that
    // comes before Go knows them.
    var keyboards: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "doorbellKeyboards") ?? []) }
        set {
            guard newValue != keyboards else { return }
            UserDefaults.standard.set(Array(newValue), forKey: "doorbellKeyboards")
            strangers = [] // one may have become this iPhone's keyboard
            if let central, central.state == .poweredOn, door?.state != .connected {
                look(central)
            }
        }
    }

    private let me: () -> String? // this iPhone's name on the network, once known
    private var central: CBCentralManager?
    private var door: CBPeripheral? // a doorbell being connected or listened to
    private var strangers: Set<UUID> = [] // doorbells of keyboards that aren't this iPhone's

    init(me: @escaping () -> String?) {
        self.me = me
    }

    // start listens from now on, asking once for Bluetooth and for
    // notifications. One keyboard rings at a time: the first of its own found.
    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "doorbell"])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // rang heard "<iphone> <keyboard>": the keyboard wants iphone, which is
    // this one unless it rings another iPhone it is the keyboard of. Once the
    // notification shows, xenon answers with its name, for the keyboard to tap it.
    private func rang(_ value: Data, on bell: CBCharacteristic, of keyboard: CBPeripheral) {
        let words = String(decoding: value, as: UTF8.self).split(separator: " ").map(String.init)
        guard words.count == 2 else { return }
        if let me = me(), words[0] != me { return }
        let content = UNMutableNotificationContent()
        content.title = Words.Doorbell.title(words[1])
        content.body = Words.Doorbell.body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "doorbell", content: content, trigger: nil)) { _ in
            DispatchQueue.main.async { keyboard.writeValue(Data(words[0].utf8), for: bell, type: .withResponse) }
        }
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
        guard !strangers.contains(peripheral.identifier) else { return }
        central.stopScan()
        door = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.service])
    }

    // A keyboard's address changes while it is away, so it is looked for again rather than reconnected.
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
        peripheral.readValue(for: bell) // whose it is, before listening
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let value = characteristic.value else { return }
        if characteristic.isNotifying {
            rang(value, on: characteristic, of: peripheral)
        } else if keyboards.contains(String(decoding: value, as: UTF8.self)) {
            peripheral.setNotifyValue(true, for: characteristic)
        } else {
            strangers.insert(peripheral.identifier)
            central?.cancelPeripheralConnection(peripheral)
        }
    }
}
