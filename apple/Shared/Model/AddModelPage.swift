import SwiftUI

// First run's other ways to answer, the same as the Model page's.
struct AddModelPage: View {
    let device: Device
    let picked: () -> Void // first run moves on once one is in use

    var body: some View {
        Form {
            AddSections(device: device, picked: picked)
        }
        .formStyle(.grouped)
        .navigationTitle(Words.Model.add)
        .task { _ = await device.models() } // for the models' names
    }
}

// The ways to add a model, each its own section: a ChatGPT plan until it's
// signed in, or a cloud service's API key, or a model downloaded to this Mac.
struct AddSections: View {
    let device: Device
    var cancel: (() -> Void)? // closes them, when there's a model already
    let picked: () -> Void

    var body: some View {
        if let chatGPT {
            Section {
                AccountButton(device: device, account: chatGPT, picked: picked)
            } header: {
                top
            } footer: {
                Or()
            }
        }
        Section {
            KeyForm(device: device, picked: picked)
        } header: {
            Text(Words.Model.key)
        } footer: {
            #if os(macOS)
            Or()
            #endif
        }
        #if os(macOS)
        Section(Words.Model.download) {
            LocalForm(device: device, picked: picked)
        }
        #endif
    }

    private var chatGPT: Device.Account? {
        device.account("chatgpt").flatMap { $0.email == nil ? $0 : nil }
    }

    // Add a model, with Cancel, when they close.
    @ViewBuilder private var top: some View {
        if let cancel {
            HStack {
                Text(Words.Model.addModel)
                Spacer()
                Button(Words.Common.cancel, action: cancel)
                    .buttonStyle(.borderless)
            }
        }
    }
}

// A line with "or" in its middle, between two ways.
private struct Or: View {
    var body: some View {
        HStack(spacing: Look.Space.s) {
            line
            Text(Words.Common.or)
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
            line
        }
        .padding(.vertical, Look.Space.s)
    }

    private var line: some View {
        Rectangle()
            .fill(Look.outline)
            .frame(height: 1)
    }
}

// Continue with ChatGPT: signs in with its plan, which needs no key, then
// answers with its first model.
private struct AccountButton: View {
    let device: Device
    let account: Device.Account
    let picked: () -> Void
    @State private var signingIn = false
    @State private var cancelled = false
    @State private var problem: String?

    var body: some View {
        if signingIn {
            HStack(spacing: Look.Space.s) {
                ProgressView()
                    .controlSize(.small)
                Text(Words.Account.waitingFor(account.name))
                    .foregroundStyle(Look.quiet)
                Spacer()
                Button(Words.Common.cancel) {
                    cancelled = true
                    Task { await device.cancelSignIn() }
                }
            }
        } else {
            Button(action: signIn) {
                Text(Words.Account.continueWith(account.name))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
        }
        if let problem {
            Label(problem, image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    private func signIn() {
        problem = nil
        cancelled = false
        signingIn = true
        Task {
            do {
                try await device.useAccount(account.provider)
                picked()
            } catch {
                if !cancelled {
                    problem = error.said
                }
            }
            signingIn = false
        }
    }
}

// A cloud service's model and its API key, which Go keeps.
private struct KeyForm: View {
    let device: Device
    let picked: () -> Void
    @State private var providers: [Provider] = []
    @State private var provider: String?
    @State private var model: String?
    @State private var key = ""
    @State private var failure: String?

    var body: some View {
        Picker(Words.Model.provider, selection: $provider) {
            Text(Words.Common.choose).tag(String?.none)
            ForEach(providers) { Text($0.name).tag(Optional($0.id)) }
        }
        .onChange(of: provider) { model = chosen?.models.first?.id }
        .task { providers = await device.models().filter(\.needsKey) } // accounts have their own row
        if let models = chosen?.models {
            Picker(Words.Model.label, selection: $model) {
                ForEach(models) { Text($0.name).tag(Optional($0.id)) }
            }
            SecureField(Words.Model.key, text: $key, prompt: Text(keySaved ? Words.Model.keyEmptyKeeps : Words.Model.keyPaste))
            HStack {
                Spacer()
                Button(Words.Common.save) { Task { await save() } }
                    .buttonStyle(.primary)
                    .disabled(model == nil || (key.isEmpty && !keySaved))
            }
        }
        if let failure {
            Label(failure, image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    private var chosen: Provider? {
        providers.first { $0.id == provider }
    }

    // Go keeps a key for each provider listed as a cloud source, so an empty
    // field keeps it.
    private var keySaved: Bool {
        device.sources.contains { $0.kind == "cloud" && $0.provider == provider }
    }

    private func save() async {
        guard let provider, let model else { return }
        do {
            try await device.use(provider: provider, model: model, key: key)
            failure = nil
            key = ""
            picked()
        } catch {
            failure = error.said // Go's reason, such as a key that doesn't work
        }
    }
}
