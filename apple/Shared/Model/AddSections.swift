import SwiftUI

// The ways to add a model, each its own section: a ChatGPT plan until it's
// signed in, a model to run on this device, or a cloud service's API key.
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
        OnThisDevice(device: device, picked: picked)
        Section {
            KeyForm(device: device, picked: picked)
        } header: {
            VStack(alignment: .leading, spacing: Look.Space.s) {
                if chatGPT == nil {
                    top
                }
                Text(Words.Model.key)
            }
        }
    }

    private var chatGPT: Device.Account? {
        device.account("chatgpt").flatMap { $0.email == nil ? $0 : nil }
    }

    // Add a model, with Cancel, above the first section when they close.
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

// The models xenon offers to run on this device that aren't here yet: one tap
// answers with it, which downloads and starts it, and its row in the list
// above shows how far along it is.
private struct OnThisDevice: View {
    let device: Device
    let picked: () -> Void
    @State private var failure: String?

    var body: some View {
        // The page and the key form read the models.
        let offered = device.knownModels.first { $0.id == "local" }?.models ?? []
        let toDownload = offered.filter { model in !device.sources.contains { $0.kind == "local" && $0.model == model.id } }
        if !toDownload.isEmpty {
            Section {
                ForEach(toDownload) { model in
                    ChoiceRow(title: model.name, detail: nil, mark: .none) { Task { await use(model) } }
                }
                if let failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
                }
            } header: {
                Text(Words.Model.download)
            } footer: {
                Text(Words.Model.localAbout)
            }
        }
    }

    private func use(_ model: Provider.Model) async {
        do {
            try await device.use(provider: "local", model: model.id, key: "")
            failure = nil
            picked()
        } catch {
            failure = error.said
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
