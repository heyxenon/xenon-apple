import SwiftUI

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
private struct Pairing: View {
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
