import Foundation

// The ways this device can answer, as Go lists them, and switching between
// them or letting one go.
extension Device {
    @MainActor
    func loadSources() async {
        if let xenon, let read: [Source] = try? await xenon.callInBackground("sources", [:]) {
            sources = read
        }
    }

    // What this device answers with, e.g. "OpenAI · GPT-5.5", or nil when
    // nothing does.
    var answersHere: String? {
        guard let source = sources.first(where: { $0.inUse && $0.state == "ready" }) else { return nil }
        return source.kind == "cloud" && !source.model.isEmpty ? Words.Model.saved(source.name, modelName(source.model)) : source.name
    }

    // A local model by its name; an account or a provider with the model it
    // answered with here last, else its first.
    @MainActor
    func use(_ source: Source) async throws {
        var chosen = source.model
        if chosen.isEmpty, provider == source.provider, let model {
            chosen = model
        }
        if chosen.isEmpty, let first = await models().first(where: { $0.id == source.provider })?.models.first {
            chosen = first.id
        }
        try await use(provider: source.provider, model: chosen, key: "")
    }

    // Copies the GGUF model file picked, and its mmproj file if picked too,
    // into this device's models, then answers with it.
    @MainActor
    func addFile(_ picked: [URL]) async throws {
        adding = 0
        let reading = picked.filter { $0.startAccessingSecurityScopedResource() } // an iPhone's files
        defer { reading.forEach { $0.stopAccessingSecurityScopedResource() } }
        guard let xenon else { return }
        let files = picked.map { ["name": $0.lastPathComponent, "path": $0.path] }
        let added: [String: String] = try await xenon.callInBackground("source.addFile", json: ["files": files])
        try await use(provider: "local", model: added["model"] ?? "", key: "")
    }

    // Deletes a downloaded model, signs out of an account, or forgets a
    // provider's key; Go refuses the one in use.
    @MainActor
    func remove(_ source: Source) async throws {
        try await xenon?.runInBackground("source.remove", ["id": source.id])
    }
}
