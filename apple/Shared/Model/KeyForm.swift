import SwiftUI

// A cloud service's model and its API key, which Go keeps.
struct KeyForm: View {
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
        .task { providers = await device.models().filter(\.needsKey) }  // accounts have their own row
        if let models = chosen?.models {
            Picker(Words.Model.label, selection: $model) {
                ForEach(models) { Text($0.name).tag(Optional($0.id)) }
            }
            KeyEntry(key: $key, keySaved: keySaved, canSave: model != nil && (!key.isEmpty || keySaved)) { Task { await save() } }
        }
        FailureLabel(failure: failure)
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
            failure = error.said  // Go's reason, such as a key that doesn't work
        }
    }
}

// The field for an API key, which an empty field keeps while Go has one
// saved, and Save.
struct KeyEntry: View {
    @Binding var key: String
    let keySaved: Bool
    let canSave: Bool
    var paste = Words.Model.keyPaste
    let save: () -> Void

    var body: some View {
        SecureField(Words.Model.key, text: $key, prompt: Text(keySaved ? Words.Model.keyEmptyKeeps : paste))
        HStack {
            Spacer()
            Button(Words.Common.save, action: save)
                .buttonStyle(.primary)
                .disabled(!canSave)
        }
    }
}

// Why a form failed, in Go's words, when it did.
struct FailureLabel: View {
    let failure: String?

    var body: some View {
        if let failure {
            Label(failure, image: "warning")
                .foregroundStyle(Look.fail)
        }
    }
}
