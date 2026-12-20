import SwiftUI

// Where the person manages the devices of their network from this one.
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
                    Text(Words.Devices.this(device.state.label.isEmpty ? device.name ?? "" : device.state.label))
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
                AddDevice(device: device)
            } header: {
                Text(Words.Devices.others)
            }
            ControlsThis(device: device)
            LeaveNetwork(alone: peers.isEmpty, leave: device.leave)
            #if os(iOS) || STORE
                DeleteAccount(delete: device.deleteAccount)
            #endif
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
                LabeledContent(Words.Control.controlledBy(device.shownName(of: device.state.controlledBy))) {
                    Button(Words.Common.stop, action: device.stopControl)
                }
            }
        }
    }

    // An iPhone shows its screen only while its broadcast runs.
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
            }
        #endif
    }
}

// Another device, with what this one can do with it. Any device can be
// removed, online or not, such as a lost phone.
private struct PeerRow: View {
    let device: Device
    let peer: Device.Peer
    @State private var asking = false

    // A long name or large text moves the buttons under the name, so neither
    // squeezes the other into breaking mid-word.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Look.Space.m) {
                label
                Spacer(minLength: Look.Space.s)
                actions
            }
            VStack(alignment: .leading, spacing: Look.Space.s) {
                label
                actions
            }
        }
        .confirmationDialog(Words.Devices.removeAsk(peer.shownName), isPresented: $asking, titleVisibility: .visible) {
            Button(Words.Common.remove, role: .destructive) { device.remove(peer) }
        } message: {
            Text(Words.Devices.removeAbout)
        }
    }

    private var label: some View {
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
    }

    private var actions: some View {
        HStack(spacing: Look.Space.s) {
            PeerActions(device: device, peer: peer)
            Button(Words.Common.remove, role: .destructive) { asking = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .fixedSize()
    }

    // An online device whose xenon isn't open tells nothing about itself.
    private var xenonClosed: Bool {
        peer.online && peer.state.platform.isEmpty && !device.pressable(peer)
    }
}

// Watch opens an online device's screen here, and Control also takes control
// of it when something can press on it.
private struct PeerActions: View {
    let device: Device
    let peer: Device.Peer

    var body: some View {
        if device.remote == nil && peer.online {
            HStack(spacing: Look.Space.s) {
                if device.canSee(peer) {
                    Button(Words.Control.watch) { device.watch(peer.name) }
                }
                if device.pressable(peer) {
                    Button(Words.Control.take) { device.take(peer) }
                }
            }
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

// Asks first, as it takes every device off the network and deletes its chats.
private struct DeleteAccount: View {
    let delete: () async throws -> Void
    @State private var asking = false
    @State private var deleting = false
    @State private var failure: String?

    var body: some View {
        Section {
            Button(role: .destructive) {
                asking = true
            } label: {
                if deleting {
                    HStack(spacing: Look.Space.s) {
                        ProgressView()
                            .controlSize(.small)
                        Text(Words.Leave.deleting)
                    }
                } else {
                    Text(Words.Leave.delete)
                }
            }
            .disabled(deleting)
        } footer: {
            if let failure {
                Label(failure, image: "warning")
                    .foregroundStyle(Look.fail)
            }
        }
        .confirmationDialog(Words.Leave.deleteAsk, isPresented: $asking, titleVisibility: .visible) {
            Button(Words.Common.delete, role: .destructive, action: go)
        } message: {
            Text(Words.Leave.deleteAbout)
        }
    }

    private func go() {
        deleting = true
        Task {
            do {
                try await delete()
                failure = nil
            } catch {
                failure = error.said
            }
            deleting = false
        }
    }
}
