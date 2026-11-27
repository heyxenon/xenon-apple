import SwiftUI
import Valet
import Xenon
#if os(macOS)
import ServiceManagement
#endif

@main
struct XenonApp: App {
    @State private var device = Device()
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    #endif

    #if os(macOS)
    // On the Mac, xenon keeps running in the menu bar after its window closes.
    var body: some Scene {
        // A Window, so Open brings back the one window; openWindow makes a
        // new one each time for a WindowGroup.
        Window("xenon", id: "xenon") {
            MainView(device: device)
                .task { await askToOpenAtLogin() }
        }
        // The remote opens from Control or Watch only: not at launch, and
        // not from the Window menu with nothing to show.
        Window("Remote", id: "remote") {
            Remote(device: device)
        }
        .restorationBehavior(.disabled)
        .commandsRemoved()
        MenuBarExtra {
            MenuBarItems(device: device)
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
    if await allowed("Open xenon when you log in, so your other devices can reach this Mac?") {
        do {
            try SMAppService.mainApp.register()
        } catch {
            return
        }
    }
    UserDefaults.standard.set(true, forKey: "askedToOpenAtLogin")
}

// Delegate keeps xenon running once its window closes, so the other devices
// can still reach this Mac; an app whose main scene is a Window quits with it.
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

// MenuBarItems is xenon's menu in the menu bar, there also while its window
// is closed.
struct MenuBarItems: View {
    let device: Device
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let error = device.error {
            Text("Couldn't join: \(error)")
        } else if let name = device.name {
            Text("On the network as \(name)")
        } else {
            Text("Joining…")
        }
        Button("Open xenon") {
            openWindow(id: "xenon")
            NSApp.activate()
        }
        Button("Quit xenon") {
            NSApp.terminate(nil)
        }
    }
}
#endif

struct MainView: View {
    let device: Device
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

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
                    HStack {
                        Text(peer.online ? "\(peer.name) · online" : "\(peer.name) · offline")
                        Actions(device: device, peer: peer)
                    }
                }
                Pairings(device: device)
                #if os(macOS)
                if !device.state.presses {
                    HStack {
                        Text("Let your other devices press on this Mac")
                        Button("Turn on") {
                            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
                        }
                    }
                }
                Toggle("Share this screen", isOn: Binding(get: { device.state.sharing }, set: device.share))
                #endif
                if let said = device.said {
                    Text(said)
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
        #if os(macOS)
        .onChange(of: device.remote) { if $1 != nil { openWindow(id: "remote") } }
        #else
        .sheet(isPresented: Binding(get: { device.remote != nil }, set: { _ in device.close() })) {
            Remote(device: device)
        }
        #endif
    }
}

// Device runs xenon on this device and keeps what the screen shows.
@Observable
final class Device: NSObject, BindHostProtocol {
    struct Peer: Decodable, Identifiable {
        let name: String
        let online: Bool
        let state: State
        var id: String { name }

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case online = "Online"
            case state = "State"
        }
    }

    // State is what a device tells the others about itself, the parts this
    // app reads. An offline peer's is empty.
    struct State: Decodable {
        var platform = ""
        var presses = false
        var buddy = false
        var buddyFor: [String]? // null while it is no one's keyboard
        var sharing: Bool { false } // Go doesn't send it: any device can be watched
    }

    // ControlView is who controls this device and what it controls, each
    // through a pairing. A list is null while it has no rows.
    struct ControlView: Decodable {
        var controlling: [Row]?
        var controlled: [Row]?
        var hint = ""
    }

    struct Row: Decodable, Identifiable {
        let device: String
        let online: Bool
        let paired: Bool
        let busy: String // the device controlling through this pairing now, or ""
        var id: String { device }
    }

    var error: String?
    var link: URL?
    var name: String?
    var state = State() // this device's own, as the others see it
    var peers: [Peer] = []
    var control = ControlView()
    var said: String?
    var controlled: String? // the device this one presses on now
    var watched: String? // the device whose screen shows here now
    var choosing = false
    let chat = Chat()
    let gate = Gate()
    @ObservationIgnored weak var player: Player? // the remote's, for frame to feed
    @ObservationIgnored private var xenon: BindXenon?
    private let pressing = DispatchQueue(label: "xenon-press")
    @ObservationIgnored @MainActor private lazy var signInPage = SignInPage()
    #if os(macOS)
    @ObservationIgnored @MainActor private lazy var bluetooth = Radio()
    private let presser = Presser()
    @ObservationIgnored private var sharing: Sharing?
    #endif

    override init() {
        super.init()
        #if os(macOS)
        NotificationCenter.default.addObserver(self, selector: #selector(activated), name: NSApplication.didBecomeActiveNotification, object: nil)
        #endif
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
        announce(xenon)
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

    // restart stops xenon and starts it again, letting go of what the old one
    // controlled, watched and shared. Stopping waits for the Mac's Bluetooth,
    // which runs on the main thread, so the old one stops off it.
    private func restart() {
        name = nil
        controlled = nil
        watched = nil
        #if os(macOS)
        sharing?.stop()
        sharing = nil
        #endif
        Thread { [xenon] in
            xenon?.stop()
            DispatchQueue.main.async { self.start() }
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
        restart()
    }

    // announce tells the other devices what this one can do for control: a Mac
    // can be a buddy, and press on itself once Accessibility is on; an iPhone,
    // iPad or watch can't.
    private func announce(_ xenon: BindXenon) {
        #if os(macOS)
        xenon.setBuddy(true)
        xenon.setPresses(AXIsProcessTrusted())
        #endif
    }

    #if os(macOS)
    // activated tells the others again whether this Mac can press on itself:
    // macOS sends no notice when Accessibility is turned on or off.
    @objc private func activated() {
        xenon?.setPresses(AXIsProcessTrusted())
    }

    // share starts or stops sharing this Mac's screen. Capture starts before
    // Go lets anyone watch, and the share ends when the capture does.
    func share(_ on: Bool) {
        if !on {
            sharing?.stop()
            sharing = nil
            call("share", ["on": false])
        } else if !CGRequestScreenCaptureAccess() {
            said = "Allow xenon in System Settings › Privacy & Security › Screen & System Audio Recording."
            call("share", ["on": false]) // so a device waiting to watch hears no
        } else {
            Task { @MainActor [self] in
                do {
                    let started = try await Sharing(sent: { [xenon] in xenon?.shareFrame($0, micros: $1) }, stopped: { self.share(false) })
                    sharing?.stop()
                    sharing = started
                    call("share", ["on": true])
                } catch {
                    said = error.localizedDescription
                    call("share", ["on": false])
                }
            }
        }
    }
    #endif

    // radio is Go's Host.Radio. IOBluetooth wants the main thread, and Go's
    // thread waits for the answer, so no call may come from the main thread.
    func radio(_ op: String?) throws {
        #if os(macOS)
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var failed: Error?
        Task { @MainActor in
            do { try await bluetooth.run(Data((op ?? "").utf8)) } catch { failed = error }
            done.signal()
        }
        done.wait()
        if let failed { throw failed }
        #else
        throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: "An iPhone can't be a Bluetooth keyboard."])
        #endif
    }

    func press(_ input: String?) throws {
        #if os(macOS)
        try presser.press(Data((input ?? "").utf8))
        #else
        throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: "An iPhone can't press on itself."])
        #endif
    }

    // openURL is Go's Host.OpenURL: closing the sheet early cancels the sign-in, and the
    // "account" event closes it.
    func openURL(_ url: String?) throws {
        guard let url = url.flatMap(URL.init(string:)) else {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: Words.Account.notWebAddress])
        }
        Task { @MainActor in
            signInPage.open(url) { self.call("account.cancel", [String: String]()) }
        }
    }

    // secret and setSecret are Go's Host.Secret and Host.SetSecret, kept in the keychain.
    func secret(_ name: String?) throws -> String {
        do {
            return try keys.string(forKey: name ?? "")
        } catch KeychainError.itemNotFound {
            return ""
        }
    }

    func setSecret(_ name: String?, secret: String?) throws {
        try keys.setString(secret ?? "", forKey: name ?? "")
    }

    // call runs the Go call name off the main thread, as radio needs, then
    // says why it failed, if it did, and tells done whether it worked.
    func call(_ name: String, _ args: some Encodable, done: @escaping (Bool) -> Void = { _ in }) {
        said = nil
        let body = String(data: try! JSONEncoder().encode(args), encoding: .utf8)
        Thread { [xenon] in
            var failed: NSError?
            _ = xenon?.call(name, args: body, error: &failed)
            DispatchQueue.main.async {
                if let failed { self.said = failed.localizedDescription }
                done(failed == nil)
            }
        }.start()
    }

    // send presses input on the device this one controls, e.g. ["text": "hi"].
    // Inputs go in order from one background queue, as a mouse sends many a
    // second; a failed one is dropped, and control ending shows on its own.
    func send(_ input: [String: Any]) {
        guard let controlled else { return }
        let args = try! JSONSerialization.data(withJSONObject: input.merging(["target": controlled]) { $1 })
        pressing.async { [xenon] in _ = xenon?.call("press", args: String(data: args, encoding: .utf8), error: nil) }
    }

    // frame is Go's Host.Frame: it feeds the remote's picture, on the main
    // thread, while the remote watches device.
    func frame(_ device: String?, frame: Data?) {
        DispatchQueue.main.async { [self] in
            if device == watched, let frame { player?.play(frame) }
        }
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
        throw ToolError("This iPhone only lets xenon use its own folder.")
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
            case "state":
                state = (try? JSONDecoder().decode(State.self, from: body)) ?? State()
            case "control":
                control = (try? JSONDecoder().decode(ControlView.self, from: body)) ?? ControlView()
            case "released":
                if controlled == (try? JSONDecoder().decode([String: String].self, from: body))?["target"] {
                    controlled = nil
                    said = "Control ended"
                }
            case "unwatched":
                if watched == (try? JSONDecoder().decode([String: String].self, from: body))?["device"] {
                    said = said ?? watched.map { "\($0) stopped sharing its screen." } // a watch that failed already said why
                    watched = nil
                }
            #if os(macOS)
            case "asked": // a device wants to watch: shares once Screen Recording is allowed, else asks for it
                share(true)
            case "unshare":
                share(false)
            case "encode":
                sharing?.encode((try? JSONDecoder().decode([String: Bool].self, from: body))?["on"] == true)
            case "keyframe":
                sharing?.keyFrame()
            #endif
            case "removed":
                restart() // signs in again
            case "account":
                Task { @MainActor in signInPage.close() }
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
let model = "Mac"
#else
private let hostname = "iphone"
private let label = UIDevice.current.name
private let kind = "phone"
private let platform = "ios"
let model = "iPhone"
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
