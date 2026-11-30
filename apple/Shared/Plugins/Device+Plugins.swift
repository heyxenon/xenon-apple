import Foundation

// The programs xenon wrote to run on each device, and turning one on or off,
// running or removing it; device is "" for this one. Go's "plugins" event
// shows a change here.
extension Device {
    // This device's own, whose places it watches.
    @MainActor
    func loadPlugins() async {
        if let xenon, let read: [Plugin] = try? await xenon.callInBackground("plugins", [:]) {
            plugins = read
        }
    }

    @MainActor
    func loadEverywhere() async throws -> Everywhere? {
        try await xenon?.callInBackground("plugins.everywhere", [:])
    }

    @MainActor
    func pausePlugins(_ on: Bool) async throws {
        try await callPlugins("plugins.pause", ["on": on])
    }

    @MainActor
    func turn(_ plugin: Plugin, on: Bool, device: String) async throws {
        try await callPlugins("plugin.on", PluginArgs(device: device, name: plugin.name, on: on))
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

    // A signal from the Shortcuts action Tell xenon. Go is up as soon as
    // xenon is, unless it failed to start.
    @MainActor
    func signal(_ name: String, text: String?) async throws {
        guard let xenon else { throw ToolError(error ?? Words.Join.couldnt) }
        try await xenon.runInBackground("plugin.signal", ["name": name, "text": text ?? "", "from": "Shortcuts"])
    }

    // Tells Go what this device heard, which sets off the plugins waiting for
    // it; a failed one only means none ran.
    func heard(_ event: [String: Any]) {
        let args = String(decoding: try! JSONSerialization.data(withJSONObject: event), as: UTF8.self)
        DispatchQueue.global().async { [xenon] in _ = try? xenon?.call("plugin.event", args: args) }
    }

    // runInBackground takes only strings, and on is a bool.
    @MainActor
    private func callPlugins(_ name: String, _ args: some Encodable) async throws {
        guard let xenon else { return }
        let json = String(decoding: try JSONEncoder().encode(args), as: UTF8.self)
        _ = try await Task.detached { try xenon.call(name, args: json) }.value
    }
}

private struct PluginArgs: Encodable {
    let device: String
    let name: String
    let on: Bool
}
