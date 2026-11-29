import Foundation

extension Device {
    // pair asks buddy to be the keyboard of peer, this iPhone, once the
    // person pairs it from this iPhone's Bluetooth settings.
    func pair(_ peer: String, buddy: String) {
        call("pair", ["device": peer, "buddy": buddy]) { ok in
            if ok { self.said = nil }
        }
        said = Words.Pair.howIphone(shownName(buddy))
    }

    // The name a device goes by in Bluetooth settings: its own label.
    private func shownName(_ device: String) -> String {
        peers.first { $0.name == device }?.shownName ?? device
    }

    func forget(_ peer: String, buddy: String) {
        call("forget", ["device": peer, "buddy": buddy])
    }
}
