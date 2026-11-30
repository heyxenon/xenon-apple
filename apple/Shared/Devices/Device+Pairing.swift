import Foundation

extension Device {
    // pair asks buddy to be the keyboard of peer, this iPhone, and pairs
    // with it over Bluetooth LE, where iOS asks the person once.
    func pair(_ peer: String, buddy: String) {
        call("pair", ["device": peer, "buddy": buddy]) { _ in self.bluetoothPairing.stop() }
        bluetoothPairing.start()
    }

    func forget(_ peer: String, buddy: String) {
        call("forget", ["device": peer, "buddy": buddy])
    }
}
