import AVFoundation
import SwiftUI

// Actions are what this device can do with peer: press on it and watch its
// screen.
struct Actions: View {
    let device: Device
    let peer: Device.Peer

    var body: some View {
        if device.remote == nil {
            HStack(spacing: Space.s) {
                if device.pressable(peer) {
                    Button("Control") { device.control(peer) }
                }
                if ["android", "macos"].contains(peer.state.platform) { // one not sharing is asked to
                    Button("Watch") { device.watch(peer.name) }
                }
            }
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
        section("Controls this \(deviceWord)", device.control.controlling, buddy: true)
        section("This \(deviceWord) controls", device.control.controlled, buddy: false)
        if !device.control.hint.isEmpty {
            Section {
                Text(device.control.hint)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ rows: [Device.Row]?, buddy: Bool) -> some View {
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
            Text(row.device).foregroundStyle(row.online ? .primary : .secondary)
            Spacer(minLength: Space.s)
            if row.paired {
                Text("Paired").foregroundStyle(.secondary)
                if !buddy || row.online { // a buddy forgets this device itself, so it has to be online to
                    Button("Forget") { buddy ? device.forget(device.name ?? "", buddy: row.device) : device.forget(row.device) }
                }
            } else if row.online {
                Button("Pair") {
                    bluetooth = ""
                    asking = true
                }
                .alert(buddy ? "This \(deviceWord)'s Bluetooth name" : "Be \(row.device)'s keyboard", isPresented: $asking) {
                    TextField(buddy ? "Bluetooth name" : "Its Bluetooth name", text: $bluetooth)
                    Button("Pair") { buddy ? device.pair(device.name ?? "", bluetooth, buddy: row.device) : device.pair(row.device, bluetooth) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(buddy ? "It is the name in Settings › General › About › Name. Open Settings › Bluetooth here and keep it open." : "It is the name in Settings › General › About on \(row.device). Open Settings › Bluetooth there and keep it open.")
                }
            }
        }
        if !row.busy.isEmpty {
            Text(buddy ? "\(row.busy) is controlling this \(deviceWord) through it" : "\(row.busy) is controlling it")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// Remote is the device this one controls or watches, until the person lets go.
struct Remote: View {
    let device: Device
    #if os(macOS)
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var full: NSRect? // the window's frame while it is small
    #else
    @State private var typed = ""
    #endif

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let controlled = device.controlled {
                    Label("Controlling \(controlled)", systemImage: "cursorarrow.motionlines")
                    Spacer()
                    Button("Release", action: device.close)
                        .buttonStyle(.borderedProminent)
                } else if let watched = device.watched {
                    Label("Watching \(watched)", systemImage: "eye")
                    Spacer()
                    #if os(macOS)
                    Button(full == nil ? "Small" : "Back to full", action: corner)
                    #endif
                    Button("Stop watching", action: device.close)
                        .buttonStyle(.borderedProminent)
                }
            }
            .font(.headline)
            .padding(Space.m)
            #if os(iOS)
            if let controlled = device.controlled {
                typing(on: controlled)
            }
            #endif
            // A new picture for each watch, so nothing of the last one shows.
            Picture(device: device)
                .id(device.watched)
                .overlay {
                    if device.watched == nil, let controlled = device.controlled {
                        Text("\(controlled) doesn't share its screen. This space stands for it, edge to edge.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding()
                            .allowsHitTesting(false)
                    }
                }
            if let said = device.said {
                Text(said)
                    .foregroundStyle(.secondary)
                    .padding(Space.m)
            }
        }
        .interactiveDismissDisabled(device.controlled != nil) // a drag on the picture is for the device controlled
        #if os(macOS)
        .frame(minWidth: full == nil ? 480 : nil, minHeight: full == nil ? 320 : nil)
        .onChange(of: device.remote) {
            if $1 == nil {
                if full != nil { corner() } // macOS opens the next remote in this window: full size again
                dismissWindow(id: "remote")
            }
        }
        .onDisappear(perform: device.close)
        #endif
    }
}

extension Device {
    // remote is the device the remote shows: the one this device controls,
    // or else the one it watches. One at a time.
    var remote: String? { controlled ?? watched }

    // pressable says whether something can press on peer: peer itself, or a
    // device paired with it as its keyboard, this one too.
    func pressable(_ peer: Peer) -> Bool {
        peer.state.presses || ([state] + peers.map(\.state)).contains { $0.buddyFor?.contains(peer.name) == true }
    }

    // control starts pressing on peer, and watching it when it shares its
    // screen. The remote opens once control has started.
    func control(_ peer: Peer) {
        call("control", ["target": peer.name]) { ok in
            guard ok else { return }
            self.controlled = peer.name
            if peer.state.sharing { self.watch(peer.name) }
        }
    }

    func watch(_ device: String) {
        watched = device
        call("watch", ["device": device])
    }

    // close lets go of the device in the remote and stops watching it.
    func close() {
        if let controlled { call("release", ["target": controlled]) }
        if let watched { call("unwatch", ["device": watched]) }
        controlled = nil
        watched = nil
    }

    // pair makes this Mac peer's Bluetooth keyboard once the person accepts
    // on both; with buddy, it asks buddy to be the keyboard of peer, this device.
    func pair(_ peer: String, _ bluetooth: String, buddy: String = "") {
        call("pair", ["device": peer, "bluetooth": bluetooth, "buddy": buddy]) { ok in
            if ok { self.said = nil }
        }
        said = buddy.isEmpty
            ? String(localized: "Tap Pair on \(peer) when it asks, and Connect here if this Mac asks.")
            : String(localized: "Tap Pair here when it asks, and on \(buddy) if it asks.")
    }

    func forget(_ peer: String, buddy: String = "") {
        call("forget", ["device": peer, "buddy": buddy])
    }
}

#if os(macOS)
extension Remote {
    // corner floats the remote over every window, on every space, small in
    // the top right of its screen, or puts it back as it was. It stays 360
    // wide for the bar above the picture, so a tall picture has room beside it.
    func corner() {
        guard let window = NSApp.keyWindow, let screen = window.screen else { return }
        if let full {
            window.level = .normal
            window.collectionBehavior.subtract([.canJoinAllSpaces, .fullScreenAuxiliary])
            window.setFrame(full, display: true, animate: true)
            self.full = nil
            return
        }
        full = window.frame
        window.level = .floating
        window.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
        let picture = AVMakeRect(aspectRatio: device.player?.size ?? CGSize(width: 16, height: 9), insideRect: CGRect(x: 0, y: 0, width: 360, height: 360))
        let header = window.contentLayoutRect.height - (device.player?.layer.bounds.height ?? 0)
        var frame = window.frameRect(forContentRect: CGRect(x: 0, y: 0, width: 360, height: picture.height + header))
        frame.origin = CGPoint(x: screen.visibleFrame.maxX - frame.width, y: screen.visibleFrame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: true)
    }
}
#endif

#if os(iOS)
extension Remote {
    // typing types on the device controlled, as Android's remote does: the
    // field sends what changes in it, and the buttons press the keys a phone's
    // keyboard lacks.
    func typing(on controlled: String) -> some View {
        VStack {
            TextField("Type on \(controlled)", text: $typed)
                .onChange(of: typed) { was, now in
                    let same = zip(was, now).prefix { $0 == $1 }.count
                    for _ in 0..<(was.count - same) { press("backspace") }
                    if now.count > same { device.send(["text": String(now.dropFirst(same))]) }
                }
            HStack {
                Button("Back") { press("back") }
                Button("Home") { press("home") }
                Button("Enter") {
                    press("enter")
                    typed = ""
                }
            }
        }
        .padding(.horizontal, Space.m)
    }

    private func press(_ name: String) {
        device.send(["key": ["name": name, "down": true]])
        device.send(["key": ["name": name, "down": false]])
    }
}
#endif
