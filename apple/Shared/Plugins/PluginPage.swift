import SwiftUI

// One plugin: what it does, what it needs from the person, its switch, when
// it ran and runs next, its last runs, and what to do with it.
struct PluginPage: View {
    let device: Device
    let plugin: Plugin
    let place: String // "" for this device
    let paused: Bool
    let act: (@escaping () async throws -> Void) -> Void
    @State private var removing = false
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
            Section {
                Toggle(Words.Plugins.on, isOn: Binding(get: { plugin.on }, set: { on in act { try await device.turn(plugin, on: on, device: place) } }))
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
                Runs(runs: runs ?? [], failure: failure)
            }
            Section {
                if plugin.prompt != nil, let chat = device.chats.list.first(where: { $0.title == plugin.title }) {
                    Button(Words.Plugins.seeChats) { device.requestedPage = .chat(chat.id) }
                }
                Button(Words.Plugins.runNow) { act { try await device.run(plugin, device: place) } }
                Button(Words.Plugins.change) { device.requestedDraft = Words.Plugins.changeAsk(plugin.title) }
                Button(Words.Common.remove, role: .destructive) { removing = true }
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(plugin.title)
        .task(id: plugin.ran) { await loadRuns() }
        .confirmationDialog(Words.Plugins.removeAsk(plugin.title), isPresented: $removing, titleVisibility: .visible) {
            Button(Words.Common.remove, role: .destructive) {
                act { try await device.remove(plugin, device: place) }
                dismiss()
            }
        } message: {
            Text(Words.Plugins.removeText)
        }
    }

    // Read again each time it runs.
    private func loadRuns() async {
        do {
            runs = try await device.runs(plugin, device: place)
            failure = nil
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
        Text(plugin.lastRan.map { Words.Plugins.ran($0.short) } ?? Words.Plugins.neverRan)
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
    let runs: [Ran]
    let failure: String?
    @State private var shown = 10

    var body: some View {
        if let failure {
            Text(failure)
                .foregroundStyle(Look.fail)
        }
        ForEach(Array(runs.prefix(shown).enumerated()), id: \.offset) { _, run in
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
        if runs.count > shown {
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
        default: return Words.Plugins.runRan(when) // ran, or an outcome newer than this app, with its why below
        }
    }
}
