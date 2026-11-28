import Foundation

// This iPhone's screen on the other devices: Go asks for frames while anyone
// watches, and the broadcast extension captures them once the person starts it.
extension Device {
    // Ends every watch of this screen, and the broadcast with it.
    func stopShowing() {
        call("stopShowing", [String: String]())
        broadcast.ask(.init(stop: true))
    }

    // Go's "encode".
    func encode(_ asked: Encode) {
        encoding = asked.on
        broadcast.ask(asked.on && asked.bitrate != nil ? .init(bitrate: asked.bitrate, size: asked.size) : .init(stop: true))
    }

    // Go's "keyframe".
    func keyFrame() {
        broadcast.ask(.init(keyFrame: true))
    }

    func stopSharing() {
        broadcast.ask(.init(stop: true))
    }
}
