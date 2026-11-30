import Foundation

// This iPhone's screen on the other devices: Go asks for frames while anyone
// watches, and the broadcast extension captures them once the person starts it.
extension Device {
    // Ends every watch of this screen, and the broadcast with it.
    func stopShowing() {
        call("stopShowing", [String: String]())
        broadcast.ask(.init(stop: Words.Share.youStopped))
    }

    // Go's "encode".
    func encode(_ asked: Encode) {
        broadcast.ask(asked.on && asked.bitrate != nil ? .init(bitrate: asked.bitrate, size: asked.size) : .init(stop: Words.Share.nobodyWatching))
    }

    // Go's "keyframe".
    func keyFrame() {
        broadcast.ask(.init(keyFrame: true))
    }

    // Tells the network whether the sheet that starts the broadcast shows, so
    // this iPhone's Bluetooth keyboard presses Start Sharing only then.
    // Unlike call, it leaves what the screen says as it is.
    func offering(_ showing: Bool) {
        let state = String(decoding: try! JSONEncoder().encode(["offering": showing]), as: UTF8.self)
        Thread { [xenon] in _ = try? xenon?.call("set", args: state) }.start()
    }

    func stopSharing() {
        broadcast.ask(.init(stop: Words.Share.nobodyWatching))
    }
}
