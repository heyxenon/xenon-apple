import SwiftUI

// A plugin on a device: "" is this one, as Go's calls take it.
struct PluginRef: Hashable, Identifiable {
    let place: String
    let name: String
    var id: Self { self }
}

// The programs xenon wrote to run on each device, under Pause all, a row
// each with what it waits for and a switch; a row opens the plugin's page. A
// device with none is left out while it's online.
struct PluginsPage: View {
    let device: Device
    @State private var everywhere: Everywhere?
    @State private var failure: String?
    @State private var reviewing: PluginRef?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(Words.Plugins.pauseAll, isOn: Binding(get: { paused }, set: pause))
                } footer: {
                    if paused {
                        Text(Words.Plugins.pausedAll)
                    }
                }
                if let failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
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
                ForEach(devices.filter { !$0.plugins.isEmpty || $0.problem != nil }) { listed in
                    Section(label(listed.device)) {
                        plugins(listed, at: place(listed))
                    }
                }
            }
            .formStyle(.grouped)
            .readableWidth()
            .navigationTitle(Words.Plugins.title)
            .navigationDestination(for: PluginRef.self) { ref in
                if let plugin = plugin(ref) {
                    PluginPage(device: device, plugin: plugin, place: ref.place, paused: paused, reload: reload)
                }
            }
        }
        .task(id: device.pluginsTold) { await reload() }
        .sheet(item: $reviewing) { ref in
            if let plugin = plugin(ref) {
                PluginReview(plugin: plugin) { act { try await device.turn(plugin, on: true, device: ref.place) } }
            }
        }
    }

    private func plugin(_ ref: PluginRef) -> Plugin? {
        devices.first { place($0) == ref.place }?.plugins.first { $0.name == ref.name }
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
            NavigationLink(value: PluginRef(place: place, name: plugin.name)) {
                PluginRow(plugin: plugin, summary: summary(plugin, here: place.isEmpty), fix: plugin.fix(here: place.isEmpty) != nil) {
                    on in
                    if on && reviewsBeforeOn {
                        reviewing = PluginRef(place: place, name: plugin.name)
                    } else {
                        act { try await device.turn(plugin, on: on, device: place) }
                    }
                }
            }
        }
        if let problem = listed.problem {
            Label(Word.say(problem), image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    // The one thing a row says: what holds it, what needs the person, or what sets it off.
    private func summary(_ plugin: Plugin, here: Bool) -> String {
        if paused {
            return Words.Plugins.paused
        }
        switch plugin.fix(here: here) {
        case .permission(let access): return Words.Plugins.summaryNeeds(access.title)
        case .failed: return plugin.lastRan.map { Words.Plugins.summaryFailed($0.short) } ?? Words.Plugins.summaryCouldntRun
        case nil: return plugin.triggers
        }
    }

    // What people call a device, as the Devices page shows it.
    private func label(_ name: String) -> String {
        if name == device.name, !device.state.label.isEmpty {
            return device.state.label
        }
        return device.peers.first { $0.name == name }?.shownName ?? name
    }

    // The switch shows the change at once.
    private func pause(_ on: Bool) {
        everywhere?.paused = on
        act { try await device.pausePlugins(on) }
    }

    private func reload() async {
        do {
            everywhere = try await device.loadEverywhere()
        } catch {
            failure = error.said
        }
    }

    // Read again after a change, so a switch shows it without waiting for Go's "plugins" event.
    private func act(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                failure = nil
                await reload()
            } catch {
                failure = error.said
            }
        }
    }
}

// A trigger's icon, the plugin's title, with Thinks when it has a prompt,
// one line under it, and its switch. A ring warns that it needs the person.
private struct PluginRow: View {
    let plugin: Plugin
    let summary: String
    let fix: Bool
    let turn: (Bool) -> Void
    @ScaledMetric private var size: CGFloat = 36

    var body: some View {
        HStack(spacing: Look.Space.m) {
            Image(plugin.icon)
                .foregroundStyle(Look.ink)
                .frame(width: size, height: size)
                .background(Look.container, in: Circle())
                .overlay { Circle().strokeBorder(fix ? Look.fail : Look.outline, lineWidth: 2) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Look.Space.s) {
                    Text(plugin.title)
                    if plugin.prompt != nil {
                        Text(Words.Plugins.thinks)
                            .font(.look(.caption))
                            .foregroundStyle(Look.quiet)
                    }
                }
                Text(summary)
                    .font(.look(.caption))
                    .foregroundStyle(fix ? Look.fail : Look.quiet)
                    .lineLimit(2)
            }
            Spacer(minLength: Look.Space.s)
            Toggle(plugin.title, isOn: Binding(get: { plugin.on }, set: turn))
                .labelsHidden()
        }
    }
}
