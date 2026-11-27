import SwiftUI

// This device, the others to control and watch, the Bluetooth pairings, and
// leaving the network.
struct DevicesPage: View {
    let device: Device

    private var peers: [Device.Peer] { device.peers }

    var body: some View {
        Form {
            if let said = device.said {
                Section {
                    Label(said, image: "info")
                }
            }
            Section {
                HStack(spacing: Look.Space.m) {
                    DeviceBadge(icon: thisDeviceIcon, online: true)
                    Text(Words.Devices.this(device.name ?? ""))
                        .font(.look(.headline))
                }
            }
            #if os(macOS)
            ThisMac(device: device)
            #endif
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
        .navigationTitle(Words.Devices.title)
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
            Actions(device: device, peer: peer)
        }
    }

    // An online device whose xenon isn't open tells nothing about itself.
    private var xenonClosed: Bool {
        peer.online && peer.state.platform.isEmpty && !device.pressable(peer)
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
            Text("\(why). If you leave anyway, what the other devices haven't copied is lost.")
        }
    }

    private func go(anyway: Bool) {
        leaving = true
        Task {
            do {
                try await leave(anyway)
            } catch {
                why = error.localizedDescription
                refused = true
            }
            leaving = false
        }
    }
}

// A device's icon in a ring that is green while it's online.
private struct DeviceBadge: View {
    let icon: String
    let online: Bool
    @ScaledMetric private var size: CGFloat = 36

    var body: some View {
        Image(icon)
            .foregroundStyle(online ? Look.ink : Look.quiet)
            .frame(width: size, height: size)
            .background(Look.container, in: Circle())
            .overlay {
                Circle().strokeBorder(online ? Look.ok : Look.outline, lineWidth: 2)
            }
            .accessibilityHidden(true)
    }
}

// By the kind a device told the network, whose names match the icons', else
// by its system as Tailscale names it.
func deviceIcon(os: String, kind: String) -> String {
    switch kind {
    case "phone", "tablet", "watch", "tv", "laptop", "desktop", "server": return kind
    default: break
    }
    switch os {
    case "macOS": return "laptop"
    case "iOS", "android": return "phone"
    case "windows", "linux": return "desktop"
    default: return "devices"
    }
}

#if os(macOS)
private let thisDeviceIcon = "laptop"

// Pressing on this Mac needs Accessibility, and watching it needs it to share
// its screen.
private struct ThisMac: View {
    let device: Device

    var body: some View {
        Section {
            if !device.state.presses {
                LabeledContent(Words.Presser.macTurnOnLine) {
                    Button(Words.Common.turnOn) {
                        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
                    }
                }
            }
            Toggle(Words.Share.screen, isOn: Binding(get: { device.state.sharing }, set: device.share))
        } footer: {
            Text(Words.Presser.macAbout)
        }
    }
}
#else
private let thisDeviceIcon = "phone"
#endif
