import SwiftUI

// The network's devices, to think on one that answers.
struct AnotherDevice: View {
    let device: Device
    let picked: () -> Void
    @State private var failure: String?

    var body: some View {
        ForEach(devices) { peer in
            let answers = !peer.state.model.isEmpty
            ChoiceRow(icon: peer.icon, online: peer.online, title: peer.shownName,
                      detail: !peer.online ? Words.Devices.statusOffline : answers ? device.modelName(peer.state.model) : Words.Model.none,
                      mark: device.thinkOn == peer.name ? .chosen : .none) { use(peer.name) }
                .disabled(!peer.online || !answers)
        }
        .task { _ = await device.models() } // for the models' names
        if devices.isEmpty {
            Text(Words.Devices.alone)
                .foregroundStyle(Look.quiet)
        }
        if let failure {
            Label(failure, image: "warning")
                .foregroundStyle(Look.fail)
        }
    }

    // Every device running xenon online, those that answer first, and the
    // one thought on even while it's offline.
    private var devices: [Device.Peer] {
        device.peers
            .filter { $0.online && !$0.state.platform.isEmpty || $0.name == device.thinkOn }
            .sorted { !$0.state.model.isEmpty && $1.state.model.isEmpty }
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
