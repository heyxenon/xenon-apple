import CoreBluetooth
import CryptoKit
import Valet

// Doorbell lets the other devices wake xenon here. iOS pauses xenon once it
// isn't in front, and only the person, or a device ringing, can bring it
// back. Each xenon device that can serves a small Bluetooth LE service, a
// doorbell, and xenon stays subscribed to every one nearby: iOS wakes a
// paused xenon for each ring (bluetooth-central), and relaunches one it ended
// to free memory (state restoration). Anyone can ring a bell, so xenon
// answers only a ring signed with the secret of one of the network's
// doorbells; awake, it comes back on the network.
final class Doorbell: NSObject {
    static let service = CBUUID(string: "C7971390-1DA0-4F59-9690-138E1A4FACC4")
    static let bell = CBUUID(string: "369E7DCB-08B1-42DE-B212-8A8842BBE7BB")

    // Whether the person allowed Bluetooth, so starting asks nothing.
    static var allowed: Bool { CBCentralManager.authorization == .allowedAlways }

    // Whether the person refused Bluetooth, which iOS then never asks again.
    static var denied: Bool { [.denied, .restricted].contains(CBCentralManager.authorization) }

    // Bluetooth allowed and on; until iOS says, anything but a refusal, so Go fetches the doorbells' secrets in time.
    var listens: Bool {
        guard let central, central.state != .unknown, central.state != .resetting else { return !Self.denied }
        return central.state == .poweredOn
    }

    // told hears listens each time Bluetooth changes, for the network to know.
    var told: (Bool) -> Void = { _ in }

    // What Go keeps in the keychain for the doorbells (control/bell.go): this
    // iPhone's name and each doorbell's secret, by its device. A relaunch for
    // a ring reads it before Go is up.
    private struct Kept: Decodable {
        var device = ""
        var bells: [String: Data] = [:]
    }

    private var kept: Kept {
        guard let json = try? keys.string(forKey: "doorbells") else { return Kept() }
        return (try? JSONDecoder().decode(Kept.self, from: Data(json.utf8))) ?? Kept()
    }

    private var central: CBCentralManager?
    private var doors: [UUID: CBPeripheral] = [:]  // the doorbells nearby, connected or connecting
    private var subscribed: Set<UUID> = []
    // Doors whose link dropped before xenon subscribed, as one that also serves
    // an encrypted keyboard asks to pair: never connected to again, so the
    // person isn't asked over and over.
    private var refused: Set<UUID> = []

    // start listens for doorbells from now on, asking once for Bluetooth.
    func start() {
        if let central {
            return look(central)
        }
        central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "doorbell"])
    }

    // rang heard "<number> <signature>" from door. A ring signed for this
    // iPhone with the secret of one of its doorbells, and later than that
    // doorbell's last, gets its signed answer: iOS woke xenon to hear it.
    private func rang(_ value: Data, on bell: CBCharacteristic, of door: CBPeripheral) {
        let parts = String(decoding: value, as: UTF8.self).split(separator: " ").map(String.init)
        let kept = self.kept
        guard parts.count == 2, let number = Int64(parts[0]), let signature = bytes(hex: parts[1]),
            let signer = kept.bells.first(where: { same(sign($0.value, "ring", kept.device, number), signature) })
        else { return }
        let last = "doorbellRang." + signer.key
        guard number > Int64(UserDefaults.standard.integer(forKey: last)) else { return }  // a ring heard again gets no answer
        UserDefaults.standard.set(number, forKey: last)
        door.writeValue(Data(hex(sign(signer.value, "answer", kept.device, number)).utf8), for: bell, type: .withResponse)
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
            guard let byte = UInt8(hex[at..<next], radix: 16) else { return nil }
            data.append(byte)
            at = next
        }
        return data
    }

    private func look(_ central: CBCentralManager) {
        guard central.state == .poweredOn, !kept.bells.isEmpty else { return }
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
        told(listens)
        if central.state == .poweredOn {
            look(central)
        }
    }

    // Every doorbell nearby is listened to: rings that don't verify are
    // ignored, so a stranger's can't keep this network's out.
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber)
    {
        if !refused.contains(peripheral.identifier) {
            listen(to: peripheral, on: central)
        }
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
            break  // connecting
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.service])
    }

    // A doorbell's address changes while it is away, so it is looked for again rather than reconnected.
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if subscribed.remove(peripheral.identifier) == nil {
            refused.insert(peripheral.identifier)
        }
        doors[peripheral.identifier] = nil
        look(central)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.isNotifying {
            subscribed.insert(peripheral.identifier)
        }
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
