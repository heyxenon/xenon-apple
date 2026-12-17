import SwiftUI

// Another device's screen, edge to edge on black, with a bar that
// fades away and comes back with the pointer or a tap.
struct WatchView: View {
    let device: Device
    @State private var barShown = true
    @State private var pokes = 0  // each poke restarts the bar's fade
    @State private var typing = false  // the iPhone's typing field shows

    private var name: String { device.remote ?? "" }

    var body: some View {
        ZStack(alignment: .bottom) {
            Look.video
                .ignoresSafeArea()  // else the iPhone's status bar sits on a white band
            // A new picture for each watch, so nothing of the last one shows.
            Picture(device: device)
                .id(device.watched)
                .opacity(device.watchEnded == nil ? 1 : 0.4)
            if let note {
                Text(note)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Look.onPill)
                    .padding(Look.Space.m)
                    .frame(maxHeight: .infinity, alignment: device.picturing ? .top : .center)
                    .allowsHitTesting(false)
            }
            if let ended = device.watchEnded {
                Ended(text: ended, close: device.close)
            }
            WatchBar(device: device, name: name, typing: $typing)
                .padding(Look.Space.l)
                .opacity(barShown || device.watchEnded != nil ? 1 : 0)
                .animation(.easeOut(duration: Look.Motion.move), value: barShown)
            #if os(iOS)
                if typing, let controlled = device.controlled {
                    Typing(device: device, controlled: controlled)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            #endif
        }
        .font(.look(.body))
        .tint(Look.strong)
        #if os(macOS)
            .onContinuousHover { _ in poke() }
            // While only watching, the picture moves the floating window; while controlling, clicks go to the device.
            .gesture(WindowDragGesture(), including: device.controlled == nil ? .all : .none)
        #else
            .simultaneousGesture(TapGesture().onEnded(poke))
        #endif
        .task(id: pokes) { await fadeBar() }
        .task(id: device.watched) { await giveUpOnSilence() }
        .onChange(of: device.controlled) { _, now in
            if now == nil {
                typing = false
            }
        }
    }

    // What to say over the picture: why control ended or never started, that
    // a controlled device shows no screen, or that the screen is still coming.
    private var note: String? {
        guard device.watchEnded == nil else { return nil }
        if let said = device.said {
            return said
        }
        if device.watched == nil, let controlled = device.controlled {
            return Words.Control.noPicture(device.shownName(of: controlled))
        }
        return device.picturing ? nil : Words.Watching.asking(device.shownName(of: name))
    }

    private func poke() {
        barShown = true
        pokes += 1
    }

    private func fadeBar() async {
        try? await Task.sleep(for: .seconds(barFade))
        if !Task.isCancelled {
            barShown = false
        }
    }

    // A screen that sends nothing for two minutes isn't coming; until then
    // its person may still be answering a prompt to share it, as Linux and Android ask.
    private func giveUpOnSilence() async {
        guard let watched = device.watched else { return }
        try? await Task.sleep(for: .seconds(120))
        guard !Task.isCancelled, device.watched == watched, !device.picturing else { return }
        device.endWatch(Words.Watching.didntArrive(device.shownName(of: watched)))
    }
}

// The bar: the device's name, then icons for control, the iPhone's keyboard
// while controlling, a larger or smaller picture, and close. Each icon's word
// is its help and its accessibility label.
private struct WatchBar: View {
    let device: Device
    let name: String
    @Binding var typing: Bool

    var body: some View {
        HStack(spacing: Look.Space.m) {
            Text(device.shownName(of: name))
                .font(.look(.caption))
                .lineLimit(1)
                #if os(macOS)
                    .gesture(WindowDragGesture())  // the name always moves the floating window
                #endif
            if controlling || canControl {
                icon("control", controlling ? Words.Watching.stopControlling : Words.Watching.takeControl, accent: controlling) {
                    if controlling {
                        device.release()
                    } else if let peer {
                        device.control(peer)
                    }
                }
            }
            #if os(iOS)
                if controlling {
                    icon("keyboard", Words.Watching.keyboard, accent: typing) { typing.toggle() }
                }
                icon("pip", Words.Control.small) { device.player?.startCorner?() }
            #else
                icon(
                    WatchPanel.shared.isFull ? "pip" : "full-screen",
                    WatchPanel.shared.isFull ? Words.Control.small : Words.Watching.fullScreen
                ) {
                    WatchPanel.shared.toggleFullScreen()
                }
                .keyboardShortcut("f", modifiers: [.control, .command])
            #endif
            icon("close", Words.Common.close, action: device.close)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Look.onPill)
        .padding(.horizontal, Look.Space.l)
        .padding(.vertical, Look.Space.s)
        .background(Look.pill, in: Capsule())
    }

    private var controlling: Bool { device.controlled != nil }

    private var peer: Device.Peer? { device.peers.first { $0.name == name } }

    private var canControl: Bool { peer.map(device.pressable) ?? false }

    private func icon(_ image: String, _ word: String, accent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(word, image: image)
                .labelStyle(.iconOnly)
                .foregroundStyle(accent ? Look.link : Look.onPill)
        }
        .help(word)
    }
}

// Why the screen stopped coming, over the dimmed last picture.
private struct Ended: View {
    let text: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: Look.Space.m) {
            Text(text)
                .foregroundStyle(Look.onPill)
                .multilineTextAlignment(.center)
            Button(Words.Common.close, action: close)
                .buttonStyle(.primary)
        }
        .padding(Look.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if os(iOS)
    // Types on the device controlled, as Android's remote does: the field sends
    // what changes in it, and the buttons press the keys a phone's keyboard lacks.
    private struct Typing: View {
        let device: Device
        let controlled: String
        @State private var typed = ""

        var body: some View {
            VStack {
                TextField(Words.Control.typeOn(device.shownName(of: controlled)), text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: typed) { was, now in
                        let same = zip(was, now).prefix { $0 == $1 }.count
                        for _ in 0..<(was.count - same) { press("backspace") }
                        if now.count > same { device.send(["text": String(now.dropFirst(same))]) }
                    }
                HStack {
                    Button(Words.Common.back) { press("back") }
                    Button(Words.Control.home) { press("home") }
                    Button(Words.Control.enter) {
                        press("enter")
                        typed = ""
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding(Look.Space.m)
        }

        private func press(_ name: String) {
            device.send(["key": ["name": name, "down": true]])
            device.send(["key": ["name": name, "down": false]])
        }
    }

    // Touch fades the bar later than the pointer does.
    private let barFade = 4.0
#else
    private let barFade = 3.0
#endif
