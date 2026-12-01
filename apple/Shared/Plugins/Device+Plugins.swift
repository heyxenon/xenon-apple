import Foundation

// The programs xenon wrote to run here, and turning one on or off or
// removing it; Go's "plugins" event shows the change.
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
    func remove(_ plugin: Plugin) async throws {
        try await xenon?.runInBackground("plugin.remove", ["name": plugin.name])
    }
}

private struct PluginOn: Encodable {
    let name: String
    let on: Bool
}
