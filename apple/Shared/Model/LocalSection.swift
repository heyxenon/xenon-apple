#if os(macOS)
import SwiftUI

// A model that runs on this Mac: a GGUF repo found on Hugging Face and one of
// its quantizations, or a source written out as org/repo:QUANT or a link.
struct LocalSection: View {
    let device: Device
    let picked: (() -> Void)?
    @State private var query = ""
    @State private var repos: [String] = []
    @State private var repo: String?
    @State private var quants: [String] = []
    @State private var source = ""
    @State private var using = false
    @State private var failure: String?

    var body: some View {
        Section {
            TextField(Words.Model.searchHf, text: $query)
                .onSubmit { Task { await search() } }
            if !repos.isEmpty {
                Picker(Words.Model.label, selection: $repo) {
                    Text(Words.Common.choose).tag(String?.none)
                    ForEach(repos, id: \.self) { Text($0).tag(Optional($0)) }
                }
                .onChange(of: repo) { Task { await listQuants() } }
            }
            if !quants.isEmpty {
                Picker(Words.Model.quant, selection: $source) {
                    ForEach(quants, id: \.self) { Text(quantName($0)).tag($0) }
                }
            }
            TextField(Words.Model.source, text: $source)
            Button(Words.Model.useLocal) { Task { await use() } }
                .buttonStyle(.primary)
                .disabled(source.isEmpty || using)
            if using || loading != nil {
                HStack(spacing: Look.Space.s) {
                    ProgressView()
                        .controlSize(.small)
                    if let loading {
                        Text(loading)
                    }
                }
                .foregroundStyle(Look.quiet)
            }
            if let failure = failure ?? device.modelFailed {
                Label(failure, image: "warning")
                    .foregroundStyle(Look.fail)
            }
        } header: {
            Text(Words.Model.onThisMac)
        }
    }

    // What Go says while the model downloads and loads.
    private var loading: String? {
        device.status?.word == "model.loading" ? device.status?.said : nil
    }

    // "Q4_K_M" of "unsloth/Qwen3-8B-GGUF:Q4_K_M".
    private func quantName(_ source: String) -> String {
        source.split(separator: ":").last.map(String.init) ?? source
    }

    private func search() async {
        failure = nil
        repo = nil
        quants = []
        do {
            repos = try await device.searchModels(query)
        } catch {
            failure = Words.Model.searchFailed(error.said)
        }
    }

    private func listQuants() async {
        guard let repo else { return }
        failure = nil
        do {
            quants = try await device.quants(repo)
            source = quants.first ?? ""
        } catch {
            failure = Words.Model.quantsFailed(error.said)
        }
    }

    private func use() async {
        failure = nil
        using = true
        do {
            try await device.use(provider: "local", model: source, key: "")
            picked?()
        } catch {
            failure = error.said
        }
        using = false
    }
}
#endif
