import SwiftUI

// Who answers: another device, or one of this device's sources, each a tap
// to switch to. Add opens the ways to get another.
struct ModelPage: View {
    let device: Device
    @State private var adding = false
    @State private var failure: String?

    var body: some View {
        Form {
            if !device.answerers.isEmpty || device.thinkOn != nil {
                RunsOn(device: device)
            }
            if let thinkOn = device.thinkOn {
                Section {
                    Text(Words.Model.answers(device.peers.first { $0.name == thinkOn }?.shownName ?? thinkOn))
                }
            } else {
                sources
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Words.Model.label)
        .task {
            _ = await device.models() // for the models' names
            await device.loadSources()
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                AddModelPage(device: device) { adding = false }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(Words.Common.cancel) { adding = false }
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 560)
            #endif
        }
    }

    @ViewBuilder private var sources: some View {
        Section {
            ForEach(device.sources) { source in
                SourceRow(source: source, modelName: device.modelName) { use(source) }
                    .contextMenu {
                        if !source.inUse {
                            Button(Words.Common.remove, role: .destructive) { remove(source) }
                        }
                    }
            }
            if device.sources.isEmpty {
                Text(Words.Model.nothingAnswers)
                    .foregroundStyle(Look.quiet)
            }
            if let failure {
                Label(failure, image: "warning")
                    .foregroundStyle(Look.fail)
            }
        }
        Section {
            Button(Words.Model.add) { adding = true }
        }
    }

    private func use(_ source: Source) {
        guard !source.inUse else { return }
        Task {
            do {
                try await device.use(source)
                failure = nil
            } catch {
                failure = error.said
            }
        }
    }

    private func remove(_ source: Source) {
        Task {
            do {
                try await device.remove(source)
                failure = nil
            } catch {
                failure = error.said
            }
        }
    }
}

// Which device answers this one's chats: this one, or another that answers.
private struct RunsOn: View {
    let device: Device
    @State private var failure: String?

    var body: some View {
        Section {
            Picker(Words.Model.runsOn, selection: Binding(get: { device.thinkOn ?? "" }, set: choose)) {
                Text(thisDeviceName).tag("")
                ForEach(choices, id: \.self) { name in
                    Text(device.peers.first { $0.name == name }?.shownName ?? name).tag(name)
                }
            }
            if let failure {
                Label(failure, image: "warning")
                    .foregroundStyle(Look.fail)
            }
        }
    }

    // The devices that answer, and the one thought on even while it's offline.
    private var choices: [String] {
        let answering = device.answerers.map(\.name)
        guard let thinkOn = device.thinkOn, !answering.contains(thinkOn) else { return answering }
        return answering + [thinkOn]
    }

    private func choose(_ name: String) {
        Task {
            do {
                if name.isEmpty {
                    try await device.answerHere()
                } else {
                    try await device.think(on: name)
                }
                failure = nil
            } catch {
                failure = error.said
            }
        }
    }
}

// A source: its name and account or model, a check on the one in use, and
// how it stands while it loads or after it failed.
private struct SourceRow: View {
    let source: Source
    let modelName: (String) -> String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Look.Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name)
                    if let detail {
                        Text(detail)
                            .font(.look(.caption))
                            .foregroundStyle(source.state == "failed" ? Look.fail : Look.quiet)
                    }
                }
                Spacer(minLength: Look.Space.s)
                if source.state == "loading" {
                    ProgressView()
                        .controlSize(.small)
                } else if source.inUse && source.state == "ready" {
                    Image("check")
                        .foregroundStyle(Look.link)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // Why it failed, that it's loading, the account's email, or the model a
    // provider answers with.
    private var detail: String? {
        switch source.state {
        case "failed": return source.why.map(Word.say)
        case "loading": return Words.Model.loading
        default: break
        }
        if let email = source.email {
            return email
        }
        return source.kind == "cloud" && !source.model.isEmpty ? modelName(source.model) : nil
    }
}

#if os(macOS)
private let thisDeviceName = Words.Devices.thisMac
#else
private let thisDeviceName = Words.Devices.thisIphone
#endif
