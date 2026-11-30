import SwiftUI

// Where this device's chats are answered: on this device, with one of its
// models, or on another device of the network. The tab shown first is where
// they're answered now.
struct ModelPage: View {
    let device: Device
    @State private var tab = Tab.here

    enum Tab { case here, another }

    var body: some View {
        Form {
            Section {
                Picker(Words.Model.runsOn, selection: $tab) {
                    Text(Words.Devices.thisDevice).tag(Tab.here)
                    Text(Words.Model.anotherDevice).tag(Tab.another)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity) // centred on the Mac, where a segmented control keeps its own width
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            switch tab {
            case .here:
                ThisDevice(device: device)
            case .another:
                Section {
                    AnotherDevice(device: device)
                }
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(Words.Model.label)
        .onAppear { tab = device.thinkOn == nil ? .here : .another }
        .task {
            _ = await device.models() // for the models' names
            await device.loadSources()
            await device.loadAccounts() // first run shows this page before the main window loads them
        }
    }
}

// This device's models, a tap to answer with one, and Start or Stop on the
// row of the model on this device in use; Remove is in a row's menu, or a
// swipe away on iPhone. Add a model opens the ways to add one in place,
// and they show from the start while there's none.
private struct ThisDevice: View {
    let device: Device
    @State private var adding = false
    @State private var failure: String?

    var body: some View {
        if !device.sources.isEmpty {
            Section {
                ForEach(device.sources) { source in
                    HStack {
                        ChoiceRow(title: source.name, detail: detail(source), failed: source.state == "failed", mark: mark(source)) { use(source) }
                        if source.id == device.local?.id {
                            StartStop(source: source, whileRunning: true) { start in run(start) }
                                .fixedSize() // its spacer leaves the rest of the row to the name
                        }
                    }
                    .contextMenu { removeButton(source) }
                    .swipeActions { removeButton(source) }
                }
                if let failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
                }
                if !adding {
                    Button(Words.Model.addModel) { adding = true }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Look.link)
                }
            }
        }
        if adding || device.sources.isEmpty {
            AddSections(device: device, cancel: device.sources.isEmpty ? nil : { adding = false }) { adding = false }
        }
    }

    // A check on the one answering, only while this device answers.
    private func mark(_ source: Source) -> ChoiceRow.Mark {
        source.state == "ready" && source.inUse && device.thinkOn == nil ? .chosen : .none
    }

    // Why it failed, how a model on this device starts or that it runs here,
    // the account's email, or the model a provider answers with.
    private func detail(_ source: Source) -> String? {
        switch source.state {
        case "failed":
            return source.why.map(Word.say)
        case "starting":
            return source.downloaded.map { Words.Model.downloading(String($0)) } ?? Words.Model.starting
        case "stopped":
            return Words.Model.stopped
        default:
            break
        }
        if source.kind == "local" {
            #if os(macOS)
            return Words.Model.onThisMac
            #else
            return Words.Model.onThisPhone
            #endif
        }
        if let email = source.email {
            return email
        }
        return source.kind == "cloud" && !source.model.isEmpty ? device.modelName(source.model) : nil
    }

    // Go refuses to remove the one in use.
    @ViewBuilder private func removeButton(_ source: Source) -> some View {
        if !source.inUse {
            Button(Words.Common.remove, role: .destructive) { remove(source) }
        }
    }

    // The one in use only brings the chats back here.
    private func use(_ source: Source) {
        guard !source.inUse || device.thinkOn != nil else { return }
        Task {
            do {
                if source.inUse {
                    try await device.answerHere()
                } else {
                    try await device.use(source)
                }
                failure = nil
            } catch {
                failure = error.said
            }
        }
    }

    private func run(_ start: Bool) {
        Task {
            do {
                try await device.runModel(start: start)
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

// Starts the model on this device while it is stopped or failed, and stops
// it while it starts, which cancels a download, and while it runs too where
// whileRunning.
struct StartStop: View {
    let source: Source
    let whileRunning: Bool
    let run: (_ start: Bool) -> Void

    var body: some View {
        HStack {
            Spacer()
            switch source.state {
            case "stopped", "failed":
                Button(Words.Common.start) { run(true) }
                    .buttonStyle(.primary)
            case "starting":
                Button(source.downloaded == nil ? Words.Common.stop : Words.Common.cancel) { run(false) }
                    .buttonStyle(.borderless)
            default:
                if whileRunning {
                    Button(Words.Common.stop) { run(false) }
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}
