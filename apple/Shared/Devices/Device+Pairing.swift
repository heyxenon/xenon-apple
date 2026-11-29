import Foundation

extension Device {
    // pair makes this Mac peer's Bluetooth keyboard once the person accepts
    // on both; with buddy, it asks buddy to be the keyboard of peer, this device.
    func pair(_ peer: String, _ bluetooth: String, buddy: String = "") {
        call("pair", ["device": peer, "bluetooth": bluetooth, "buddy": buddy]) { ok in
            if ok { self.said = nil }
        }
        said = buddy.isEmpty
            ? Words.Pair.howMac(peer)
            : Words.Pair.howIphone(buddy)
    }

    func forget(_ peer: String, buddy: String = "") {
        call("forget", ["device": peer, "buddy": buddy])
    }
}
