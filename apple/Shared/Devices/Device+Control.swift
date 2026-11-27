import SwiftUI

// Watching and controlling another device, one at a time, in the watch view.
extension Device {
    // remote is the device the remote shows: the one this device controls,
    // or else the one it watches. One at a time.
    var remote: String? { controlled ?? watched }

    // Macs, Android devices and computers show their screens; an iPhone can't yet.
    func canSee(_ peer: Peer) -> Bool {
        peer.online && ["macos", "android", "windows", "linux"].contains(peer.state.platform)
    }

    // pressable says whether something can press on peer: peer itself, or a
    // device paired with it as its keyboard, this one too.
    func pressable(_ peer: Peer) -> Bool {
        peer.state.presses || ([state] + peers.map(\.state)).contains { $0.buddyFor?.contains(peer.name) == true }
    }

    // Opens peer's screen and takes control of it. Taking control asks the
    // person there; when they say no, the screen stays, watch-only, with why.
    func take(_ peer: Peer) {
        if canSee(peer) {
            watch(peer.name)
        }
        if pressable(peer) {
            control(peer)
        }
    }

    // control starts pressing on peer; the watch view shows it once it has.
    func control(_ peer: Peer) {
        call("control", ["target": peer.name]) { ok in
            if ok {
                self.controlled = peer.name
            }
        }
    }

    func watch(_ device: String) {
        open(device, control: false)
        call("watch", WatchCall(device: device, size: largestPicture))
    }

    // Shows the watch view of device; with control, presses go to it too.
    func open(_ device: String, control: Bool) {
        watched = device
        picturing = false
        watchEnded = nil
        if control {
            controlled = device
        }
    }

    // Takes control of the device being watched, found by name among the peers.
    func takeControl(of name: String) {
        if let peer = peers.first(where: { $0.name == name }) {
            control(peer)
        }
    }

    // Stops pressing on the device controlled, and keeps watching it.
    func release() {
        if let controlled { call("release", ["target": controlled]) }
        controlled = nil
    }

    // Stops watching, saying why, and keeps the view up until the person closes it.
    func endWatch(_ why: String) {
        if let watched { call("unwatch", ["device": watched]) }
        watched = nil
        watchEnded = why
    }

    // close lets go of the device in the remote, stops watching it, and puts
    // the watch view away.
    func close() {
        if let controlled { call("release", ["target": controlled]) }
        if let watched { call("unwatch", ["device": watched]) }
        controlled = nil
        watched = nil
        watchEnded = nil
    }

}

private struct WatchCall: Encodable {
    let device: String
    let size: Int
}

// The long side of this device's screen in pixels, the largest picture the watch view shows.
private var largestPicture: Int {
    #if os(macOS)
    guard let screen = NSScreen.main else { return 0 }
    return Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
    #else
    let size = UIScreen.main.nativeBounds.size
    return Int(max(size.width, size.height))
    #endif
}

