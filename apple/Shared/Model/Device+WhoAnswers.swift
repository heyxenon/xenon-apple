import Foundation

// Who answers this device's chats: a model of its own, from a provider or
// on this device, or another device it thinks on.
extension Device {
    // The network's devices that answer, which this one can think on.
    var answerers: [Peer] {
        peers.filter { !$0.state.model.isEmpty }
    }

    // What New and the "model" call take; an account's model, such as ChatGPT's, has no key.
    func who(thinkOn: String?) -> [String: String] {
        var who: [String: String] = [:]
        if let provider, let model {
            who = ["provider": provider, "name": model, "key": (try? keys.string(forKey: provider)) ?? ""]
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

    // Who answers, as the person knows it once the models are read, or nil when nothing does.
    var whoAnswers: String? {
        if let thinkOn {
            guard let peer = peers.first(where: { $0.name == thinkOn }), !peer.state.model.isEmpty else { return thinkOn }
            return Words.Model.saved(peer.shownName, modelName(peer.state.model))
        }
        guard let provider, let model else { return nil }
        let providerName = knownModels.first { $0.id == provider }?.name ?? provider
        if let email = account(provider)?.email {
            return Words.Model.savedAccount(providerName, email)
        }
        return Words.Model.saved(providerName, modelName(model))
    }

    // This device answers itself from now on, saved only once Go can use the
    // model; an empty key keeps the saved one, and a running turn ends with
    // the model it began with.
    @MainActor
    func use(provider: String, model: String, key: String) async throws {
        let key = key.isEmpty ? (try? keys.string(forKey: provider)) ?? "" : key
        try await xenon?.runInBackground("model", ["provider": provider, "name": model, "key": key])
        if !key.isEmpty {
            try keys.setString(key, forKey: provider)
        }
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
