import SwiftUI

// Where this device's chats are answered: on this device, with one of its
// models, or on another device of the network. The tab shown first is where
// they're answered now.
struct ModelPage: View {
    let device: Device
    @State private var tab = Tab.here
    @State private var adding: AddSheet.Way?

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
                .frame(maxWidth: .infinity)  // centred on the Mac, where a segmented control keeps its own width
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            switch tab {
            case .here:
                ThisDevice(device: device, adding: $adding)
            case .another:
                Section {
                    AnotherDevice(device: device)
                } footer: {
                    Text(Words.Model.anotherAbout)
                }
            }
            if device.welcomed {
                VoiceSection(voice: device.voice)
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(Words.Model.label)
        .sheet(item: $adding) { way in
            AddSheet(device: device, way: way) { adding = nil }
        }
        .onAppear { tab = device.thinkOn == nil ? .here : .another }
        .task {
            _ = await device.models()  // for the models' names
            await device.loadSources()
            await device.loadAccounts()  // first run shows this page before the main window loads them
        }
    }
}

// This device's models under Your models, a tap to answer with one, and
// Start or Stop on the row of the model on this device in use; Remove is in
// a row's menu, or a swipe away on iPhone. Then lending the model here, the
// models other devices lend, and the ways to add one.
private struct ThisDevice: View {
    let device: Device
    @Binding var adding: AddSheet.Way?
    @State private var failure: String?

    var body: some View {
        Section {
            if yours.isEmpty {
                Text(Words.Model.noneYet)
                    .foregroundStyle(Look.quiet)
            }
            ForEach(yours) { source in
                ChoiceRow(
                    icon: icon(source), title: title(source), detail: detail(source), failed: source.state == "failed", mark: mark(source)
                ) {
                    use(source)
                } trailing: {
                    if source.id == device.local?.id {
                        StartStop(source: source, whileRunning: true) { start in run(start) }
                            .fixedSize()
                    }
                }
                .contextMenu { removeButton(source) }
                .swipeActions { removeButton(source) }
            }
        } header: {
            Text(Words.Model.yourModels)
        } footer: {
            if let failure {
                Label(failure, image: "warning")
                    .foregroundStyle(Look.fail)
            }
        }
        if yours.contains(where: { $0.kind == "local" }) {
            Section {
                LendToggle(device: device)
            }
        }
        if !borrowed.isEmpty {
            Section {
                ForEach(borrowed) { source in
                    ChoiceRow(
                        icon: "chip", title: source.name, detail: lentDetail(source), failed: source.state == "failed", mark: mark(source)
                    ) {
                        use(source)
                    }
                    .disabled(source.state == "offline")
                }
                if let here = device.fallbackHere {
                    Button(Words.Model.useHere) { use(here) }
                }
            } header: {
                Text(Words.Model.fromDevices)
            } footer: {
                Text(Words.Model.borrowAbout)
            }
        }
        AddSections(device: device, adding: $adding)
    }

    // One not downloaded yet shows with the models to download.
    private var yours: [Source] {
        device.sources.filter { $0.notDownloaded != true && $0.kind != "device" }
    }

    // Models other devices run and lend to this one.
    private var borrowed: [Source] {
        device.sources.filter { $0.kind == "device" }
    }

    // A check on the one answering, only while this device answers.
    private func mark(_ source: Source) -> ChoiceMark {
        source.state == "ready" && source.inUse && device.thinkOn == nil ? .chosen : .none
    }

    private func icon(_ source: Source) -> String {
        switch source.kind {
        case "account": "person"
        case "cloud", "endpoint": "key"
        default: "chip"
        }
    }

    // The model an account or a provider answers with, else its name.
    private func title(_ source: Source) -> String {
        source.kind != "local" && !source.model.isEmpty ? device.modelName(source.model) : source.name
    }

    // Why it failed, that a model on this device starts, where it runs and
    // its size, or whose account or key answers.
    private func detail(_ source: Source) -> String? {
        switch source.state {
        case "failed":
            return source.why.map(Word.say)
        case "starting":
            return Words.Model.starting
        default:
            break
        }
        switch source.kind {
        case "local":
            #if os(macOS)
                return device.withSize(source.model, Words.Model.onThisMac)
            #else
                return device.withSize(source.model, Words.Model.onThisPhone)
            #endif
        case "account":
            return source.model.isEmpty ? source.email : Words.Model.accountOf(source.name)
        case "endpoint":
            return Words.Model.endpointOf(source.name)
        default:
            return source.model.isEmpty ? Words.Model.key : Words.Model.keyOf(source.name)
        }
    }

    // Why it failed, else the device it runs on and how it is there.
    private func lentDetail(_ source: Source) -> String? {
        let on = source.device ?? ""
        switch source.state {
        case "failed": return source.why.map(Word.say)
        case "busy": return Words.Model.onDeviceBusy(on)
        case "starting": return Words.Model.onDeviceStarting(on)
        case "stopped": return Words.Model.onDeviceStopped(on)
        case "notlent": return Words.Model.onDeviceNotLent(on)
        case "offline": return Words.Model.onDeviceOffline(on)
        default: return Words.Model.onDevice(on)
        }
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

// Lets the person's other devices use the model running here; Go keeps the
// choice.
private struct LendToggle: View {
    private struct Answer: Decodable {
        let on: Bool
    }

    let device: Device
    @State private var on: Bool?  // nil until Go says

    var body: some View {
        Toggle(isOn: Binding(get: { on == true }, set: lend)) {
            Text(Words.Model.lend)
            Text(Words.Model.lendAbout)
        }
        .disabled(on == nil)
        .task {
            if let xenon = device.xenon, let read: Answer = try? await xenon.callInBackground("lending") {
                on = read.on
            }
        }
    }

    private func lend(_ on: Bool) {
        self.on = on
        device.call("lending.set", ["on": on])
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
        switch source.state {
        case "stopped", "failed":
            Button(Words.Common.start) { run(true) }
                .buttonStyle(.borderedProminent)
        case "starting":
            Button(source.downloaded == nil ? Words.Common.stop : Words.Common.cancel) { run(false) }
                .buttonStyle(.bordered)
        default:
            if whileRunning {
                Button(Words.Common.stop) { run(false) }
                    .buttonStyle(.bordered)
            }
        }
    }
}
