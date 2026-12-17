import SwiftUI

// First run: joining the network, then who answers on the Model page, then
// the permissions; it never shows again once done.
struct Onboarding: View {
    let device: Device
    @State private var step = Step.join

    private enum Step {
        case join, whoAnswers, permissions
    }

    var body: some View {
        switch step {
        case .join:
            JoinScreen(device: device)
                .onChange(of: device.name, initial: true) {
                    if device.name != nil {
                        step = .whoAnswers
                    }
                }
        case .whoAnswers:
            NavigationStack {
                ModelPage(device: device)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(Words.Start.later) { step = .permissions }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button(Words.Common.continue) { step = .permissions }
                                .disabled(!device.answers)
                        }
                    }
            }
        case .permissions:
            NavigationStack {
                PermissionsPage(device: device)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(Words.Common.continue, action: finish)  // never waits for a permission
                        }
                    }
            }
        }
    }
}

extension Onboarding {
    // The panel opens once with how to call it from any app.
    private func finish() {
        device.welcome()
        #if os(macOS)
            AskPanel.show(hint: Words.Start.shortcutHint(GlobalShortcut.shown))
        #endif
    }
}
