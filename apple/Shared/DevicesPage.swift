import SwiftUI
#if os(macOS)
import ServiceManagement
#endif

// This device, the others to control and watch, the Bluetooth pairings, and
// leaving the network.
struct DevicesPage: View {
    let device: Device

    private var peers: [Device.Peer] { device.peers }

    var body: some View {
        Form {
            if let said = device.said {
                Section {
                    Label(said, systemImage: "info.circle")
                }
            }
            Section {
                HStack(spacing: Space.m) {
                    DeviceBadge(symbol: thisDeviceSymbol, online: true)
                    Text("This is \(device.name ?? "")")
                        .font(.headline)
                }
            } footer: {
                Text("Your other devices see it by this name.")
            }
            #if os(macOS)
            ThisMac(device: device)
            OpenAtLogin()
            #endif
            Section {
                ForEach(peers) { peer in
                    PeerRow(device: device, peer: peer)
                }
                if peers.isEmpty {
                    Text("No other devices yet")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Other devices")
            } footer: {
                if peers.isEmpty {
                    Text("Sign in to xenon on your other devices, and ask xenon from any of them.")
                }
            }
            Pairings(device: device)
            LeaveNetwork(alone: peers.isEmpty, leave: device.leave)
        }
        .formStyle(.grouped)
        .navigationTitle("Devices")
    }
}

// Another device, with what this one can do with it.
private struct PeerRow: View {
    let device: Device
    let peer: Device.Peer

    var body: some View {
        HStack(spacing: Space.m) {
            HStack(spacing: Space.m) {
                DeviceBadge(symbol: peer.symbol, online: peer.online)
                VStack(alignment: .leading, spacing: 2) {
                    Text(peer.shownName)
                    Group {
                        if xenonClosed {
                            Text("Open xenon on it to use it.")
                        } else if peer.online {
                            Text("Online")
                        } else {
                            Text("Offline")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s)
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
                    HStack(spacing: Space.s) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Leaving…")
                    }
                } else {
                    Text("Leave the network")
                }
            }
            .disabled(leaving)
        } footer: {
            Text("This device signs out and keeps none of the chats.")
        }
        .confirmationDialog("Leave the network?", isPresented: $asking, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { go(anyway: alone) }
        } message: {
            if alone {
                Text("This is your only device, so its chats are deleted for good.")
            } else {
                Text("Your other devices keep the chats.")
            }
        }
        .alert("Couldn't leave", isPresented: $refused) {
            Button("Leave Anyway", role: .destructive) { go(anyway: true) }
            Button("Cancel", role: .cancel) {}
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
    let symbol: String
    let online: Bool
    @ScaledMetric private var size: CGFloat = 36

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(online ? .primary : .secondary)
            .frame(width: size, height: size)
            .background(Color.container, in: Circle())
            .overlay {
                Circle().strokeBorder(online ? Color.ok : Color.secondary, lineWidth: 2)
            }
            .accessibilityHidden(true)
    }
}

// By the kind a device told the network, else by its system as Tailscale
// names it.
func deviceSymbol(os: String, kind: String) -> String {
    switch kind {
    case "phone": return os == "iOS" ? "iphone" : "candybarphone"
    case "tablet": return "ipad"
    case "watch": return "applewatch"
    case "tv": return "tv"
    case "laptop": return "laptopcomputer"
    case "desktop": return "desktopcomputer"
    case "server": return "server.rack"
    default: break
    }
    switch os {
    case "macOS": return "laptopcomputer"
    case "iOS": return "iphone"
    case "android": return "candybarphone"
    case "windows", "linux": return "desktopcomputer"
    default: return "network"
    }
}

#if os(macOS)
private let thisDeviceSymbol = "laptopcomputer"

// Pressing on this Mac needs Accessibility, and watching it needs it to share
// its screen.
private struct ThisMac: View {
    let device: Device

    var body: some View {
        Section {
            if !device.state.presses {
                LabeledContent("Let your other devices press on this Mac") {
                    Button("Turn on") {
                        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
                    }
                }
            }
            Toggle("Share this screen", isOn: Binding(get: { device.state.sharing }, set: device.share))
        } footer: {
            Text("Your other devices can control this Mac, and watch its screen while you share it.")
        }
    }
}

// Opening at login keeps this Mac reachable from the other devices.
private struct OpenAtLogin: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        Section {
            Toggle("Open at login", isOn: Binding(get: { status == .enabled }, set: turn))
            if status == .requiresApproval {
                Button("Allow it in Login Items") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
            if let failure {
                Text(failure)
                    .foregroundStyle(Color.fail)
            }
        } footer: {
            Text("So your other devices can reach this Mac.")
        }
    }

    private func turn(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        status = SMAppService.mainApp.status
    }
}
#else
private let thisDeviceSymbol = "iphone"
#endif
