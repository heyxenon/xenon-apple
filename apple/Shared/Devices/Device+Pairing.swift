import Foundation

extension Device {
    // pair asks buddy to be the keyboard of peer, this iPhone, once the
    // person pairs it from this iPhone's Bluetooth settings.
    func pair(_ peer: String, buddy: String) {
        call("pair", ["device": peer, "buddy": buddy]) { ok in
            if ok { self.said = nil }
        }
        said = Words.Pair.howIphone(shownName(of: buddy))
    }

    func forget(_ peer: String, buddy: String) {
        call("forget", ["device": peer, "buddy": buddy])
    }
}
