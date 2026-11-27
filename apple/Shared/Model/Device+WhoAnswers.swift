import Foundation

// Who answers this device's chats: a model of its own, from a provider or
// on this device, or another device it thinks on.
extension Device {
    // The network's devices that answer, which this one can think on.
    var answerers: [Peer] {
        peers.filter { !$0.state.model.isEmpty }
    }

    // What New and the "model" call take; Go fills in the key it keeps.
    func who(thinkOn: String?) -> [String: String] {
        var who: [String: String] = [:]
        if let provider, let model {
            who = ["provider": provider, "name": model]
        }
        who["thinkOn"] = thinkOn
        return who
    }

    // Read once, and again after an account signs in and adds its models.
    @MainActor
    func models() async -> [Provider] {
        if knownModels.isEmpty, let xenon, let read: [Provider] = try? await xenon.callInBackground("models", [:]) {
            knownModels = read
        }
        return knownModels
    }

    // This device answers itself from now on, saved only once Go can use the
    // model. Go keeps a key the person typed, and uses the one it keeps when
    // none is sent; a running turn ends with the model it began with.
    @MainActor
    func use(provider: String, model: String, key: String) async throws {
        var who = ["provider": provider, "name": model]
        if !key.isEmpty {
            who["key"] = key
        }
        try await xenon?.runInBackground("model", who)
        self.provider = provider
        self.model = model
        thinkOn = nil
    }

    // The chats this device would answer go to the device named, which
    // answers them with its model; this device keeps its own for later.
    @MainActor
    func think(on device: String) async throws {
        try await xenon?.runInBackground("model", who(thinkOn: device))
        thinkOn = device
    }

    // Back to this device's own model, from thinking on another device.
    @MainActor
    func answerHere() async throws {
        try await xenon?.runInBackground("model", who(thinkOn: nil))
        thinkOn = nil
    }

    // Nothing can be sent until something answers.
    var needsModel: Bool {
        status?.word == "model.nothing_answers"
    }

    // GGUF repos on Hugging Face that match query, for a model on this device.
    @MainActor
    func searchModels(_ query: String) async throws -> [String] {
        guard let xenon else { return [] }
        let found: [String]? = try await xenon.callInBackground("search_models", ["query": query])
        return found ?? []
    }

    // A repo's models, one per quantization, e.g. "unsloth/Qwen3.5-0.8B-GGUF:Q4_0".
    @MainActor
    func quants(_ repo: String) async throws -> [String] {
        guard let xenon else { return [] }
        let found: [String]? = try await xenon.callInBackground("quants", ["repo": repo])
        return found ?? []
    }

    // A model's name as its provider lists it, or its ID when unknown.
    func modelName(_ id: String) -> String {
        knownModels.lazy.flatMap(\.models).first { $0.id == id }?.name ?? id
    }
}
