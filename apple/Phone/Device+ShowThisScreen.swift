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
    func offering(_ showing: Bool) {
        tell(["offering": showing])
    }

    // Tells the network whether xenon is the app in front, where iOS lets it
    // offer the broadcast: behind other apps, its keyboard brings it forward first.
    func tellFront(_ front: Bool) {
        tell(["front": front])
    }

    // tell changes this iPhone's state as the others see it. Unlike call, it
    // leaves what the screen says as it is.
    private func tell(_ state: [String: Bool]) {
        let state = String(decoding: try! JSONEncoder().encode(state), as: UTF8.self)
        Thread { [xenon] in _ = try? xenon?.call("set", args: state) }.start()
    }

    func stopSharing() {
        broadcast.ask(.init(stop: Words.Share.nobodyWatching))
    }
}
