import SwiftUI

// A server of the person's own: a preset to fill it in, its URL, protocol,
// model and key. Go checks the server and keeps the key. The model is
// chosen from the ones the server lists, else typed.
struct EndpointFormView: View {
    let device: Device
    let picked: () -> Void
    @State private var presets: [EndpointPreset] = []
    @State private var preset: EndpointPreset?
    @State private var form = EndpointFields()
    @State private var listed: [String] = []
    @State private var failure: String?

    var body: some View {
        Picker(Words.Model.endpointPreset, selection: $preset) {
            Text(Words.Model.endpointCustom).tag(EndpointPreset?.none)
            ForEach(presets) { Text($0.name).tag(Optional($0)) }
        }
        .onChange(of: preset) {
            form.name = preset?.name ?? ""
            form.url = preset?.url ?? ""
            form.protocolName = preset?.protocolName ?? form.protocolName
            listed = []
        }
        .task { presets = await device.endpointPresets() }
        TextField(Words.Model.endpointName, text: $form.name)
        TextField(Words.Model.endpointUrlLabel, text: $form.url)
            .autocorrectionDisabled()
            #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
            #endif
            .onChange(of: form.url) { listed = [] }
        Picker(Words.Model.endpointProtocolLabel, selection: $form.protocolName) {
            Text("OpenAI").tag("openai")
            Text("Anthropic").tag("anthropic")
        }
        .onChange(of: form.protocolName) { listed = [] }
        if listed.isEmpty {
            TextField(Words.Model.endpointModel, text: $form.model)
                .autocorrectionDisabled()
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                #endif
        } else {
            Picker(Words.Model.endpointModel, selection: $form.model) {
                ForEach(listed, id: \.self) { Text($0) }
            }
        }
        Button(Words.Model.endpointFind) { Task { await find() } }
            .disabled(form.url.isEmpty)
        KeyEntry(key: $form.key, keySaved: keySaved, canSave: !form.url.isEmpty, paste: Words.Model.endpointKeyOptional) {
            Task { await save() }
        }
        FailureLabel(failure: failure)
    }

    // Go keeps the key of each server listed, so an empty field keeps it.
    private var keySaved: Bool {
        !form.name.isEmpty && device.sources.contains { $0.kind == "endpoint" && $0.name == form.name }
    }

    private func find() async {
        do {
            listed = try await device.endpointModels(form)
            if !listed.contains(form.model) {
                form.model = listed.first ?? form.model
            }
            failure = listed.isEmpty ? Words.Model.endpointNoList : nil
        } catch {
            failure = error.said
        }
    }

    private func save() async {
        do {
            try await device.addEndpoint(form)
            failure = nil
            form.key = ""
            picked()
        } catch {
            failure = error.said
        }
    }
}
