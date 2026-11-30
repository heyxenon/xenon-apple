import CoreBluetooth
import UserNotifications

// Doorbell lets this iPhone's Bluetooth keyboard wake xenon here. iOS pauses
// xenon once it isn't in front, and only the person, or the keyboard, can
// bring it back. The keyboard serves a small Bluetooth LE service beside its
// keys: whose reads as its address on the network, so xenon finds its own
// keyboards' doorbells without pairing with a stranger's, and the bell takes
// only an encrypted link from a device it is bonded with. xenon stays
// subscribed to the bell: iOS wakes a paused xenon for each ring
// (bluetooth-central), and relaunches one it ended to free memory (state
// restoration). Woken, xenon shows a notification that opens it, since iOS
// lets no app come to the front by itself, and writes the ring back.
final class Doorbell: NSObject {
    static let service = CBUUID(string: "C7971390-1DA0-4F59-9690-138E1A4FACC4")
    static let whose = CBUUID(string: "5D9F0C4E-2B7A-4F1E-9C3D-8A6B1E2F4D70")
    static let bell = CBUUID(string: "369E7DCB-08B1-42DE-B212-8A8842BBE7BB")

    // Whether the person allowed Bluetooth, so starting asks nothing.
    static var allowed: Bool { CBCentralManager.authorization == .allowedAlways }

    // This iPhone's keyboards, by their address on the network, with what
    // people call them; kept for a relaunch that comes before Go knows them.
    var keyboards: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "doorbellKeyboards") as? [String: String] ?? [:] }
        set {
            guard newValue != keyboards else { return }
            UserDefaults.standard.set(newValue, forKey: "doorbellKeyboards")
            strangers = [] // one may have become this iPhone's keyboard
            if let central, central.state == .poweredOn, door?.state != .connected {
                look(central)
            }
        }
    }

    private let me: () -> String? // this iPhone's name on the network, once known
    private var central: CBCentralManager?
    private var door: CBPeripheral? // this iPhone's keyboard's doorbell, listened to
    private var keyboard = "" // what people call door's keyboard
    private var candidates: [UUID: CBPeripheral] = [:] // doorbells found, whose isn't read yet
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

    // rang heard "<iphone> <keyboard> <ring>": the keyboard wants iphone,
    // which is this one unless it rings another iPhone it is the keyboard of.
    // Once the notification shows, xenon writes the ring back, for the
    // keyboard to tap it.
    private func rang(_ value: Data, on bell: CBCharacteristic, of door: CBPeripheral) {
        let words = String(decoding: value, as: UTF8.self).split(separator: " ")
        guard let iphone = words.first.map(String.init) else { return }
        if let me = me(), iphone != me { return }
        let content = UNMutableNotificationContent()
        content.title = Words.Doorbell.title(keyboard)
        content.body = Words.Doorbell.body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "doorbell", content: content, trigger: nil)) { _ in
            DispatchQueue.main.async { door.writeValue(value, for: bell, type: .withResponse) }
        }
    }

    private func look(_ central: CBCentralManager) {
        door = nil
        central.scanForPeripherals(withServices: [Self.service])
    }

    // listen keeps peripheral as this iPhone's doorbell, rung by keyboard, and
    // lets go of the other doorbells found meanwhile.
    private func listen(to peripheral: CBPeripheral, of keyboard: String) {
        central?.stopScan()
        door = peripheral
        self.keyboard = keyboard
        for (id, other) in candidates where id != peripheral.identifier {
            central?.cancelPeripheralConnection(other)
        }
        candidates = [:]
    }
}

extension Doorbell: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState state: [String: Any]) {
        door = (state[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
        door?.delegate = self
    }

    // A doorbell kept from before a relaunch is asked whose it is again, for its keyboard's name.
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        if let door, door.state == .connected {
            door.discoverServices([Self.service])
        } else {
            look(central)
        }
    }

    // Each doorbell found is asked whose it is; scanning goes on until one is this iPhone's keyboard's.
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard !strangers.contains(peripheral.identifier), candidates[peripheral.identifier] == nil else { return }
        candidates[peripheral.identifier] = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.service])
    }

    // A keyboard's address changes while it is away, so it is looked for again rather than reconnected.
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        candidates[peripheral.identifier] = nil
        if peripheral == door {
            look(central)
        }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        candidates[peripheral.identifier] = nil
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else { return }
        peripheral.discoverCharacteristics([Self.whose, Self.bell], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let whose = service.characteristics?.first(where: { $0.uuid == Self.whose }) {
            peripheral.readValue(for: whose)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let value = characteristic.value else { return }
        switch characteristic.uuid {
        case Self.whose:
            let address = String(decoding: value, as: UTF8.self)
            guard let keyboard = keyboards[address],
                  let bell = characteristic.service?.characteristics?.first(where: { $0.uuid == Self.bell }) else {
                strangers.insert(peripheral.identifier)
                central?.cancelPeripheralConnection(peripheral)
                return
            }
            listen(to: peripheral, of: keyboard)
            peripheral.setNotifyValue(true, for: bell)
        case Self.bell:
            rang(value, on: characteristic, of: peripheral)
        default:
            break
        }
    }
}
