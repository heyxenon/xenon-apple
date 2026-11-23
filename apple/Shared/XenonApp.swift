import SwiftUI
import Xenon

@main
struct XenonApp: App {
    @State private var device = Device()

    var body: some Scene {
        WindowGroup {
            Screen(device: device)
        }
    }
}

struct Screen: View {
    let device: Device

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = device.error {
                Text("Couldn't join: \(error)")
            } else if let link = device.link {
                Link("Sign in", destination: link)
                    .buttonStyle(.borderedProminent)
            } else if let name = device.name {
                Text("This is \(name)").font(.title2)
                ForEach(device.peers) { peer in
                    Text(peer.online ? "\(peer.name) · online" : "\(peer.name) · offline")
                }
            } else {
                Text("Joining…")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// Device runs xenon on this device and keeps what the screen shows.
@Observable
final class Device: NSObject, BindHostProtocol {
    struct Peer: Decodable, Identifiable {
        let name: String
        let online: Bool
        var id: String { name }

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case online = "Online"
        }
    }

    var error: String?
    var link: URL?
    var name: String?
    var peers: [Peer] = []
    @ObservationIgnored private var xenon: BindXenon?

    override init() {
        super.init()
        start()
    }

    private func start() {
        let settings: [String: String] = [
            "dir": URL.applicationSupportDirectory.appending(path: "Xenon/network").path,
            "hostname": hostname,
            "label": label,
            "kind": kind,
            "platform": platform,
        ]
        var failed: NSError?
        guard let xenon = BindNew(String(data: try! JSONEncoder().encode(settings), encoding: .utf8), self, &failed) else {
            error = failed?.localizedDescription
            return
        }
        announce(xenon)
        self.xenon = xenon
        Thread {
            do {
                try xenon.start()
            } catch {
                DispatchQueue.main.async { self.error = error.localizedDescription }
            }
        }.start()
    }

    // announce tells the other devices what this one can do for control: a Mac
    // can be a buddy; an iPhone, iPad or watch can't.
    private func announce(_ xenon: BindXenon) {
        #if os(macOS)
        xenon.setBuddy(true)
        #endif
    }

    func radio(_ op: String?) throws {
        throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: "This device can't be a keyboard yet."])
    }

    func press(_ input: String?) throws {
        throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: "This device can't press on itself yet."])
    }

    func event(_ topic: String?, body: String?) {
        let body = Data((body ?? "").utf8)
        DispatchQueue.main.async { [self] in
            switch topic {
            case "link":
                link = (try? JSONDecoder().decode([String: String].self, from: body))?["link"].flatMap(URL.init(string:))
            case "up":
                link = nil
                name = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["Name"] as? String
            case "peers":
                peers = (try? JSONDecoder().decode([Peer].self, from: body)) ?? []
            case "removed":
                name = nil
                xenon?.stop()
                start() // signs in again
            default:
                break
            }
        }
    }
}

#if os(macOS)
private let hostname = (Host.current().localizedName ?? "mac").lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }.replacingOccurrences(of: " ", with: "-")
private let label = Host.current().localizedName ?? "Mac"
private let kind = "laptop"
private let platform = "macos"
#else
private let hostname = "iphone"
private let label = UIDevice.current.name
private let kind = "phone"
private let platform = "ios"
#endif
