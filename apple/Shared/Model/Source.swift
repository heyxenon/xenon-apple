import Foundation

// An entry of the "sources" call and event: one way this device can answer.
struct Source: Decodable, Identifiable {
    let id: String // e.g. "account:chatgpt"
    let kind: String // "local", "account" or "cloud"
    let provider: String
    let name: String
    let email: String?
    let model: String // for an account or a provider, the one in use, or ""
    let state: String // "ready", "loading" or "failed"
    let why: String?
    let inUse: Bool
}
