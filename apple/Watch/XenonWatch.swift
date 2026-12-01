import SwiftUI

@main
struct XenonWatch: App {
    @State private var device = Device()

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
        }
    }
}

enum Place: Hashable {
    case devices, ask
}
