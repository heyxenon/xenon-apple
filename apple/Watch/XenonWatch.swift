import SwiftUI

@main
struct XenonWatch: App {
    @State private var device = Device()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Home(device: device)
                    .navigationDestination(for: Place.self) { place in
                        switch place {
                        case .devices: Devices(device: device)
                        case .ask: Ask(device: device)
                        }
                    }
            }
            .onChange(of: phase) { _, now in
                if now == .active { device.woke() }
            }
        }
    }
}

enum Place: Hashable {
    case devices, ask
}
