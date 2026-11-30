import Foundation

// The programs xenon wrote to run on each device, and turning one on or off,
// running or removing it; device is "" for this one. Go's "plugins" event
// shows a change here.
extension Device {
    // This device's own, whose places it watches.
    @MainActor
    func loadPlugins() async {
        if let xenon, let read: [Plugin] = try? await xenon.callInBackground("plugins") {
            plugins = read
        }
    }

    @MainActor
    func loadEverywhere() async throws -> Everywhere? {
        try await xenon?.callInBackground("plugins.everywhere")
    }

    @MainActor
    func pausePlugins(_ on: Bool) async throws {
        try await xenon?.runInBackground("plugins.pause", ["on": on])
    }

    @MainActor
    func turn(_ plugin: Plugin, on: Bool, device: String) async throws {
        try await xenon?.runInBackground("plugin.on", PluginArgs(device: device, name: plugin.name, on: on))
    }

    @MainActor
    func run(_ plugin: Plugin, device: String) async throws {
        try await xenon?.runInBackground("plugin.run", ["device": device, "name": plugin.name])
    }

    @MainActor
    func remove(_ plugin: Plugin, device: String) async throws {
        try await xenon?.runInBackground("plugin.remove", ["device": device, "name": plugin.name])
    }

    // Newest first.
    @MainActor
    func runs(_ plugin: Plugin, device: String) async throws -> [Ran] {
        try await xenon?.callInBackground("plugin.runs", ["device": device, "name": plugin.name]) ?? []
    }

    // Tells Go what this device heard, in order, which sets off the plugins
    // waiting for it; a failed one only means none ran.
    func heard(_ event: [String: Any]) {
        let args = String(decoding: try! JSONSerialization.data(withJSONObject: event), as: UTF8.self)
        pluginEvents.async { [xenon] in _ = try? xenon?.call("plugin.event", args: args) }
    }
}

private let pluginEvents = DispatchQueue(label: "xenon-plugin-events")

private struct PluginArgs: Encodable {
    let device: String
    let name: String
    let on: Bool
}
