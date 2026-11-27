import SwiftUI

// Control: peer's screen opens here and this device takes control, for an
// online device that shares its screen or can be pressed on.
struct Actions: View {
    let device: Device
    let peer: Device.Peer

    var body: some View {
        if device.remote == nil && peer.online && (device.canSee(peer) || device.pressable(peer)) {
            Button(Words.Control.take) { device.take(peer) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}

// Who controls this device and what it controls, each through a Bluetooth
// pairing, as sections of the devices page.
struct Pairings: View {
    let device: Device

    var body: some View {
        section(controlsThis, device.control.controlling, buddy: true)
        section(thisControls, device.control.controlled, buddy: false)
        if !device.control.hint.isEmpty {
            Section {
                Text(device.control.hint)
                    .foregroundStyle(Look.quiet)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [Device.Row]?, buddy: Bool) -> some View {
        if let rows, !rows.isEmpty {
            Section(title) {
                ForEach(rows) { Pairing(device: device, row: $0, buddy: buddy) }
            }
        }
    }
}

// Pairing is one row of Pairings: a buddy row is a device that controls this
// one, any other a device this one controls. Neither an iPhone nor a Mac can
// tell its own Bluetooth name, so a buddy pairing asks for it too.
struct Pairing: View {
    let device: Device
    let row: Device.Row
    let buddy: Bool
    @State private var asking = false
    @State private var bluetooth = ""

    var body: some View {
        HStack {
            Text(row.device).foregroundStyle(row.online ? Look.ink : Look.quiet)
            Spacer(minLength: Look.Space.s)
            if row.paired {
                Text(Words.Control.paired).foregroundStyle(Look.quiet)
                if !buddy || row.online { // a buddy forgets this device itself, so it has to be online to
                    Button(Words.Control.forget) { buddy ? device.forget(device.name ?? "", buddy: row.device) : device.forget(row.device) }
                }
            } else if row.online {
                Button(Words.Control.pair) {
                    bluetooth = ""
                    asking = true
                }
                .alert(buddy ? thisBluetoothName : Words.Pair.title(row.device), isPresented: $asking) {
                    TextField(buddy ? Words.Pair.nameShort : Words.Pair.name, text: $bluetooth)
                    Button(Words.Control.pair) { buddy ? device.pair(device.name ?? "", bluetooth, buddy: row.device) : device.pair(row.device, bluetooth) }
                    Button(Words.Common.cancel, role: .cancel) {}
                } message: {
                    Text(buddy ? Words.Pair.nameHere : Words.Pair.nameOn(row.device))
                }
            }
        }
        if !row.busy.isEmpty {
            Text(buddy ? busyThroughThis(row.busy) : Words.Control.busy(row.busy))
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
        }
    }
}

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

    // Ends every watch of this screen.
    func stopShowing() {
        call("stopShowing", [String: String]())
    }

    // Ends the control of this device by the one pressing on it now.
    func stopControl() {
        call("stopControl", [String: String]())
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

// Words that name this device, which differ between a Mac and an iPhone.
#if os(macOS)
private let controlsThis = Words.Control.controlsThisMac
private let thisControls = Words.Control.thisMacControls
private let thisBluetoothName = Words.Pair.thisMacName
private func busyThroughThis(_ device: String) -> String { Words.Control.busyThroughMac(device) }
#else
private let controlsThis = Words.Control.controlsThisIphone
private let thisControls = Words.Control.thisIphoneControls
private let thisBluetoothName = Words.Pair.thisIphoneName
private func busyThroughThis(_ device: String) -> String { Words.Control.busyThroughIphone(device) }
#endif
