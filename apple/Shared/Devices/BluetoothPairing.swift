import CoreBluetooth

// BluetoothPairing pairs this iPhone with the buddy showing xenon's pairing
// service nearby, by reading its one value, which only a paired device may:
// iOS asks the person to pair right here, so they never open Settings.
final class BluetoothPairing: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    // The same on every buddy (Radio.kt, Radio.Linux.cs).
    private static let pairing = CBUUID(string: "467FD1C1-B93D-4D88-BF24-DBAE665F1920")
    private static let paired = CBUUID(string: "CA3268B8-20C2-41DB-B718-E60CEBEB1DA3")

    private var central: CBCentralManager?
    private var buddy: CBPeripheral?

    func start() {
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func stop() {
        central?.stopScan()
        if let buddy { central?.cancelPeripheralConnection(buddy) }
        central = nil
        buddy = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { central.scanForPeripherals(withServices: [Self.pairing]) }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        central.stopScan()
        buddy = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.pairing])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.pairing }) else { return }
        peripheral.discoverCharacteristics([Self.paired], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let value = service.characteristics?.first(where: { $0.uuid == Self.paired }) else { return }
        peripheral.readValue(for: value)
    }

    // The read comes back once the person paired, or with an error if they didn't.
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        stop()
    }
}
