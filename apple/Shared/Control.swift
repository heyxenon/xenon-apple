import SwiftUI

// Actions are what this device can do with peer: press on it, watch its
// screen, and be its Bluetooth keyboard, which only a Mac can.
struct Actions: View {
    let device: Device
    let peer: Device.Peer
    @State private var asking = false
    @State private var bluetooth = ""

    var body: some View {
        if device.remote == nil {
            if device.pressable(peer) {
                Button("Control") { device.control(peer) }
            }
            if ["android", "macos"].contains(peer.state.platform) { // one not sharing is asked to
                Button("Watch") { device.watch(peer.name) }
            }
        }
        if device.state.buddyFor?.contains(peer.name) == true {
            Button("Forget") { device.forget(peer.name) }
        } else if device.state.buddy, ["ios", "ipados"].contains(peer.state.platform) {
            Button("Be its keyboard") {
                bluetooth = peer.state.bluetooth
                asking = true
            }
            .alert("Be \(peer.name)'s keyboard", isPresented: $asking) {
                TextField("Its Bluetooth name", text: $bluetooth)
                Button("Pair") { device.pair(peer.name, bluetooth) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It is the name in Settings › General › About on \(peer.name). Open Settings › Bluetooth there and keep it open.")
            }
        }
    }
}

// Remote is the device this one controls or watches, until the person lets go.
struct Remote: View {
    let device: Device
    #if os(macOS)
    @Environment(\.dismissWindow) private var dismissWindow
    #else
    @State private var typed = ""
    #endif

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let controlled = device.controlled {
                    Text("Controlling \(controlled)")
                    Spacer()
                    Button("Release", action: device.close)
                } else if let watched = device.watched {
                    Text("Watching \(watched)")
                    Spacer()
                    Button("Stop watching", action: device.close)
                }
            }
            .padding(12)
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
        }
        .interactiveDismissDisabled(device.controlled != nil) // a drag on the picture is for the device controlled
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 320)
        .onChange(of: device.remote) { if $1 == nil { dismissWindow(id: "remote") } }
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
    // on both.
    func pair(_ peer: String, _ bluetooth: String) {
        call("pair", ["device": peer, "bluetooth": bluetooth]) { ok in
            if ok { self.said = nil }
            self.readState()
        }
        said = "Tap Pair on \(peer) when it asks, and Connect here if this Mac asks."
    }

    func forget(_ peer: String) {
        call("forget", ["device": peer]) { _ in self.readState() }
    }
}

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
        .padding(.horizontal, 12)
    }

    private func press(_ name: String) {
        device.send(["key": ["name": name, "down": true]])
        device.send(["key": ["name": name, "down": false]])
    }
}
#endif
