import SwiftUI

// One plugin: what it does, what it needs from the person, its switch, when
// it ran and runs next, its last runs, and what to do with it.
struct PluginPage: View {
    let device: Device
    let plugin: Plugin
    let place: String  // "" for this device
    let paused: Bool
    let reload: () async -> Void  // the list this page shows a plugin of
    @State private var removing = false
    @State private var reviewing = false
    @State private var runs: [Ran]?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: Look.Space.s) {
                    Image(plugin.icon)
                        .foregroundStyle(Look.quiet)
                        .accessibilityHidden(true)
                    Text(plugin.about)
                    Text(plugin.triggers)
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                }
            }
            fix
            if let failure {
                Section {
                    Text(failure)
                        .foregroundStyle(Look.fail)
                }
            }
            Section {
                Toggle(Words.Plugins.on, isOn: Binding(get: { plugin.on }, set: turn))
                if paused {
                    Text(Words.Plugins.pausedAll)
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                }
            }
            Section {
                facts
            }
            Section(Words.Plugins.runs) {
                Runs(runs: runs)
            }
            Section {
                if place.isEmpty, plugin.prompt != nil, let chat = device.chats.list.first(where: { $0.title == plugin.title }) {
                    Button(Words.Plugins.seeChats) { device.requestedPage = .chat(chat.id) }
                }
                Button(Words.Plugins.runNow) { attempt { try await device.run(plugin, device: place) } }
                Button(Words.Plugins.change) { device.requestedDraft = Words.Plugins.changeAsk(plugin.title) }
                Button(Words.Common.remove, role: .destructive) { removing = true }
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(plugin.title)
        .task(id: plugin.ran) { await loadRuns() }
        .sheet(isPresented: $reviewing) {
            PluginReview(plugin: plugin) { attempt { try await device.turn(plugin, on: true, device: place) } }
        }
        .confirmationDialog(Words.Plugins.removeAsk(plugin.title), isPresented: $removing, titleVisibility: .visible) {
            Button(Words.Common.remove, role: .destructive) {
                attempt {
                    try await device.remove(plugin, device: place)
                    dismiss()
                }
            }
        } message: {
            Text(Words.Plugins.removeText)
        }
    }

    private func turn(_ on: Bool) {
        if on && reviewsBeforeOn {
            reviewing = true
        } else {
            attempt { try await device.turn(plugin, on: on, device: place) }
        }
    }

    // A call's failure shows on this page, not the list's.
    private func attempt(_ action: @escaping () async throws -> Void) {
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

    // Read again each time it runs.
    private func loadRuns() async {
        do {
            runs = try await device.runs(plugin, device: place)
            failure = nil
        } catch is CancellationError {
            return
        } catch {
            failure = error.said
        }
    }

    // Only this device's permissions can be seen and opened here.
    @ViewBuilder
    private var fix: some View {
        switch plugin.fix(here: place.isEmpty) {
        case .permission(let access):
            Section {
                Text(Words.Plugins.needs(access.title))
                Button(Words.Permissions.title) { device.requestedPage = .permissions }
            }
        case .failed:
            Section {
                Text(Words.Plugins.failed(Word.say(plugin.problem ?? "")))
                    .foregroundStyle(Look.fail)
                Button(Words.Plugins.fixInChat) { device.requestedDraft = Words.Plugins.fixAsk(plugin.title) }
            }
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var facts: some View {
        if let last = plugin.lastRan {
            Text(Words.Plugins.ran(last.short))
        }
        if plugin.on, let next = plugin.nextRun {
            Text(Words.Plugins.next(next.short))
        }
        if let prompt = plugin.prompt {
            Text("“" + prompt + "”")
        } else {
            Text(Words.Plugins.uses((plugin.tools ?? []).map(toolName).joined(separator: ", ")))
        }
    }
}

// A plugin's last runs, newest first: how each ended and when, why, and the
// tools it used; ten at a time.
private struct Runs: View {
    let runs: [Ran]?
    @State private var shown = 10

    var body: some View {
        if runs?.isEmpty == true {
            Text(Words.Plugins.neverRan)
                .font(.look(.caption))
        }
        ForEach(Array((runs ?? []).prefix(shown).enumerated()), id: \.offset) { _, run in
            VStack(alignment: .leading, spacing: 2) {
                Text(ended(run))
                if let why = run.why {
                    Text(Word.say(why)).foregroundStyle(Look.quiet)
                }
                if let tools = run.tools, !tools.isEmpty {
                    Text(Words.Plugins.uses(tools.map(toolName).joined(separator: ", "))).foregroundStyle(Look.quiet)
                }
            }
            .font(.look(.caption))
        }
        if (runs?.count ?? 0) > shown {
            Button(Words.Plugins.olderRuns) { shown += 10 }
        }
    }

    private func ended(_ run: Ran) -> String {
        let when = run.when?.short ?? run.at
        switch run.outcome {
        case "late": return Words.Plugins.runLate(when)
        case "skipped": return Words.Plugins.runSkipped(when)
        case "failed": return Words.Plugins.runFailed(when)
        case "refused": return Words.Plugins.runRefused(when)
        default: return Words.Plugins.runRan(when)  // ran, or an outcome newer than this app, with its why below
        }
    }
}
