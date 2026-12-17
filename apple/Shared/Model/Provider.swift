import Foundation

// An entry of the "models" call.
struct Provider: Decodable, Identifiable {
    struct Model: Decodable, Identifiable {
        let id: String
        let name: String
        let size: Int64?  // the bytes a model offered here downloads
        let about: Word?  // what a model offered here is good for
    }

    let id: String
    let name: String
    let models: [Model]
    let apiKey: String?  // the key's environment name; an account's provider has none

    var needsKey: Bool { !(apiKey ?? "").isEmpty }

    enum CodingKeys: String, CodingKey {
        case id, name, models
        case apiKey = "api_key"
    }
}
