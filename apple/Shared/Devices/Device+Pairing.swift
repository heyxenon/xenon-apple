import Foundation

extension Device {
    // pair makes this Mac peer's Bluetooth keyboard once the person pairs
    // peer with it from peer's Bluetooth settings; with buddy, it asks buddy
    // to be the keyboard of peer, this device.
    func pair(_ peer: String, buddy: String = "") {
        call("pair", ["device": peer, "buddy": buddy]) { ok in
            if ok { self.said = nil }
        }
        said = buddy.isEmpty ? Words.Pair.howMac(peer) : Words.Pair.howIphone(shownName(buddy))
    }

    // The name a device goes by in Bluetooth settings: its own label.
    private func shownName(_ device: String) -> String {
        peers.first { $0.name == device }?.shownName ?? device
    }

    func forget(_ peer: String, buddy: String = "") {
        call("forget", ["device": peer, "buddy": buddy])
    }
}
