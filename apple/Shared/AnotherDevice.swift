import SwiftUI

// The network's devices that answer, to think on one of them.
struct AnotherDevice: View {
    let device: Device
    let picked: () -> Void
    @State private var failure: String?

    var body: some View {
        Group {
            rows
        }
        .task { _ = await device.models() } // for the models' names
    }

    @ViewBuilder private var rows: some View {
        ForEach(device.answerers) { peer in
            Button { use(peer.name) } label: {
                LabeledContent {
                    if device.thinkOn == peer.name {
                        Image("check")
                    }
                } label: {
                    Label {
                        Text(Words.Start.useAiOn(peer.shownName))
                        Text(device.modelName(peer.state.model))
                    } icon: {
                        Image(peer.icon)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        if device.answerers.isEmpty {
            Text(Words.Start.noneAnswers)
                .foregroundStyle(Look.quiet)
        }
        if let failure {
            Label(failure, image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    private func use(_ name: String) {
        Task {
            do {
                try await device.think(on: name)
                failure = nil
                picked()
            } catch {
                failure = error.said
            }
        }
    }
}
