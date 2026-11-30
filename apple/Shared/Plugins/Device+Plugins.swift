import Foundation

// The programs xenon wrote to run here, and turning one on or off, running
// or removing it; Go's "plugins" event shows the change.
extension Device {
    @MainActor
    func loadPlugins() async {
        if let xenon, let read: [Plugin] = try? await xenon.callInBackground("plugins", [:]) {
            plugins = read
        }
    }

    // runInBackground takes only strings, and on is a bool.
    @MainActor
    func turn(_ plugin: Plugin, on: Bool) async throws {
        guard let xenon else { return }
        let args = String(decoding: try JSONEncoder().encode(PluginOn(name: plugin.name, on: on)), as: UTF8.self)
        _ = try await Task.detached { try xenon.call("plugin.on", args: args) }.value
    }

    @MainActor
    func run(_ plugin: Plugin) async throws {
        try await xenon?.runInBackground("plugin.run", ["name": plugin.name])
    }

    @MainActor
    func remove(_ plugin: Plugin) async throws {
        try await xenon?.runInBackground("plugin.remove", ["name": plugin.name])
    }

    // Tells Go what this device heard, which sets off the plugins waiting for
    // it; a failed one only means none ran.
    func heard(_ event: [String: Any]) {
        let args = String(decoding: try! JSONSerialization.data(withJSONObject: event), as: UTF8.self)
        DispatchQueue.global().async { [xenon] in _ = try? xenon?.call("plugin.event", args: args) }
    }
}

private struct PluginOn: Encodable {
    let name: String
    let on: Bool
}
