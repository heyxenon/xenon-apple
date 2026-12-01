import SwiftUI

// The programs xenon wrote to run here, each with what it uses and a switch;
// Remove is in a row's menu, or a swipe away on iPhone.
struct PluginsPage: View {
    let device: Device
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                ForEach(device.plugins) { plugin in
                    PluginRow(plugin: plugin) { on in
                        act { try await device.turn(plugin, on: on) }
                    }
                    .contextMenu { removeButton(plugin) }
                    .swipeActions { removeButton(plugin) }
                }
                if device.plugins.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Words.Plugins.none)
                        Text(Words.Plugins.noneHow)
                            .font(.look(.caption))
                            .foregroundStyle(Look.quiet)
                    }
                }
                if let failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
                }
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(Words.Plugins.title)
        .task { await device.loadPlugins() }
    }

    private func removeButton(_ plugin: Plugin) -> some View {
        Button(Words.Common.remove, role: .destructive) {
            act { try await device.remove(plugin) }
        }
    }

    private func act(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                failure = nil
            } catch {
                failure = error.said
            }
        }
    }
}

// Its title, what it does, what it uses and why its last run failed, with
// its switch.
private struct PluginRow: View {
    let plugin: Plugin
    let turn: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { plugin.on }, set: turn)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.title)
                Group {
                    Text(plugin.about)
                    Text(Words.Plugins.uses(plugin.tools.map(toolName).joined(separator: ", ")))
                }
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
                if let problem = plugin.problem {
                    Text(Words.Plugins.failed(problem))
                        .font(.look(.caption))
                        .foregroundStyle(Look.fail)
                }
            }
        }
    }
}
