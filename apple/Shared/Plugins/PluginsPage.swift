import SwiftUI

// The programs xenon wrote to run here, each with what it does and a switch;
// Run now and Remove are in a row's menu, or a swipe away on iPhone.
struct PluginsPage: View {
    let device: Device
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                ForEach(device.plugins) { plugin in
                    PluginRow(plugin: plugin, openPermissions: { device.requestedPage = .permissions }) { on in
                        act { try await device.turn(plugin, on: on) }
                    }
                    .contextMenu { actions(plugin) }
                    .swipeActions { actions(plugin) }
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

    @ViewBuilder
    private func actions(_ plugin: Plugin) -> some View {
        Button(Words.Plugins.runNow) {
            act { try await device.run(plugin) }
        }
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

// Its title and switch, what it does and what sets it off, its prompt or
// tools, when it last ran and why that failed, and a permission its trigger
// lacks.
private struct PluginRow: View {
    let plugin: Plugin
    let openPermissions: () -> Void
    let turn: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { plugin.on }, set: turn)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(plugin.title)
                Group {
                    Text(plugin.about)
                    Text((plugin.prompt == nil ? Words.Plugins.runsCode : Words.Plugins.thinks) + " · " + triggers)
                    if let prompt = plugin.prompt {
                        Text("“" + prompt + "”")
                    } else {
                        Text(Words.Plugins.uses((plugin.tools ?? []).map(toolName).joined(separator: ", ")))
                    }
                    Text(plugin.lastRan.map { Words.Plugins.ran($0.formatted(date: .numeric, time: .shortened)) } ?? Words.Plugins.neverRan)
                }
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
                if let problem = plugin.problem {
                    Text(Words.Plugins.failed(Word.say(problem)))
                        .font(.look(.caption))
                        .foregroundStyle(Look.fail)
                }
                if let lacking {
                    Button(Words.Plugins.needs(lacking.title), action: openPermissions)
                        .font(.look(.caption))
                        .buttonStyle(.borderless)
                        .foregroundStyle(Look.link)
                }
            }
        }
    }

    private var triggers: String {
        plugin.when.map(said).joined(separator: " · ")
    }

    // A schedule has no on.
    private func said(_ trigger: Plugin.When) -> String {
        switch trigger.on {
        case "run": Words.Plugins.onRun
        case "reply": Words.Plugins.onReply
        case "notice": Words.Plugins.onNotice
        case "notice_removed": Words.Plugins.onNoticeRemoved
        case "power": Words.Plugins.onPower
        case "screen": Words.Plugins.onScreen
        case "place": Words.Plugins.onPlace
        case "bluetooth": Words.Plugins.onBluetooth
        case "focus": Words.Plugins.onFocus
        default: Words.Plugins.onTime
        }
    }

    // Only a place needs a permission here, and it needs Always.
    private var lacking: Access? {
        plugin.when.contains { $0.on == "place" } && !Access.locationAlways.granted ? .locationAlways : nil
    }
}
