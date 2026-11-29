import SwiftUI

// This device, the others to control and watch, the Bluetooth pairings, and
// leaving the network.
struct DevicesPage: View {
    let device: Device

    private var peers: [Device.Peer] { device.peers }
    private let saidRow = "said"

    var body: some View {
        ScrollViewReader { page in
            form
                // What a button far down the page says shows at its top.
                .onChange(of: device.said) { _, said in
                    if said != nil {
                        page.scrollTo(saidRow)
                    }
                }
        }
        .navigationTitle(Words.Devices.title)
    }

    private var form: some View {
        Form {
            if let said = device.said {
                Section {
                    Label(said, image: "info")
                        .id(saidRow)
                }
            }
            Section {
                HStack(spacing: Look.Space.m) {
                    DeviceBadge(icon: thisDeviceIcon, online: true)
                    Text(Words.Devices.this(device.name ?? ""))
                        .font(.look(.headline))
                }
            }
            ThisScreen(device: device)
            Section {
                ForEach(peers) { peer in
                    PeerRow(device: device, peer: peer)
                }
                if peers.isEmpty {
                    Text(Words.Devices.alone)
                        .foregroundStyle(Look.quiet)
                }
            } header: {
                Text(Words.Devices.others)
            }
            Pairings(device: device)
            LeaveNetwork(alone: peers.isEmpty, leave: device.leave)
        }
        .formStyle(.grouped)
        .readableWidth()
    }
}

// Who watches this device's screen now, and who controls it, each with Stop.
private struct ThisScreen: View {
    let device: Device

    var body: some View {
        if !device.watchers.isEmpty || !device.state.controlledBy.isEmpty {
            section
        }
    }

    private var section: some View {
        Section {
            if !device.watchers.isEmpty {
                showing
            }
            if !device.state.controlledBy.isEmpty {
                LabeledContent(Words.Control.controlledBy(device.state.controlledBy)) {
                    Button(Words.Common.stop, action: device.stopControl)
                }
            }
        }
    }

    // An iPhone shows its screen only once the person starts it.
    @ViewBuilder private var showing: some View {
        let watchers = device.watchers.formatted()
        #if os(macOS)
        LabeledContent(Words.Share.showingMac(watchers)) {
            Button(Words.Share.stopShowing, action: device.stopShowing)
        }
        #else
        if device.broadcast.on {
            LabeledContent(Words.Share.showingPhone(watchers)) {
                Button(Words.Share.stopShowing, action: device.stopShowing)
            }
        } else {
            LabeledContent(Words.Share.showPhone(watchers)) {
                Button(Words.Share.show, action: device.broadcast.pick)
            }
        }
        #endif
    }
}

// Another device, with what this one can do with it.
private struct PeerRow: View {
    let device: Device
    let peer: Device.Peer

    var body: some View {
        HStack(spacing: Look.Space.m) {
            HStack(spacing: Look.Space.m) {
                DeviceBadge(icon: peer.icon, online: peer.online)
                VStack(alignment: .leading, spacing: 2) {
                    Text(peer.shownName)
                    Group {
                        if xenonClosed {
                            Text(Words.Control.openXenon)
                        } else if peer.online {
                            Text(Words.Devices.statusOnline)
                        } else {
                            Text(Words.Devices.statusOffline)
                        }
                    }
                    .font(.look(.caption))
                    .foregroundStyle(Look.quiet)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Look.Space.s)
            ControlButton(device: device, peer: peer)
        }
    }

    // An online device whose xenon isn't open tells nothing about itself.
    private var xenonClosed: Bool {
        peer.online && peer.state.platform.isEmpty && !device.pressable(peer)
    }
}

// Control: peer's screen opens here and this device takes control, for an
// online device that shares its screen or can be pressed on. One that can't
// be pressed on, such as an iPhone with no keyboard paired, is only watched.
private struct ControlButton: View {
    let device: Device
    let peer: Device.Peer

    var body: some View {
        if device.remote == nil && peer.online && (device.canSee(peer) || device.pressable(peer)) {
            Button(device.pressable(peer) ? Words.Control.take : Words.Control.watch) { device.take(peer) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }
}

// Asks first, and offers to leave anyway when the other devices can't keep
// the chats.
private struct LeaveNetwork: View {
    let alone: Bool
    let leave: (_ anyway: Bool) async throws -> Void
    @State private var asking = false
    @State private var leaving = false
    @State private var refused = false
    @State private var why = ""

    var body: some View {
        Section {
            Button(role: .destructive) {
                asking = true
            } label: {
                if leaving {
                    HStack(spacing: Look.Space.s) {
                        ProgressView()
                            .controlSize(.small)
                        Text(Words.Leave.leaving)
                    }
                } else {
                    Text(Words.Leave.network)
                }
            }
            .disabled(leaving)
        }
        .confirmationDialog(Words.Leave.ask, isPresented: $asking, titleVisibility: .visible) {
            Button(Words.Common.leave, role: .destructive) { go(anyway: alone) }
        } message: {
            if alone {
                Text(Words.Leave.alone)
            } else {
                Text(Words.Leave.kept)
            }
        }
        .alert(Words.Leave.couldnt, isPresented: $refused) {
            Button(Words.Leave.anyway, role: .destructive) { go(anyway: true) }
            Button(Words.Common.cancel, role: .cancel) {}
        } message: {
            Text(Words.Leave.couldntWhy(why))
        }
    }

    private func go(anyway: Bool) {
        leaving = true
        Task {
            do {
                try await leave(anyway)
            } catch {
                why = error.said
                refused = true
            }
            leaving = false
        }
    }
}
