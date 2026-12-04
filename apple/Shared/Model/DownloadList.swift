import SwiftUI

// The models xenon offers to run on this device that aren't here yet. One
// tap answers with it, which downloads and starts it; its row shows how far
// along it is, then it moves to Your models.
struct DownloadList: View {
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
                    Text(device.withSize(model.id, model.about?.said ?? ""))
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
