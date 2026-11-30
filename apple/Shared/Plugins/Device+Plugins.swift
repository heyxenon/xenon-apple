import Foundation

// The programs xenon wrote to run here, and turning one on or off, running
// or removing it; Go's "plugins" event shows the change.
extension Device {
    @MainActor
    func loadPlugins() async {
        if let xenon, let read: [Plugin] = try? await xenon.callInBackground("plugins") {
            plugins = read
        }
    }

    @MainActor
    func turn(_ plugin: Plugin, on: Bool) async throws {
        try await xenon?.runInBackground("plugin.on", PluginOn(name: plugin.name, on: on))
    }

    @MainActor
    func run(_ plugin: Plugin) async throws {
        try await xenon?.runInBackground("plugin.run", ["name": plugin.name])
    }

    @MainActor
    func remove(_ plugin: Plugin) async throws {
        try await xenon?.runInBackground("plugin.remove", ["name": plugin.name])
    }

    // Tells Go what this device heard, in order, which sets off the plugins
    // waiting for it; a failed one only means none ran.
    func heard(_ event: [String: Any]) {
        let args = String(decoding: try! JSONSerialization.data(withJSONObject: event), as: UTF8.self)
        pluginEvents.async { [xenon] in _ = try? xenon?.call("plugin.event", args: args) }
    }
}

private let pluginEvents = DispatchQueue(label: "xenon-plugin-events")

private struct PluginOn: Encodable {
    let name: String
    let on: Bool
}
