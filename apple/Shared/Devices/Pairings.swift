import SwiftUI

// Who controls this device and what it controls, each through a Bluetooth
// pairing, as sections of the devices page.
struct Pairings: View {
    let device: Device

    var body: some View {
        if let rows = device.control.controlling, !rows.isEmpty {
            Section(controlsThis) {
                ForEach(rows, content: controlling)
            }
        }
        if let rows = device.control.controlled, !rows.isEmpty {
            Section(thisControls) {
                ForEach(rows, content: controlled)
            }
        }
        if !device.control.hint.isEmpty {
            Section {
                Text(device.control.hint)
                    .foregroundStyle(Look.quiet)
            }
        }
    }

    // A device that is this one's keyboard. It forgets this device itself,
    // so it has to be online for Forget. A Linux one needs no name: this
    // device connects to it, so it knows which one it is.
    private func controlling(_ row: Device.Row) -> some View {
        let this = device.name ?? ""
        let linux = device.peers.first { $0.name == row.device }?.state.platform == "linux"
        return Pairing(row: row, canForget: row.online,
                       ask: linux ? nil : Ask(title: thisBluetoothName, field: Words.Pair.nameShort, help: Words.Pair.nameHere),
                       busy: busyThroughThis(row.busy),
                       pair: { device.pair(this, $0, buddy: row.device) },
                       forget: { device.forget(this, buddy: row.device) })
    }

    // A device this one is the keyboard of.
    private func controlled(_ row: Device.Row) -> some View {
        Pairing(row: row, canForget: true,
                ask: Ask(title: Words.Pair.title(row.device), field: Words.Pair.name, help: Words.Pair.nameOn(row.device)),
                busy: Words.Control.busy(row.busy),
                pair: { device.pair(row.device, $0) },
                forget: { device.forget(row.device) })
    }
}

// What Pair asks for: the Bluetooth name of the device pressed on, since
// neither an iPhone nor a Mac can tell its own.
private struct Ask {
    let title: String
    let field: String
    let help: String
}

// One pairing, with Pair or Forget; Pair asks for a name unless ask is nil.
private struct Pairing: View {
    let row: Device.Row
    let canForget: Bool
    let ask: Ask?
    let busy: String
    let pair: (String) -> Void
    let forget: () -> Void
    @State private var asking = false
    @State private var bluetooth = ""

    var body: some View {
        HStack {
            Text(row.device).foregroundStyle(row.online ? Look.ink : Look.quiet)
            Spacer(minLength: Look.Space.s)
            if row.paired {
                Text(Words.Control.paired).foregroundStyle(Look.quiet)
                if canForget {
                    Button(Words.Control.forget, action: forget)
                }
            } else if row.online, let ask {
                Button(Words.Control.pair) {
                    bluetooth = ""
                    asking = true
                }
                .alert(ask.title, isPresented: $asking) {
                    TextField(ask.field, text: $bluetooth)
                    Button(Words.Control.pair) { pair(bluetooth) }
                    Button(Words.Common.cancel, role: .cancel) {}
                } message: {
                    Text(ask.help)
                }
            } else if row.online {
                Button(Words.Control.pair) { pair("") }
            }
        }
        if !row.busy.isEmpty {
            Text(busy)
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
        }
    }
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
