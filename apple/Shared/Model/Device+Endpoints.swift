import Foundation

// A server xenon fills the form in for, such as Ollama.
struct EndpointPreset: Decodable, Identifiable, Hashable {
    let name: String
    let url: String
    let protocolName: String  // "openai" or "anthropic"
    var id: String { name }

    private enum CodingKeys: String, CodingKey {
        case name, url
        case protocolName = "protocol"
    }
}

// What the form sends: a server of the person's own. An empty key keeps the saved one.
struct EndpointFields: Encodable {
    var name = ""
    var url = ""
    var protocolName = "openai"
    var model = ""
    var key = ""

    private enum CodingKeys: String, CodingKey {
        case name, url, model, key
        case protocolName = "protocol"
    }
}

// A server of the person's own that speaks the OpenAI or Anthropic API; Go
// checks it and keeps the key.
extension Device {
    func endpointPresets() async -> [EndpointPreset] {
        (try? await xenon?.callInBackground("endpoint.presets")) ?? []
    }

    // The models the server lists, none when it doesn't. It throws Go's reason for a wrong URL or key.
    func endpointModels(_ form: EndpointFields) async throws -> [String] {
        try await xenon?.callInBackground("endpoint.models", form) ?? []
    }

    // Checks and keeps the server, then answers with its model.
    @MainActor
    func addEndpoint(_ form: EndpointFields) async throws {
        struct Added: Decodable { let provider, model: String }
        guard let added: Added = try await xenon?.callInBackground("endpoint.add", form) else { return }
        try await use(provider: added.provider, model: added.model, key: "")
    }
}
