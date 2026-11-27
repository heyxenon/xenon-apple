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
                Picker("Provider", selection: $provider) {
                    Text("Choose…").tag(String?.none)
                    ForEach(providers) { Text($0.name).tag(Optional($0.id)) }
                }
                .onChange(of: provider) { model = nil }
                if let models = providers.first(where: { $0.id == provider })?.models {
                    Picker("Model", selection: $model) {
                        Text("Choose…").tag(String?.none)
                        ForEach(models) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
            } footer: {
                Text("A cloud service gets what you ask, and what xenon reads to answer.")
            }
            Section {
                SecureField("API key", text: $key)
            } footer: {
                if provider != nil && provider == savedProvider {
                    Text("Leave it empty to keep the saved key.")
                } else {
                    Text("xenon keeps it in this device's keychain.")
                }
            }
            if let failure {
                Section {
                    Label {
                        Text("Couldn't save the API key: \(failure)")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.fail)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Model")
        .task { providers = await models() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(model == nil || (key.isEmpty && provider != savedProvider))
            }
        }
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
