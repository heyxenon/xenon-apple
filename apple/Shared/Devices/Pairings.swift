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
        return Pairing(row: row, canForget: row.online,
                       busy: busyThroughThis(row.busy),
                       pair: { device.pair(this, buddy: row.device) },
                       forget: { device.forget(this, buddy: row.device) })
    }

    // A device this one is the keyboard of.
    private func controlled(_ row: Device.Row) -> some View {
        Pairing(row: row, canForget: true,
                busy: Words.Control.busy(row.busy),
                pair: { device.pair(row.device) },
                forget: { device.forget(row.device) })
    }
}

// One pairing, with Pair or Forget.
private struct Pairing: View {
    let row: Device.Row
    let canForget: Bool
    let busy: String
    let pair: () -> Void
    let forget: () -> Void

    var body: some View {
        HStack {
            Text(row.device).foregroundStyle(row.online ? Look.ink : Look.quiet)
            Spacer(minLength: Look.Space.s)
            if row.paired {
                Text(Words.Control.paired).foregroundStyle(Look.quiet)
                if canForget {
                    Button(Words.Control.forget, action: forget)
                }
            } else if row.online {
                Button(Words.Control.pair, action: pair)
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
private func busyThroughThis(_ device: String) -> String { Words.Control.busyThroughMac(device) }
#else
private let controlsThis = Words.Control.controlsThisIphone
private let thisControls = Words.Control.thisIphoneControls
private func busyThroughThis(_ device: String) -> String { Words.Control.busyThroughIphone(device) }
#endif
