import SwiftUI

// While another device types and taps on this iPhone as its Bluetooth
// keyboard, says which one, with Stop, so the person always sees it.
struct ControlledBanner: View {
    let device: Device

    var body: some View {
        if let keyboard = (device.control.controlling ?? []).first(where: { !$0.busy.isEmpty }) {
            HStack(spacing: Look.Space.m) {
                Image("control")
                    .accessibilityHidden(true)
                Text(Words.Control.controllingThisIphone(device.shownName(of: keyboard.device)))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(Words.Common.stop) { device.stopControl() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(Look.Space.m)
            .background(Look.container)
        }
    }
}
