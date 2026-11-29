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
    // so it has to be online for Forget.
    private func controlling(_ row: Device.Row) -> some View {
        let this = device.name ?? ""
        return Pairing(row: row, name: device.shownName(of: row.device), canForget: row.online,
                       ask: Ask(title: thisBluetoothName, field: Words.Pair.nameShort, help: Words.Pair.nameHere),
                       busy: busyThroughThis(device.shownName(of: row.busy)),
                       pair: { device.pair(this, $0, buddy: row.device) },
                       forget: { device.forget(this, buddy: row.device) })
    }

    // A device this one is the keyboard of.
    private func controlled(_ row: Device.Row) -> some View {
        Pairing(row: row, name: device.shownName(of: row.device), canForget: true,
                ask: Ask(title: Words.Pair.title(device.shownName(of: row.device)), field: Words.Pair.name, help: Words.Pair.nameOn(device.shownName(of: row.device))),
                busy: Words.Control.busy(device.shownName(of: row.busy)),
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

// One pairing, with Pair or Forget.
private struct Pairing: View {
    let row: Device.Row
    let name: String // the device's, as people call it
    let canForget: Bool
    let ask: Ask
    let busy: String
    let pair: (String) -> Void
    let forget: () -> Void
    @State private var asking = false
    @State private var bluetooth = ""

    var body: some View {
        HStack {
            Text(name).foregroundStyle(row.online ? Look.ink : Look.quiet)
            Spacer(minLength: Look.Space.s)
            if row.paired {
                Text(Words.Control.paired).foregroundStyle(Look.quiet)
                if canForget {
                    Button(Words.Control.forget, action: forget)
                }
            } else if row.online {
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
