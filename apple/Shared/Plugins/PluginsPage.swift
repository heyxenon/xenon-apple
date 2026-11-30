import SwiftUI

// The programs xenon wrote to run on each device, under Pause all, each with
// what it does and a switch; Run now and Remove are in a row's menu. A device
// with none is left out while it's online.
struct PluginsPage: View {
    let device: Device
    @State private var everywhere: Everywhere?
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                Toggle(Words.Plugins.pauseAll, isOn: Binding(get: { paused }, set: pause))
                if let failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
                }
            }
            if devices.allSatisfy(\.plugins.isEmpty) {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Words.Plugins.none)
                        Text(Words.Plugins.noneHow)
                            .font(.look(.caption))
                            .foregroundStyle(Look.quiet)
                    }
                }
            }
            ForEach(devices.filter { !$0.plugins.isEmpty || !$0.online || $0.problem != nil }) { listed in
                Section(label(listed.device)) {
                    plugins(listed, at: place(listed))
                }
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(Words.Plugins.title)
        .task { await reload() }
        .onChange(of: device.plugins) { Task { await reload() } }
    }

    // This device's calls take no device.
    private func place(_ listed: DevicePlugins) -> String {
        listed.id == devices.first?.id ? "" : listed.device
    }

    // Until the other devices answer, this one's own.
    private var devices: [DevicePlugins] {
        everywhere?.devices ?? [DevicePlugins(device: device.name ?? "", online: true, plugins: device.plugins, problem: nil)]
    }

    private var paused: Bool { everywhere?.paused ?? false }

    @ViewBuilder
    private func plugins(_ listed: DevicePlugins, at place: String) -> some View {
        ForEach(listed.plugins) { plugin in
            PluginRow(plugin: plugin, notes: notes(place), here: place.isEmpty, openPermissions: { device.requestedPage = .permissions }, runs: { try await device.runs(plugin, device: place) }) { on in
                act(at: place) { try await device.turn(plugin, on: on, device: place) }
            }
            .contextMenu { actions(plugin, at: place) }
        }
        if !listed.online {
            Text(Words.Plugins.away(label(listed.device)))
                .foregroundStyle(Look.quiet)
        } else if let problem = listed.problem {
            Label(Word.say(problem), image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    // What a row's caption starts with: whether all are paused, and the
    // device it runs on unless it's this one.
    private func notes(_ place: String) -> String {
        [paused ? Words.Plugins.paused : nil, place.isEmpty ? nil : Words.Plugins.onDevice(label(place))]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    // What people call a device, as the Devices page shows it.
    private func label(_ name: String) -> String {
        if name == device.name, !device.state.label.isEmpty {
            return device.state.label
        }
        return device.peers.first { $0.name == name }?.shownName ?? name
    }

    @ViewBuilder
    private func actions(_ plugin: Plugin, at place: String) -> some View {
        Button(Words.Plugins.runNow) {
            act(at: place) { try await device.run(plugin, device: place) }
        }
        Button(Words.Common.remove, role: .destructive) {
            act(at: place) { try await device.remove(plugin, device: place) }
        }
    }

    // The switch shows the change at once.
    private func pause(_ on: Bool) {
        everywhere?.paused = on
        act(at: "") { try await device.pausePlugins(on) }
    }

    private func reload() async {
        do {
            everywhere = try await device.loadEverywhere()
        } catch {
            failure = error.said
        }
    }

    // Go's "plugins" event shows a change here; another device's needs a reload.
    private func act(at place: String, _ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                failure = nil
            } catch {
                failure = error.said
            }
            if !place.isEmpty {
                await reload()
            }
        }
    }
}

// What it does and what sets it off, its prompt or tools, when it last ran
// and why that failed, a permission its trigger lacks here, and its switch;
// opening it shows its last runs.
private struct PluginRow: View {
    let plugin: Plugin
    let notes: String // e.g. "Paused · On mac"
    let here: Bool // on this device, whose permissions it can check
    let openPermissions: () -> Void
    let runs: () async throws -> [Ran]
    let turn: (Bool) -> Void

    var body: some View {
        DisclosureGroup {
            Runs(load: runs)
                .font(.look(.caption))
        } label: {
            HStack(alignment: .top) {
                about
                Spacer()
                Toggle(plugin.title, isOn: Binding(get: { plugin.on }, set: turn))
                    .labelsHidden()
            }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(plugin.title)
            Group {
                Text(caption)
                Text(plugin.about)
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

    // The same order on every platform: Paused · On mac · Thinks · When…
    private var caption: String {
        let kind = plugin.prompt == nil ? Words.Plugins.runsCode : Words.Plugins.thinks
        return ([notes, kind, triggers].filter { !$0.isEmpty }).joined(separator: " · ")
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
        case "signal": Words.Plugins.onSignal
        case "presence": Words.Plugins.onPresence
        case "motion": Words.Plugins.onMotion
        default: Words.Plugins.onTime
        }
    }

    // Only a place needs a permission here, and it needs Always.
    private var lacking: Access? {
        here && plugin.when.contains { $0.on == "place" } && !Access.locationAlways.granted ? .locationAlways : nil
    }
}

// A plugin's last runs, newest first, read each time the row opens: how each ended
// and when, why, and the tools it used.
private struct Runs: View {
    let load: () async throws -> [Ran]
    @State private var runs: [Ran]?
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.xs) {
            if let failure {
                Text(failure)
                    .foregroundStyle(Look.fail)
            } else if runs?.isEmpty == true {
                Text(Words.Plugins.neverRan)
            }
            ForEach(Array((runs ?? []).enumerated()), id: \.offset) { _, run in
                VStack(alignment: .leading, spacing: 2) {
                    Text(ended(run))
                    Group {
                        if let why = run.why {
                            Text(Word.say(why))
                        }
                        if let tools = run.tools, !tools.isEmpty {
                            Text(Words.Plugins.uses(tools.map(toolName).joined(separator: ", ")))
                        }
                    }
                    .foregroundStyle(Look.quiet)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task {
            do {
                runs = try await load()
            } catch {
                failure = error.said
            }
        }
    }

    private func ended(_ run: Ran) -> String {
        let when = run.when?.formatted(date: .numeric, time: .shortened) ?? run.at
        switch run.outcome {
        case "skipped": return Words.Plugins.runSkipped(when)
        case "failed": return Words.Plugins.runFailed(when)
        case "refused": return Words.Plugins.runRefused(when)
        case "late": return Words.Plugins.runLate(when)
        default: return Words.Plugins.runRan(when)
        }
    }
}
