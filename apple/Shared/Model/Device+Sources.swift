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

    // Something answers this device's chats: one of its models, or another
    // device it thinks on.
    var answers: Bool {
        answersHere != nil || thinkOn != nil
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

    // Deletes a downloaded model, signs out of an account, or forgets a
    // provider's key; Go refuses the one in use.
    @MainActor
    func remove(_ source: Source) async throws {
        try await xenon?.runInBackground("source.remove", ["id": source.id])
    }
}
