import SwiftUI

// While another device types and taps on this iPhone as its Bluetooth
// keyboard, says which one, with Stop, so the person always sees it; after
// Stop, says it stays stopped, with Allow.
struct ControlledBanner: View {
    let device: Device

    var body: some View {
        let rows = device.control.controlling ?? []
        if let keyboard = rows.first(where: { !$0.busy.isEmpty }) {
            banner(Words.Control.controllingThisIphone(device.shownName(of: keyboard.device))) {
                Button(Words.Common.stop) { device.stopControl() }
                    .buttonStyle(.borderedProminent)
            }
        } else if let keyboard = rows.first(where: \.stopped) {
            banner(Words.Control.stoppedThisIphone(device.shownName(of: keyboard.device))) {
                Button(Words.Common.allow) { device.allowControl(keyboard.device) }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func banner<Action: View>(_ text: String, @ViewBuilder button: () -> Action) -> some View {
        HStack(spacing: Look.Space.m) {
            Image("control")
                .accessibilityHidden(true)
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
            button()
        }
        .padding(Look.Space.m)
        .background(Look.container)
    }
}
