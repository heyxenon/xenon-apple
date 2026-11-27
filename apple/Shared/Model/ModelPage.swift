import SwiftUI
import Valet

// An entry of the "models" call.
struct Provider: Decodable, Identifiable {
    struct Model: Decodable, Identifiable {
        let id: String
        let name: String
    }

    let id: String
    let name: String
    let models: [Model]
    let apiKey: String? // the key's environment name; an account's provider has none

    var needsKey: Bool { !(apiKey ?? "").isEmpty }

    enum CodingKeys: String, CodingKey {
        case id, name, models
        case apiKey = "api_key"
    }
}

// Who answers now, and the ways to choose: a ChatGPT plan, another device
// that answers, a model on this Mac, or a cloud service with an API key.
struct ModelPage: View {
    let device: Device
    var picked: (() -> Void)? // first run moves on once a model is saved

    var body: some View {
        Form {
            Section(Words.Model.whoAnswers) {
                if let who = device.whoAnswers {
                    Text(who)
                } else {
                    Text(Words.Model.nothingAnswers)
                        .foregroundStyle(Look.quiet)
                }
            }
            if let chatGPT = device.account("chatgpt") {
                AccountSection(device: device, account: chatGPT, picked: picked)
            }
            Section {
                AnotherDevice(device: device) { picked?() }
            }
            #if os(macOS)
            LocalSection(device: device, picked: picked)
            #endif
            CloudSection(device: device, picked: picked)
        }
        .formStyle(.grouped)
        .navigationTitle(Words.Model.label)
        .task { _ = await device.models() } // for the models' names
    }
}

// Signing in with a subscription plan such as ChatGPT's, which needs no key.
private struct AccountSection: View {
    let device: Device
    let account: Device.Account
    let picked: (() -> Void)?
    @State private var signingIn = false
    @State private var cancelled = false
    @State private var problem: String?

    var body: some View {
        Section(account.name) {
            if let email = account.email {
                Text(Words.Account.signedIn(account.name, email))
                if device.provider != account.provider || device.thinkOn != nil {
                    Button(Words.Account.use(account.name), action: signIn)
                }
                Button(Words.Account.signOut(account.name), role: .destructive) {
                    Task { await device.signOut(of: account.provider) }
                }
            } else if signingIn {
                HStack(spacing: Look.Space.s) {
                    ProgressView()
                        .controlSize(.small)
                    Text(Words.Account.waitingFor(account.name))
                }
                Button(Words.Common.cancel) {
                    cancelled = true
                    Task { await device.cancelSignIn() }
                }
            } else {
                Text(Words.Account.usePlan(account.name))
                    .foregroundStyle(Look.quiet)
                Button(Words.Account.continueWith(account.name), action: signIn)
                    .buttonStyle(.primary)
            }
            if let problem {
                VStack(alignment: .leading, spacing: Look.Space.xs) {
                    Text(Words.Account.signInFailed(account.name))
                        .foregroundStyle(Look.fail)
                    Text(problem)
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                }
            }
        }
    }

    // Signing in again while signed in just picks its model, as Go keeps the sign-in.
    private func signIn() {
        problem = nil
        cancelled = false
        signingIn = true
        Task {
            do {
                try await device.useAccount(account.provider)
                picked?()
            } catch {
                if !cancelled {
                    problem = error.said
                }
            }
            signingIn = false
        }
    }
}

// A cloud service's model, with its API key kept in the keychain.
private struct CloudSection: View {
    let device: Device
    let picked: (() -> Void)?
    @State private var providers: [Provider] = []
    @State private var provider: String?
    @State private var model: String?
    @State private var key = ""
    @State private var failure: String?

    var body: some View {
        Section {
            Picker(Words.Model.provider, selection: $provider) {
                Text(Words.Common.choose).tag(String?.none)
                ForEach(providers) { Text($0.name).tag(Optional($0.id)) }
            }
            .onChange(of: provider) { before, _ in
                // The saved provider arriving isn't a change of mind.
                if before != nil {
                    model = nil
                }
            }
            if let models = chosen?.models {
                Picker(Words.Model.label, selection: $model) {
                    Text(Words.Common.choose).tag(String?.none)
                    ForEach(models) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            SecureField(Words.Model.key, text: $key, prompt: keySaved ? Text(Words.Model.keyEmptyKeeps) : nil)
            Button(Words.Common.save) { Task { await save() } }
                .buttonStyle(.primary)
                .disabled(model == nil || keyMissing)
            if let failure {
                Label(failure, image: "warning")
                    .foregroundStyle(Look.fail)
            }
        } header: {
            Text(Words.Model.provider)
        }
        .task {
            // Accounts' providers have their own section.
            providers = await device.models().filter(\.needsKey)
            if let saved = device.provider, providers.contains(where: { $0.id == saved }) {
                provider = saved
                model = device.model
            }
        }
    }

    private var chosen: Provider? {
        providers.first { $0.id == provider }
    }

    // The saved provider's key is in the keychain, so an empty field keeps it.
    private var keySaved: Bool {
        provider != nil && provider == device.provider && !device.needsModel
    }

    private var keyMissing: Bool {
        key.isEmpty && !keySaved
    }

    private func save() async {
        guard let provider, let model else { return }
        do {
            try await device.use(provider: provider, model: model, key: key)
            failure = nil
            picked?()
        } catch let error as KeychainError {
            failure = Words.Model.keySaveFailed(error.localizedDescription)
        } catch {
            failure = error.said // Go's reason the model can't be used
        }
    }
}
