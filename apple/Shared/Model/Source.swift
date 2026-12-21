import Foundation

// An entry of the "sources" call and event: one way this device can answer.
struct Source: Decodable, Identifiable {
    let id: String  // e.g. "account:chatgpt"
    let kind: String  // "account", "cloud", "endpoint", "local" or "device", a model another device lends
    let provider: String
    let name: String
    let device: String?  // the device that lends a model, for kind "device"
    let email: String?
    let model: String  // for an account or a provider, the one in use, else the one it used last, or ""
    // "ready" or "failed"; a local model also "starting" or "stopped";
    // a lent one also "starting", "stopped", "notlent", "busy" or "offline"
    let state: String
    let why: String?
    let inUse: Bool
    let downloaded: Int?  // the percent of a local model downloaded, while it starts
    let notDownloaded: Bool?  // a model offered here, in use but not downloaded yet
}
