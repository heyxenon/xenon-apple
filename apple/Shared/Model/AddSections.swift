import SwiftUI

// The ways to add a model, each opening on its own: signing in to ChatGPT
// until it's signed in, a cloud service's API key, the person's own server, or a model to download
// and run on this device.
struct AddSections: View {
    let device: Device
    @Binding var adding: AddSheet.Way?  // the way shown on its own, over the page

    var body: some View {
        Section(Words.Model.addModel) {
            if let chatGPT {
                SignInRow(device: device, account: chatGPT)
            }
            ChoiceRow(icon: "key", title: Words.Model.useKey, detail: nil, mark: .none) {
                adding = .key
            } trailing: {
                RowChevron()
            }
            ChoiceRow(icon: "key", title: Words.Model.useServer, detail: nil, mark: .none) {
                adding = .server
            } trailing: {
                RowChevron()
            }
            ChoiceRow(icon: "download", title: Words.Model.download, detail: nil, mark: .none) {
                adding = .download
            } trailing: {
                RowChevron()
            }
        }
    }

    private var chatGPT: Device.Account? {
        device.account("chatgpt").flatMap { $0.email == nil ? $0 : nil }
    }
}

// AddSheet is a way to add a model on its own, over the page; a sheet
// attached inside the page's Form doesn't show, so the page holds it.
struct AddSheet: View {
    enum Way: String, Identifiable {
        case key, server, download
        var id: String { rawValue }
    }

    let device: Device
    let way: Way
    let close: () -> Void

    private var title: String {
        switch way {
        case .key: Words.Model.useKey
        case .server: Words.Model.useServer
        case .download: Words.Model.download
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch way {
                case .key:
                    Section {
                        KeyForm(device: device, picked: close)
                    }
                case .server:
                    Section {
                        EndpointFormView(device: device, picked: close)
                    }
                case .download:
                    DownloadList(device: device)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Words.Common.done, action: close)
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 460, minHeight: 420)
        #endif
    }
}

// Signs in to ChatGPT with its plan in the browser, which needs no key, then
// answers with its first model.
private struct SignInRow: View {
    let device: Device
    let account: Device.Account
    @State private var signingIn = false
    @State private var cancelled = false
    @State private var problem: String?

    var body: some View {
        ChoiceRow(
            icon: "person", title: Words.Account.signInWith(account.name),
            detail: signingIn ? Words.Account.waitingFor(account.name) : problem,
            failed: !signingIn && problem != nil, mark: .none, action: signIn
        ) {
            if signingIn {
                ProgressView()
                    .controlSize(.small)
                Button(Words.Common.cancel) {
                    cancelled = true
                    Task { await device.cancelSignIn() }
                }
                .buttonStyle(.bordered)
            } else {
                RowChevron()
            }
        }
    }

    private func signIn() {
        guard !signingIn else { return }
        problem = nil
        cancelled = false
        signingIn = true
        Task {
            do {
                try await device.useAccount(account.provider)
            } catch {
                if !cancelled {
                    problem = error.said
                }
            }
            signingIn = false
        }
    }
}
