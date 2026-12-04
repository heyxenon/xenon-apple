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
