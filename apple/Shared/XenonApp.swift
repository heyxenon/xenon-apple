import SwiftUI
import Xenon
#if os(macOS)
import ServiceManagement
#endif

@main
struct XenonApp: App {
    @State private var device = Device()

    #if os(macOS)
    // On the Mac, xenon keeps running in the menu bar after its window closes.
    var body: some Scene {
        Window("Xenon", id: "xenon") {
            MainView(device: device)
                .task { await askToOpenAtLogin() }
        }
        MenuBarExtra {
            MenuBarItems()
        } label: {
            MenuBarLabel()
        }
    }
    #else
    var body: some Scene {
        WindowGroup {
            MainView(device: device)
                .onOpenURL(perform: RunShortcut.returned)
        }
    }
    #endif
}

#if os(macOS)
// askToOpenAtLogin asks the person once whether xenon opens at login, so the
// Mac's tools stay reachable from their other devices. When registering
// fails, it asks again next launch.
@MainActor
private func askToOpenAtLogin() async {
    guard !UserDefaults.standard.bool(forKey: "askedToOpenAtLogin") else { return }
    if await allowed("Open Xenon when you log in, so your other devices can reach this Mac?") {
        do {
            try SMAppService.mainApp.register()
        } catch {
            return
        }
    }
    UserDefaults.standard.set(true, forKey: "askedToOpenAtLogin")
}

struct MenuBarItems: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Xenon") {
            openWindow(id: "xenon")
            NSApp.activate()
        }
        Button("Quit Xenon") {
            NSApp.terminate(nil)
        }
    }
}
#endif

struct MainView: View {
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
            if device.choosing {
                ModelPicker(providers: device.models(), onPicked: device.use)
            } else {
                ChatView(chat: device.chat, gate: device.gate) { device.choosing = true }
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
    var choosing = false
    let chat = Chat()
    let gate = Gate()
    @ObservationIgnored private var xenon: BindXenon?

    override init() {
        super.init()
        start()
    }

    private func start() {
        var settings: [String: Any] = [
            "dir": URL.applicationSupportDirectory.appending(path: "Xenon/network").path,
            "hostname": hostname,
            "label": label,
            "kind": kind,
            "platform": platform,
            "zone": TimeZone.current.identifier,
            "tools": Tools.names,
        ]
        let picked = UserDefaults.standard
        if let provider = picked.string(forKey: "provider"), let key = try? keys.string(forKey: provider) {
            settings["model"] = ["provider": provider, "name": picked.string(forKey: "model") ?? "", "key": key]
        } else {
            choosing = true
        }
        var failed: NSError?
        let json = try! JSONSerialization.data(withJSONObject: settings)
        guard let xenon = BindNew(String(decoding: json, as: UTF8.self), self, &failed) else {
            error = failed?.localizedDescription
            return
        }
        self.xenon = xenon
        chat.xenon = xenon
        Thread {
            do {
                try xenon.start()
            } catch {
                DispatchQueue.main.async { self.error = error.localizedDescription }
            }
        }.start()
    }

    func models() -> [Provider] {
        guard let json = try? xenon?.call("models", args: "{}") else { return [] }
        return (try? JSONDecoder().decode([Provider].self, from: Data(json.utf8))) ?? []
    }

    // use saves the picked model and restarts xenon, which reads it at startup.
    func use(provider: String, model: String, key: String) throws {
        try keys.setString(key, forKey: provider)
        UserDefaults.standard.set(provider, forKey: "provider")
        UserDefaults.standard.set(model, forKey: "model")
        choosing = false
        name = nil
        xenon?.stop()
        start()
    }

    // runTool answers a "tool" event with the tool's result or error. Go also
    // asks "allow" this way; it isn't a tool in the catalogue.
    private func runTool(_ body: Data) {
        guard let call = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let id = call["id"] as? String, let name = call["name"] as? String else { return }
        Task { @MainActor in
            var answer: [String: Any] = ["id": id]
            do {
                if name == "allow" {
                    answer["result"] = try allowFiles()
                } else {
                    answer["result"] = try await Tools.run(name, call["arguments"] as? [String: Any] ?? [:], gate: gate)
                }
            } catch {
                answer["error"] = error.localizedDescription
            }
            let json = try! JSONSerialization.data(withJSONObject: answer)
            _ = try? xenon?.call("result", args: String(decoding: json, as: UTF8.self))
        }
    }

    // allowFiles answers Go before it uses a file outside xenon's folder.
    // macOS asks the person for each protected folder by itself; an iPhone app
    // only has its own folder.
    private func allowFiles() throws -> [String: Any] {
        #if os(macOS)
        return [:]
        #else
        throw ToolError("This iPhone only lets Xenon use its own folder.")
        #endif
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
            case "step", "done":
                chat.onEvent(topic ?? "", body)
            case "tool":
                runTool(body)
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

// gomobile returns a non-optional string with an error pointer, which Swift
// doesn't import as throwing.
extension BindXenon {
    func call(_ name: String, args: String) throws -> String {
        var error: NSError?
        let result = call(name, args: args, error: &error)
        if let error {
            throw error
        }
        return result
    }
}
