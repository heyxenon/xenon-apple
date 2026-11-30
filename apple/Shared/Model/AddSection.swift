import SwiftUI

// The ways to add a model, each opening on its own: signing in to ChatGPT
// until it's signed in, a cloud service's API key, or a model to download
// and run on this device.
struct AddSection: View {
    let device: Device
    @State private var sheet: Sheet?

    enum Sheet: String, Identifiable {
        case key, download
        var id: String { rawValue }
    }

    var body: some View {
        Section(Words.Model.addModel) {
            if let chatGPT {
                SignInRow(device: device, account: chatGPT)
            }
            ChoiceRow(icon: "key", title: Words.Model.useKey, detail: nil, mark: .none) { sheet = .key }
                .overlay(alignment: .trailing) { chevron }
            ChoiceRow(icon: "download", title: Words.Model.download, detail: nil, mark: .none) { sheet = .download }
                .overlay(alignment: .trailing) { chevron }
        }
        .sheet(item: $sheet) { shown in
            NavigationStack {
                Form {
                    switch shown {
                    case .key:
                        Section {
                            KeyForm(device: device) { sheet = nil }
                        }
                    case .download:
                        DownloadList(device: device)
                    }
                }
                .formStyle(.grouped)
                .navigationTitle(shown == .key ? Words.Model.useKey : Words.Model.download)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(Words.Common.done) { sheet = nil }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 420)
            #endif
        }
    }

    private var chatGPT: Device.Account? {
        device.account("chatgpt").flatMap { $0.email == nil ? $0 : nil }
    }

    private var chevron: some View {
        Image("chevron-right")
            .foregroundStyle(Look.quiet)
            .allowsHitTesting(false)
    }
}

// Signs in to ChatGPT with its plan in the browser, which needs no key, then
// answers with its first model.
private struct SignInRow: View {
    let device: Device
    let account: Device.Account
    @State private var signingIn = false
    @State private var cancelled = false
    @State private var problem: String?

    var body: some View {
        HStack(spacing: Look.Space.m) {
            ChoiceRow(icon: "person", title: Words.Account.signInWith(account.name),
                      detail: signingIn ? Words.Account.waitingFor(account.name) : problem,
                      failed: !signingIn && problem != nil, mark: .none, action: signIn)
                .disabled(signingIn)
            if signingIn {
                ProgressView()
                    .controlSize(.small)
                Button(Words.Common.cancel) {
                    cancelled = true
                    Task { await device.cancelSignIn() }
                }
                .buttonStyle(.bordered)
            } else {
                Image("chevron-right")
                    .foregroundStyle(Look.quiet)
            }
        }
    }

    private func signIn() {
        problem = nil
        cancelled = false
        signingIn = true
        Task {
            do {
                try await device.useAccount(account.provider)
            } catch {
                if !cancelled {
                    problem = error.said
                }
            }
            signingIn = false
        }
    }
}

// The models xenon offers to run on this device that aren't here yet. One
// tap answers with it, which downloads and starts it; its row shows how far
// along it is, then it moves to Your models.
private struct DownloadList: View {
    let device: Device
    @State private var failure: String?

    var body: some View {
        Section {
            ForEach(toDownload) { model in
                DownloadRow(device: device, model: model, source: pending?.model == model.id ? pending : nil) {
                    Task { await download(model) }
                } cancel: {
                    Task { await cancel() }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: Look.Space.s) {
                if let failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
                }
                Text(Words.Model.localAbout)
            }
        }
        .task { _ = await device.models() }
    }

    private var toDownload: [Provider.Model] {
        let here = device.sources.filter { $0.kind == "local" && $0.notDownloaded != true }.map(\.model)
        return device.offeredHere.filter { !here.contains($0.id) }
    }

    private var pending: Source? {
        device.local.flatMap { $0.notDownloaded == true ? $0 : nil }
    }

    private func download(_ model: Provider.Model) async {
        do {
            try await device.use(provider: "local", model: model.id, key: "")
            failure = nil
        } catch {
            failure = error.said
        }
    }

    // Stopping a model while it downloads cancels the download.
    private func cancel() async {
        do {
            try await device.runModel(start: false)
            failure = nil
        } catch {
            failure = error.said
        }
    }
}

// A model to download, what it's good for and its size; while source
// downloads it, how far along it is, or why it failed.
private struct DownloadRow: View {
    let device: Device
    let model: Provider.Model
    let source: Source?
    let download: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: Look.Space.m) {
            Image("chip")
                .foregroundStyle(Look.quiet)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.name)
                if downloading {
                    ProgressView(value: Double(source?.downloaded ?? 0), total: 100)
                    Text(Words.Model.downloadingShort(String(source?.downloaded ?? 0)))
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                } else if source?.state == "failed", let why = source?.why {
                    Text(Word.say(why))
                        .font(.look(.caption))
                        .foregroundStyle(Look.fail)
                } else {
                    Text(device.withSize(model.id, model.about ?? ""))
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                }
            }
            Spacer(minLength: Look.Space.s)
            Button(action: downloading ? cancel : download) {
                Image(downloading ? "close" : "download")
                    .foregroundStyle(downloading ? Look.quiet : Look.link)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(downloading ? Words.Common.cancel : Words.Model.downloadNamed(model.name))
        }
        .frame(minHeight: 44)
    }

    private var downloading: Bool {
        source?.state == "starting"
    }
}

// A cloud service's model and its API key, which Go keeps.
private struct KeyForm: View {
    let device: Device
    let picked: () -> Void
    @State private var providers: [Provider] = []
    @State private var provider: String?
    @State private var model: String?
    @State private var key = ""
    @State private var failure: String?

    var body: some View {
        Picker(Words.Model.provider, selection: $provider) {
            Text(Words.Common.choose).tag(String?.none)
            ForEach(providers) { Text($0.name).tag(Optional($0.id)) }
        }
        .onChange(of: provider) { model = chosen?.models.first?.id }
        .task { providers = await device.models().filter(\.needsKey) } // accounts have their own row
        if let models = chosen?.models {
            Picker(Words.Model.label, selection: $model) {
                ForEach(models) { Text($0.name).tag(Optional($0.id)) }
            }
            SecureField(Words.Model.key, text: $key, prompt: Text(keySaved ? Words.Model.keyEmptyKeeps : Words.Model.keyPaste))
            HStack {
                Spacer()
                Button(Words.Common.save) { Task { await save() } }
                    .buttonStyle(.primary)
                    .disabled(model == nil || (key.isEmpty && !keySaved))
            }
        }
        if let failure {
            Label(failure, image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    private var chosen: Provider? {
        providers.first { $0.id == provider }
    }

    // Go keeps a key for each provider listed as a cloud source, so an empty
    // field keeps it.
    private var keySaved: Bool {
        device.sources.contains { $0.kind == "cloud" && $0.provider == provider }
    }

    private func save() async {
        guard let provider, let model else { return }
        do {
            try await device.use(provider: provider, model: model, key: key)
            failure = nil
            key = ""
            picked()
        } catch {
            failure = error.said // Go's reason, such as a key that doesn't work
        }
    }
}
