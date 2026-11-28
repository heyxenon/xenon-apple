import Foundation

// This device's screen on the others, the same on a Mac and an iPhone; each
// captures it its own way, in Mac/ and Phone/.
extension Device {
    // Ends the control of this device by the one pressing on it now.
    func stopControl() {
        call("stopControl", [String: String]())
    }
}

// Go's "encode".
struct Encode: Decodable {
    let on: Bool
    let bitrate: Int? // bits a second, while on
    let size: Int? // the long side of the largest picture a watcher shows, when one said
}
