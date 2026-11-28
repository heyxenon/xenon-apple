#if os(macOS)
import SwiftUI

// A model to download and run on this Mac: one field that searches Hugging
// Face, or takes a model written out as a link or org/repo:QUANT; then a
// file of the chosen repo. Or a model file already here.
struct LocalForm: View {
    let device: Device
    let picked: () -> Void
    @State private var query = ""
    @State private var repos: [String] = []
    @State private var repo: String?
    @State private var quants: [String] = []
    @State private var quant = ""
    @State private var using = false
    @State private var failure: String?

    var body: some View {
        TextField(Words.Model.searchHf, text: $query, prompt: Text(Words.Model.searchHf))
            .labelsHidden()
            .onSubmit { Task { await search() } }
        ForEach(repos, id: \.self) { found in
            ChoiceRow(title: found, detail: nil, mark: found == repo ? .chosen : .none) {
                repo = found
                Task { await listQuants() }
            }
        }
        if !quants.isEmpty {
            Picker(Words.Model.quant, selection: $quant) {
                ForEach(quants, id: \.self) { Text(quantName($0)).tag($0) }
            }
        }
        if let source {
            HStack {
                Spacer()
                if using {
                    ProgressView()
                        .controlSize(.small)
                }
                Button(Words.Model.useLocal) { Task { await use(source) } }
                    .buttonStyle(.primary)
                    .disabled(using)
            }
        }
        if let failure = failure ?? device.modelFailed {
            Label(failure, image: "warning")
                .foregroundStyle(Look.fail)
        }
        AddFile(device: device, picked: picked)
    }

    // The model to use: the file chosen, or what was pasted.
    private var source: String? {
        if !quant.isEmpty {
            return quant
        }
        return written ? query.trimmingCharacters(in: .whitespaces) : nil
    }

    // A link or org/repo:QUANT, rather than words to search for.
    private var written: Bool {
        query.contains("://") || query.contains(":") && query.contains("/")
    }

    // "Q4_K_M" of "unsloth/Qwen3-8B-GGUF:Q4_K_M".
    private func quantName(_ source: String) -> String {
        source.split(separator: ":").last.map(String.init) ?? source
    }

    private func search() async {
        failure = nil
        repo = nil
        quants = []
        quant = ""
        guard !written else { return }
        do {
            repos = Array(try await device.searchModels(query).prefix(6))
        } catch {
            failure = Words.Model.searchFailed(error.said)
        }
    }

    private func listQuants() async {
        guard let repo else { return }
        failure = nil
        do {
            quants = try await device.quants(repo)
            quant = quants.first ?? ""
        } catch {
            failure = Words.Model.quantsFailed(error.said)
        }
    }

    // Go lists the model as loading while it downloads, so the form clears.
    private func use(_ source: String) async {
        failure = nil
        using = true
        do {
            try await device.use(provider: "local", model: source, key: "")
            query = ""
            repos = []
            repo = nil
            quants = []
            quant = ""
            picked()
        } catch {
            failure = error.said
        }
        using = false
    }
}

// A GGUF model file already on this device, and its mmproj file if it has
// one, picked together; Go copies them into its models.
private struct AddFile: View {
    let device: Device
    let picked: () -> Void
    @State private var choosing = false
    @State private var copying = false
    @State private var failure: String?

    var body: some View {
        Button(Words.Model.addFile) { choosing = true }
            .disabled(copying)
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.data], allowsMultipleSelection: true) { chosen in
                if case .success(let files) = chosen, !files.isEmpty {
                    Task { await add(files) }
                }
            }
        if copying {
            ProgressView(Words.Model.copying, value: device.adding)
        }
        if let failure {
            Label(failure, image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    private func add(_ files: [URL]) async {
        failure = nil
        copying = true
        do {
            try await device.addFile(files)
            picked()
        } catch {
            failure = error.said
        }
        copying = false
    }
}
#endif
