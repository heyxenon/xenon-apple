import SwiftUI

// The devices that control this one as its Bluetooth keyboard, as a section
// of the devices page; on an iPhone, also how to pair one, which only its
// Bluetooth settings can.
struct ControlsThis: View {
    let device: Device

    var body: some View {
        let rows = device.control.controlling ?? []
        if !rows.isEmpty || showsHelp {
            Section {
                ForEach(rows) { row in
                    KeyboardRow(row: row, name: device.shownName(of: row.device), busy: busyThroughThis(device.shownName(of: row.busy))) {
                        device.allowControl(row.device)
                    }
                }
                if showsHelp {
                    Text(pairHelp)
                        .foregroundStyle(Look.quiet)
                }
            } header: {
                Text(controlsThis)
            }
        }
    }
}

// One device that controls this one, and who controls this one through it
// now, or Allow once the person stopped it here.
private struct KeyboardRow: View {
    let row: Device.Row
    let name: String  // the device's, as people call it
    let busy: String
    let allow: () -> Void

    var body: some View {
        LabeledContent {
            if row.stopped {
                Button(Words.Common.allow, action: allow)
            }
        } label: {
            Text(name).foregroundStyle(row.online ? Look.ink : Look.quiet)
        }
        if !row.busy.isEmpty {
            Text(busy)
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
        }
    }
}

// Words that name this device, which differ between a Mac and an iPhone, and
// whether to say how to pair, which only an iPhone needs.
#if os(macOS)
    private let showsHelp = false
    private let pairHelp = ""
    private let controlsThis = Words.Control.controlsThisMac
    private func busyThroughThis(_ device: String) -> String { Words.Control.busyThroughMac(device) }
#else
    private let showsHelp = true
    #if STORE
        private let pairHelp = Words.Control.pairKeyboardHelp
    #else
        private let pairHelp = Words.Control.pairHelp
    #endif
    private let controlsThis = Words.Control.controlsThisIphone
    private func busyThroughThis(_ device: String) -> String { Words.Control.busyThroughIphone(device) }
#endif
