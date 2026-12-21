import Foundation

// The ways this device can answer, as Go lists them, and switching between
// them or letting one go.
extension Device {
    @MainActor
    func loadSources() async {
        if let xenon, let read: [Source] = try? await xenon.callInBackground("sources") {
            sources = read
        }
    }

    // What this device answers with, e.g. "OpenAI · GPT-5.5", or nil when
    // nothing does.
    var answersHere: String? {
        guard let source = sources.first(where: { $0.inUse && $0.state == "ready" }) else { return nil }
        return source.kind == "cloud" && !source.model.isEmpty ? Words.Model.saved(source.name, modelName(source.model)) : source.name
    }

    // The model on this device in use, while there is one.
    var local: Source? {
        sources.first { $0.inUse && $0.kind == "local" }
    }

    // This device's own model, offered while the borrowed one in use can't
    // answer: its device is offline, stopped it, or stopped lending it.
    var fallbackHere: Source? {
        let away = ["offline", "stopped", "notlent"]
        guard sources.contains(where: { $0.inUse && $0.kind == "device" && away.contains($0.state) }) else { return nil }
        return sources.first { $0.kind == "local" && $0.notDownloaded != true }
    }

    // The models xenon offers to run on this device, once models() read them.
    var offeredHere: [Provider.Model] {
        knownModels.first { $0.id == "local" }?.models ?? []
    }

    // Follows text with the size of the model offered here, if it has one.
    func withSize(_ model: String, _ text: String) -> String {
        guard let size = offeredHere.first(where: { $0.id == model })?.size, size > 0 else { return text }
        // A no-break space keeps "6.2 GB" on one line.
        let shown = ByteCountFormatter.string(fromByteCount: size, countStyle: .file).replacingOccurrences(of: " ", with: "\u{00A0}")
        return Words.Model.withSize(text, shown)
    }

    // Starts or stops the model on this device.
    @MainActor
    func runModel(start: Bool) async throws {
        try await xenon?.runInBackground(start ? "start_model" : "stop_model")
    }

    // Something answers this device's chats: one of its models, or another
    // device it thinks on.
    var answers: Bool {
        answersHere != nil || thinkOn != nil
    }

    // An account or a provider with the model Go says it used last, else the
    // first its provider lists; with no model listed yet, nothing changes.
    @MainActor
    func use(_ source: Source) async throws {
        var chosen = source.model
        if chosen.isEmpty, let first = await models().first(where: { $0.id == source.provider })?.models.first {
            chosen = first.id
        }
        guard !chosen.isEmpty else { return }
        try await use(provider: source.provider, model: chosen, key: "")
    }

    // Signs out of an account, forgets a provider's key, or deletes a model
    // downloaded here; Go refuses the one in use.
    @MainActor
    func remove(_ source: Source) async throws {
        try await xenon?.runInBackground("source.remove", ["id": source.id])
    }
}
