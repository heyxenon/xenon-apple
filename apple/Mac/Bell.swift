import CoreBluetooth

// Bell is the doorbell this Mac serves for an iPhone's xenon, which iOS
// pauses once it isn't in front: xenon there subscribes to the bell, iOS
// wakes it at each ring, and it writes its answer back. Go signs each ring
// and its answer, so the bell itself trusts no one. Go calls it on its own
// thread; CoreBluetooth calls back on queue, which alone touches the rest.
final class Bell: NSObject {
    private static let service = CBUUID(string: "C7971390-1DA0-4F59-9690-138E1A4FACC4")
    private static let bellID = CBUUID(string: "369E7DCB-08B1-42DE-B212-8A8842BBE7BB")
    private static let answerWait: TimeInterval = 10 // iOS gives a woken app about 10 s

    private let queue = DispatchQueue(label: "xenon-bell")
    private var manager: CBPeripheralManager?
    private var bell: CBMutableCharacteristic?
    private var subscribed: Set<UUID> = [] // the iPhones listening now
    private var waiting: [Data: DispatchSemaphore] = [:] // each ring's waiter, by the answer it waits for
    private var unsent: Data? // a ring that found the send queue full, sent once it has room

    // serve opens the bell once Bluetooth is on, asking for Bluetooth the first time.
    func serve() {
        queue.sync {
            if manager == nil {
                manager = CBPeripheralManager(delegate: self, queue: queue)
            }
        }
    }

    // ring tells every subscribed iPhone the signed ring, and returns once one writes answer back.
    func ring(_ ring: String, answer: String, device: String) throws {
        let answered = DispatchSemaphore(value: 0)
        let key = Data(answer.utf8)
        let refused: ToolError? = queue.sync {
            guard let manager, let bell, manager.state == .poweredOn else { return ToolError(word: "bluetooth.off") }
            guard !subscribed.isEmpty else { return ToolError(word: "bluetooth.not_listening", ["device": device]) }
            waiting[key] = answered
            let value = Data(ring.utf8)
            if !manager.updateValue(value, for: bell, onSubscribedCentrals: nil) {
                unsent = value
            }
            return nil
        }
        if let refused {
            throw refused
        }
        defer { queue.sync { waiting[key] = nil } }
        if answered.wait(timeout: .now() + Self.answerWait) == .timedOut {
            throw ToolError(word: "bluetooth.no_answer", ["device": device])
        }
    }
}

extension Bell: CBPeripheralManagerDelegate {
    // Bluetooth turning off drops the service, so each time it comes on the bell opens afresh.
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        subscribed = []
        unsent = nil
        guard peripheral.state == .poweredOn else { return }
        let bell = CBMutableCharacteristic(type: Self.bellID, properties: [.notify, .write], value: nil, permissions: [.writeable])
        let service = CBMutableService(type: Self.service, primary: true)
        service.characteristics = [bell]
        self.bell = bell
        peripheral.removeAllServices()
        peripheral.add(service)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if error == nil {
            peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.service]])
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        subscribed.insert(central.identifier)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscribed.remove(central.identifier)
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        if let unsent, let bell, peripheral.updateValue(unsent, for: bell, onSubscribedCentrals: nil) {
            self.unsent = nil
        }
    }

    // One response answers every write in the batch.
    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            if let value = request.value {
                waiting[value]?.signal()
            }
        }
        if let first = requests.first {
            peripheral.respond(to: first, withResult: .success)
        }
    }
}

extension ToolError {
    // A word for Go, as the apps say Go's errors, e.g. {"word":"bluetooth.off","args":{}}.
    init(word: String, _ args: [String: String] = [:]) {
        let json = try! JSONSerialization.data(withJSONObject: ["word": word, "args": args])
        self.init(String(decoding: json, as: UTF8.self))
    }
}
