import SwiftUI

// First run: joining the network, then who answers, then the permissions;
// it never shows again once done.
struct Onboarding: View {
    let device: Device
    @State private var step = Step.join

    private enum Step {
        case join, whoAnswers, otherWays, anotherDevice, permissions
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
            WhoAnswers(device: device, otherWays: { step = .otherWays }, anotherDevice: { step = .anotherDevice }, answered: { step = .permissions })
        case .otherWays:
            NavigationStack {
                AddModelPage(device: device) { step = .permissions }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(Words.Common.back) { step = .whoAnswers }
                    }
                }
            }
        case .anotherDevice:
            NavigationStack {
                Form {
                    Section {
                        AnotherDevice(device: device) { step = .permissions }
                    }
                }
                .formStyle(.grouped)
                .navigationTitle(Words.Model.whoAnswers)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(Words.Common.back) { step = .whoAnswers }
                    }
                }
            }
        case .permissions:
            NavigationStack {
                PermissionsPage(onboarding: finish)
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

// Who answers: ChatGPT first, a cloud service, another device, or Later with
// nothing yet.
private struct WhoAnswers: View {
    let device: Device
    let otherWays: () -> Void
    let anotherDevice: () -> Void
    let answered: () -> Void
    @State private var signingIn = false
    @State private var cancelled = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Look.Space.l) {
                Mark(size: 72, draws: true)
                    .padding(.bottom, Look.Space.s)
                Text(Words.Model.whoAnswers)
                    .font(.look(.title2))
                if let account = device.account("chatgpt") {
                    accountSignIn(account)
                }
                Button(Words.Start.otherWays, action: otherWays)
                    .buttonStyle(.bordered)
                Button(Words.Start.joinOther, action: anotherDevice)
                    .buttonStyle(.bordered)
                Button(Words.Start.later, action: answered)
                    .buttonStyle(.borderless)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            .padding(Look.Space.xl)
            .frame(maxWidth: .infinity)
        }
        .background(Look.canvas)
        .task { await device.loadAccounts() }
    }

    // A plan such as ChatGPT's comes first, since it needs no key.
    @ViewBuilder private func accountSignIn(_ account: Device.Account) -> some View {
        if signingIn {
            HStack(spacing: Look.Space.s) {
                ProgressView()
                    .controlSize(.small)
                Text(Words.Account.waitingFor(account.name))
            }
            .foregroundStyle(Look.quiet)
            Button(Words.Common.cancel, action: cancel)
        } else {
            Button(Words.Account.continueWith(account.name)) { signIn(account.provider) }
                .buttonStyle(.primary)
        }
        if let problem {
            VStack(spacing: Look.Space.xs) {
                Text(Words.Account.signInFailed(account.name))
                    .foregroundStyle(Look.fail)
                Text(problem)
                    .font(.look(.caption))
                    .foregroundStyle(Look.quiet)
            }
        }
    }

    private func signIn(_ provider: String) {
        problem = nil
        cancelled = false
        signingIn = true
        Task {
            do {
                try await device.useAccount(provider)
                answered()
            } catch {
                // Cancel goes back to the choices with no error.
                if !cancelled {
                    problem = error.said
                }
            }
            signingIn = false
        }
    }

    private func cancel() {
        cancelled = true
        Task { await device.cancelSignIn() }
    }
}
