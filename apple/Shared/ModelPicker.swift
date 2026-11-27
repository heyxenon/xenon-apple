import SwiftUI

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

// Picks the cloud model xenon thinks with, and takes its provider's API key.
struct ModelPicker: View {
    let models: () async -> [Provider]
    let onPicked: (_ provider: String, _ model: String, _ key: String) throws -> Void
    private let savedProvider: String? // the provider whose key is saved
    @State private var providers: [Provider] = []
    @State private var provider: String?
    @State private var model: String?
    @State private var key = ""
    @State private var failure: String?

    // keySaved says the given provider's key is in the keychain, so Save can
    // keep it.
    init(models: @escaping () async -> [Provider], provider: String?, model: String?, keySaved: Bool, onPicked: @escaping (String, String, String) throws -> Void) {
        self.models = models
        self.onPicked = onPicked
        savedProvider = keySaved ? provider : nil
        _provider = State(initialValue: provider)
        _model = State(initialValue: model)
    }

    var body: some View {
        Form {
            Section {
                Picker(Words.Model.provider, selection: $provider) {
                    Text(Words.Common.choose).tag(String?.none)
                    ForEach(providers) { Text($0.name).tag(Optional($0.id)) }
                }
                .onChange(of: provider) { model = nil }
                if let models = providers.first(where: { $0.id == provider })?.models {
                    Picker(Words.Model.label, selection: $model) {
                        Text(Words.Common.choose).tag(String?.none)
                        ForEach(models) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
            } footer: {
                Text(Words.Model.cloudNote)
            }
            if picked?.needsKey == true {
                Section {
                    SecureField(Words.Model.key, text: $key)
                } footer: {
                    if provider == savedProvider {
                        Text(Words.Model.keyEmptyKeeps)
                    } else {
                        Text(Words.Model.keyKeptKeychain)
                    }
                }
            }
            if let failure {
                Section {
                    Label {
                        Text(Words.Model.keySaveFailed(failure))
                    } icon: {
                        Image("warning")
                            .foregroundStyle(Look.fail)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Words.Model.label)
        .task { providers = await models() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(Words.Common.save, action: save)
                    .disabled(model == nil || keyMissing)
            }
        }
    }

    private var picked: Provider? {
        providers.first { $0.id == provider }
    }

    private var keyMissing: Bool {
        picked?.needsKey == true && key.isEmpty && provider != savedProvider
    }

    private func save() {
        guard let provider, let model else { return }
        do {
            try onPicked(provider, model, key)
        } catch {
            failure = error.localizedDescription
        }
    }
}
