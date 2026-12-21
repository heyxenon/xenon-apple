import SwiftUI
import UserNotifications
import Valet
import Xenon

// Runs xenon here and keeps what the screens show.
@Observable
final class Device: NSObject, BindHostProtocol {
    struct Peer: Decodable, Identifiable {
        let name: String
        let os: String  // as Tailscale names it: "macOS", "iOS", "android", "windows"…
        let online: Bool
        let state: State
        var id: String { name }

        // A device's own label is known only while it's online.
        var shownName: String {
            state.label.isEmpty ? name : state.label
        }

        var icon: String {
            deviceIcon(os: os, kind: state.kind)
        }

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case os = "OS"
            case online = "Online"
            case state = "State"
        }
    }

    // The parts of a device's state this app reads; an offline peer's is
    // empty.
    struct State: Decodable {
        var label = ""  // what people call it, e.g. "Sam's iPhone"
        var kind = ""  // e.g. "phone" or "watch"
        var platform = ""
        var presses = false
        var buddyFor: [String]?  // null while it is no one's keyboard
        var controlledBy = ""  // the device pressing on it now, or ""
        var model = ""  // the model it answers with, or "" when it can't answer
        var doorbell = false  // it serves a doorbell that wakes an iPhone's paused xenon
    }

    // Who controls this device and what it controls, each through a Bluetooth
    // keyboard; a list is null while empty.
    struct ControlView: Decodable {
        var controlling: [Row]?
        var controlled: [Row]?
    }

    struct Row: Decodable, Identifiable {
        let device: String
        let online: Bool
        let busy: String  // the device controlling through this keyboard now, or ""
        var id: String { device }
    }

    var error: String?
    var link: URL?
    var name: String?
    var state = State()  // this device's own, as the others see it
    var peers: [Peer] = []
    var control = ControlView()
    var said: String?  // what the last step of controlling or sharing said
    var watchers: [String] = []  // the devices watching this screen now
    var controlled: String?  // the device this one presses on now
    var watched: String?  // the device whose screen shows here now
    var picturing = false  // the watched screen's first frame has come
    var pictureSize: CGSize?  // the watched screen's size in pixels, which changes as it turns
    var watchEnded: String?  // why watching ended, shown until the person closes the view
    var status: Word?  // what Go says about who answers: that nothing does, or that it's offline
    var welcomed: Bool  // first run is over
    var accounts: [Account] = []  // subscription accounts, signed in or not
    var sources: [Source] = []  // the ways this device can answer, as Go lists them
    var plugins: [Plugin] = [] {  // the programs xenon wrote to run here, as Go lists them
        didSet { watchPlaces() }
    }
    var pluginsTold = 0  // counts Go's "plugins" events, each a change on some device
    var requestedPage: Page?  // a page another window asks the main window to show
    var requestedDraft: String?  // text for a new chat's input, unsent, that a page asks the main window for
    var question: Question?  // what Go asks the person now, answered yes or Cancel

    // Who answers, kept for the next launch: this device's own model, if any,
    // and the device it thinks on, if any.
    var provider = UserDefaults.standard.string(forKey: "provider") {
        didSet { UserDefaults.standard.set(provider, forKey: "provider") }
    }
    var model = UserDefaults.standard.string(forKey: "model") {
        didSet { UserDefaults.standard.set(model, forKey: "model") }
    }
    var thinkOn = UserDefaults.standard.string(forKey: "thinkOn") {
        didSet { UserDefaults.standard.set(thinkOn, forKey: "thinkOn") }
    }

    let chats = Chats()
    let gate = Gate()
    let voice = Voice()
    @ObservationIgnored weak var player: Player?  // the remote's, for frame to feed
    @ObservationIgnored private(set) var xenon: BindXenon?
    @ObservationIgnored private var runningTools: [String: Task<Void, Never>] = [:]  // the tool calls under way, by id
    // one per plugin notice on screen, changed on the main actor
    @ObservationIgnored var noticeCategories: Set<UNNotificationCategory> = []
    @ObservationIgnored private var answering: CheckedContinuation<Bool, Never>?  // the "ask" call waiting for question's answer
    var knownModels: [Provider] = []  // read once from "models"
    private let pressing = DispatchQueue(label: "xenon-press")
    @ObservationIgnored @MainActor private lazy var signInPage = SignInPage()
    #if os(macOS)
        #if !STORE
            private let presser = Presser()
            private let bell = Bell()
            private let keyboard = Keyboard()
        #endif
        @ObservationIgnored var sharing: Sharing?
        @ObservationIgnored var encoding = false  // while Go asks for frames
    #else
        let broadcast = Broadcast()
        @ObservationIgnored private(set) lazy var doorbell = Doorbell()
    #endif

    // What people call device, as its row shows it: its label, else its name.
    func shownName(of device: String) -> String {
        peers.first { $0.name == device }?.shownName ?? device
    }

    // Go's folder, named after the app, so a test build keeps its own network
    // and chats apart from the real one's on the same Mac.
    static let folder = URL.applicationSupportDirectory.appending(
        path: Bundle.main.object(forInfoDictionaryKey: "CFBundleExecutable") as! String)

    // Chats and the network state stay on this phone: made here, so they are
    // marked before Go writes into the folder, and the mark covers what is in it.
    // Not on the Mac: it has no iCloud backup, and Time Machine is the person's own disk.
    private func keepOutOfBackups() {
        #if os(iOS)
            var folder = Device.folder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var excluded = URLResourceValues()
            excluded.isExcludedFromBackup = true
            try? folder.setResourceValues(excluded)
        #endif
    }

    // Where files sent here arrive, outside Go's folder, which leaving the
    // network deletes: Downloads on the Mac, as AirDrop, and on the iPhone
    // xenon's own folder, which the Files app shows.
    #if os(macOS)
        static let received = URL.downloadsDirectory
    #else
        static let received = URL.documentsDirectory
    #endif

    // A device that already thinks finished first run before it existed.
    override init() {
        welcomed = UserDefaults.standard.bool(forKey: "welcomed") || UserDefaults.standard.string(forKey: "provider") != nil
        super.init()
        voice.chats = chats
        UNUserNotificationCenter.current().delegate = self
        #if os(macOS)
            NotificationCenter.default.addObserver(
                self, selector: #selector(activated), name: NSApplication.didBecomeActiveNotification, object: nil)
            NotificationCenter.default.addObserver(
                self, selector: #selector(quitting), name: NSApplication.willTerminateNotification, object: nil)
        #else
            broadcast.start(
                sent: { [weak self] in self?.xenon?.shareFrame($0, micros: $1) },
                ended: { [weak self] in self?.stopShowing() })  // the watchers would otherwise keep a frozen picture
            broadcast.offering = { [weak self] in self?.offering($0) }
            NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) {
                [weak self] _ in
                self?.tellFront(true)
            }
            NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) {
                [weak self] _ in
                self?.tellFront(false)
            }
            // A keyboard whose rings go unheard tells the person why.
            doorbell.told = { [weak self] in self?.tell(["listens": $0, "noBluetooth": Doorbell.denied]) }
            if Doorbell.allowed {
                doorbell.start()  // at launch, as iOS relaunches xenon for a ring after ending it
            }
        #endif
        listen()
        start()
    }

    private func start() {
        keepOutOfBackups()
        var settings: [String: Any] = [
            "dir": Device.folder.appending(path: "network").path,
            "files": Device.received.path,
            "hostname": hostname,
            "label": label,
            "kind": thisDeviceKind,
            "platform": platform,
            "zone": TimeZone.current.identifier,
            "tools": Tools.names,
            "hears": hears,
            "noticeReply": true,  // a notice here can have a reply box
            "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            "language": Locale.preferredLanguages.first ?? "",
            // TestFlight and other builds have "sandboxReceipt"
            "source": Bundle.main.appStoreReceiptURL?.lastPathComponent == "receipt" ? "store" : "direct",
        ]
        settings["model"] = who(thinkOn: thinkOn)
        // Hearing's libraries, and on the Mac llama-server for local models.
        settings["libs"] = Bundle.main.privateFrameworksPath
        #if os(macOS)
            #if !STORE  // the store build leaves out the keyboard, which needs a private IOBluetooth call
                settings["doorbell"] = true  // it serves one for an iPhone's xenon (Bell)
                settings["buddy"] = true  // an iPhone's Bluetooth keyboard and mouse (Keyboard)
            #endif
            settings["touch"] = false  // a keyboard and mouse, not a touchscreen
        #else
            settings["listens"] = doorbell.listens  // it listens for doorbells, which wake its paused xenon
            settings["noBluetooth"] = Doorbell.denied
        #endif
        var failed: NSError?
        let json = try! JSONSerialization.data(withJSONObject: settings)
        guard let xenon = BindNew(String(decoding: json, as: UTF8.self), self, &failed) else {
            error = failed?.said
            return
        }
        announce(xenon)
        self.xenon = xenon
        chats.xenon = xenon
        voice.xenon = xenon
        powerChanged()
        Task { await loadPlugins() }  // the places to watch
        Thread {
            do {
                try xenon.start()
            } catch {
                DispatchQueue.main.async { self.error = error.said }
            }
        }.start()
    }

    // Stops xenon off the main thread, since stopping waits for the Mac's
    // Bluetooth, which runs on it.
    func restart() {
        error = nil
        link = nil
        name = nil
        controlled = nil
        watched = nil
        stopSharing()
        Thread { [xenon] in
            xenon?.stop()
            DispatchQueue.main.async { self.start() }
        }.start()
    }

    // The network's sign-in, in xenon's own sheet rather than the browser, so
    // xenon is in front once it's done; joining closes it.
    @MainActor
    func join(_ link: URL, closed: @escaping () -> Void) {
        signInPage.open(link, cancelled: closed)
    }

    func welcome() {
        welcomed = true
        UserDefaults.standard.set(true, forKey: "welcomed")
    }

    // Leaves for good, as the chats README describes; Go then says
    // "removed", which starts afresh to sign in.
    @MainActor
    func leave(anyway: Bool) async throws {
        guard let xenon else { return }
        let args = anyway ? #"{"anyway":true}"# : "{}"
        _ = try await Task.detached { try xenon.call("leave", args: args) }.value
    }

    // Deletes the network for good: every device of it and the person's
    // account. Go then says "removed", which starts afresh to sign in.
    @MainActor
    func deleteAccount() async throws {
        try await xenon?.runInBackground("network.delete")
    }

    // Takes another device off the network for good, such as a lost phone.
    func remove(_ peer: Peer) {
        call("devices.remove", ["device": peer.name])
    }

    // A Mac presses on itself once Accessibility is on; an iPhone can't.

    private func announce(_ xenon: BindXenon) {
        #if os(macOS) && !STORE
            xenon.setPresses(AXIsProcessTrusted())
        #endif
    }

    #if os(macOS)
        // macOS sends no notice when Accessibility changes, so this checks again
        // on activation.
        @objc private func activated() {
            #if !STORE
                xenon?.setPresses(AXIsProcessTrusted())
            #endif
        }

        // Stops xenon before the app quits, so a model's llama-server, a program
        // of its own, doesn't run on without it. Stopping waits for Bluetooth on
        // the main thread, so it runs off it, for at most a few seconds.
        @objc private func quitting() {
            let stopped = DispatchSemaphore(value: 0)
            Thread { [xenon] in
                xenon?.stop()
                stopped.signal()
            }.start()
            _ = stopped.wait(timeout: .now() + 3)
        }
    #endif

    // A Mac is an iPhone's Bluetooth keyboard, with a doorbell for the
    // iPhone's xenon beside it; an iPhone is neither.
    func radio(_ op: String?) throws {
        #if os(macOS) && !STORE
            let op = try JSONDecoder().decode(RadioOp.self, from: Data((op ?? "").utf8))
            let device = op.device ?? ""
            switch op.action {
            case "show":
                bell.serve()
                keyboard.show(op.descriptor ?? Data())
            case "ring":
                try bell.ring(op.bell ?? "", answer: op.answer ?? "", device: device)
            case "know":
                try bell.ring(op.bell ?? "", answer: op.answer ?? "", device: device)
                try keyboard.know(device)
            case "link":
                try keyboard.link(device, op.descriptor ?? Data())
            case "send":
                try keyboard.send(op.reports ?? [], to: device)
            case "unlink":
                keyboard.unlink(device)
            default:
                throw ToolError(word: "bluetooth.cant_be_keyboard")
            }
        #else
            throw ToolError("This device can't be a Bluetooth keyboard.")
        #endif
    }

    func press(_ input: String?) throws {
        #if os(macOS) && !STORE
            try presser.press(Data((input ?? "").utf8))
        #elseif os(macOS)
            throw ToolError("The store build never presses on this Mac.")
        #else
            throw ToolError("An iPhone can't press on itself.")
        #endif
    }

    // Go's Host.OpenURL: closing the sheet early cancels the sign-in, and the
    // "account" event closes it.
    func openURL(_ url: String?) throws {
        guard let url = url.flatMap(URL.init(string:)) else {
            throw ToolError("That isn't a web address.")
        }
        Task { @MainActor in
            signInPage.open(url) { self.call("account.cancel", [String: String]()) }
        }
    }

    // Go's Host.Secret and Host.SetSecret, kept in the keychain; gomobile bridges
    // Secret's error as a pointer, not as throwing.
    func secret(_ name: String?, error: NSErrorPointer) -> String {
        do {
            return try keys.string(forKey: name ?? "")
        } catch KeychainError.itemNotFound {
            return ""
        } catch let failure {
            error?.pointee = failure as NSError
            return ""
        }
    }

    // An empty secret forgets the one kept, as Go does to forget a key.
    func setSecret(_ name: String?, secret: String?) throws {
        guard let secret, !secret.isEmpty else {
            return try keys.removeObject(forKey: name ?? "")
        }
        try keys.setString(secret, forKey: name ?? "")
    }

    // Runs off the main thread, as radio needs, and puts why it failed in
    // said.
    func call(_ name: String, _ args: some Encodable, done: @escaping (Bool) -> Void = { _ in }) {
        said = nil
        let body = String(data: try! JSONEncoder().encode(args), encoding: .utf8)
        Thread { [xenon] in
            var failed: NSError?
            _ = xenon?.call(name, args: body, error: &failed)
            DispatchQueue.main.async {
                if let failed { self.said = failed.said }
                done(failed == nil)
            }
        }.start()
    }

    // One background queue keeps a mouse's many inputs in order; a failed one
    // is dropped.
    func send(_ input: [String: Any]) {
        guard let controlled else { return }
        let args = try! JSONSerialization.data(withJSONObject: input.merging(["target": controlled]) { $1 })
        pressing.async { [xenon] in _ = xenon?.call("press", args: String(data: args, encoding: .utf8), error: nil) }
    }

    // Feeds the remote's picture while it watches device.
    func frame(_ device: String?, frame: Data?) {
        DispatchQueue.main.async { [self] in
            guard device == watched, let frame else { return }
            player?.play(frame)
            if !picturing {
                picturing = true
            }
            if let size = player?.size, size != pictureSize {
                pictureSize = size
            }
        }
    }

    // Go's Host.Speech and Host.Played: the natural voice's sound, and how
    // far the person heard what xenon said since the last hush, in both
    // voices.
    func speech(_ pcm: Data?) {
        if let pcm { voice.sound.play(pcm) }
    }

    func played() -> Int64 {
        voice.sound.played()
    }

    #if os(iOS)
        // Runs llama-server for Go's "serve_model" {"args":[…]}, its flags
        // without its name, and tells Go "model_ended" {"why":…} once it returns.
        private func serveModel(_ body: Data) {
            guard let flags = (try? JSONDecoder().decode([String: [String]].self, from: body))?["args"] else { return }
            ModelServer.serve(flags) { [xenon] why in
                let ended = try! JSONEncoder().encode(["why": why])
                _ = try? xenon?.call("model_ended", args: String(decoding: ended, as: UTF8.self))
            }
        }
    #endif

    // Go also asks "granted", "ask" and "notify" this way, though they aren't tools.
    // Cancelling the call's task stops it.
    private func runTool(_ body: Data) {
        guard let call = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let id = call["id"] as? String, let name = call["name"] as? String
        else { return }
        runningTools[id] = Task { @MainActor in
            defer { runningTools[id] = nil }
            var answer: [String: Any] = ["id": id]
            do {
                if name == "granted" {
                    answer["result"] = try gate.granted((call["arguments"] as? [String: Any])?["accesses"] as? [String] ?? [])
                } else if name == "ask" {
                    answer["result"] = try await ask(body)
                } else if name == "notify" {
                    let notice = try JSONDecoder().decode(NotifyCall.self, from: body).arguments
                    answer["result"] = ["posted": await show(notice)]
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

    // Go's "ask" {"question","yes"}, answered {"yes":…}; cancelling the call
    // takes the question away.
    @MainActor
    private func ask(_ body: Data) async throws -> [String: Any] {
        let asked = try JSONDecoder().decode(AskCall.self, from: body).arguments
        let id = asked.id
        let yes = await withTaskCancellationHandler {
            await withCheckedContinuation { waiting in
                if let before = question {
                    answer(false, to: before.id)  // one question at a time
                }
                answering = waiting
                question = asked
                if !inFront {
                    Task { await gate.notify(asked.question.said, as: "question") }
                }
            }
        } onCancel: {
            Task { @MainActor in self.answer(false, to: id) }
        }
        return ["yes": yes]
    }

    // The person's answer to the card; Allow also opens the OS's own prompt or pane.
    @MainActor
    func answerNeed(_ allow: Bool) {
        guard let card = gate.card else { return }
        Task { try? await xenon?.runInBackground("need.answer", NeedAnswer(id: card.id, allow: allow)) }
        if allow {
            Task { await card.access.ask() }
        }
    }

    // A late answer to a question already gone leaves the newer one be.
    func answer(_ yes: Bool, to id: UUID) {
        guard question?.id == id else { return }
        answering?.resume(returning: yes)
        answering = nil
        question = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["question"])
    }

    func event(_ topic: String?, body: String?) {
        let body = Data((body ?? "").utf8)
        // What xenon says keeps Go's order: its sound comes on Go's thread, so these do too.
        switch topic {
        case "speak":
            return voice.sound.say((try? JSONDecoder().decode([String: String].self, from: body))?["text"] ?? "")
        case "hush":
            return voice.sound.hush()
        default:
            break
        }
        DispatchQueue.main.async { [self] in
            switch topic {
            case "link":
                link = (try? JSONDecoder().decode([String: String].self, from: body))?["link"].flatMap(URL.init(string:))
            case "up":
                Task { @MainActor in signInPage.close() }  // the network's sign-in is done
                link = nil
                let up = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
                name = up?["Name"] as? String
                chats.thisDevice = name ?? ""
                chats.account = (up?["Account"] as? [String: Any])?["Email"] as? String ?? ""
                voice.joined()
                #if os(iOS)
                    // Bluetooth may have changed before the network was up to hear it.
                    tell(["listens": doorbell.listens, "noBluetooth": Doorbell.denied])
                #endif
            case "peers":
                peers = (try? JSONDecoder().decode([Peer].self, from: body)) ?? []
                #if os(iOS)
                    if peers.contains(where: \.state.doorbell) {
                        doorbell.start()  // the network's doorbells can wake xenon from now on
                    }
                #endif
            case "sources":
                sources = (try? JSONDecoder().decode([Source].self, from: body)) ?? sources
            case "plugins":
                plugins = (try? JSONDecoder().decode([Plugin].self, from: body)) ?? plugins
                pluginsTold += 1
            case "status":  // {} while all is well
                status = try? JSONDecoder().decode(Word.self, from: body)
            case "state":
                state = (try? JSONDecoder().decode(State.self, from: body)) ?? State()
            case "control":
                let before = control
                control = (try? JSONDecoder().decode(ControlView.self, from: body)) ?? ControlView()
                #if os(iOS)
                    Task { @MainActor in showTyping(was: before) }
                #endif
            case "watchOpened":  // Go watches it already
                if let opened = try? JSONDecoder().decode(WatchOpened.self, from: body) { open(opened.device, control: opened.control) }
            case "watchers":
                watchers = (try? JSONDecoder().decode([String: [String]].self, from: body))?["devices"] ?? []
            case "released":  // with why when control never started, e.g. the person there said no
                let released = try? JSONDecoder().decode([String: String].self, from: body)
                if let target = released?["target"], controlled == target {
                    controlled = nil  // a watched screen stays, watch-only
                    said = released?["why"].map(Word.say) ?? Words.Control.ended
                }
            case "unwatched":
                let ended = try? JSONDecoder().decode([String: String].self, from: body)
                if let device = watched, device == ended?["device"] {
                    // A watch that ends before its first frame failed, and said why;
                    // a later note, such as about control, isn't why it ended.
                    let failed = picturing ? nil : said
                    watchEnded = failed ?? ended?["error"].map(Word.say) ?? Words.Watching.ended(shownName(of: device))
                    watched = nil
                }
            case "encode":
                if let asked = try? JSONDecoder().decode(Encode.self, from: body) { encode(asked) }
            case "keyframe":
                keyFrame()
            case "removed":
                restart()  // signs in again
            case "account":
                Task { @MainActor in signInPage.close() }
                if let account = try? JSONDecoder().decode(Account.self, from: body) {
                    accounts.removeAll { $0.provider == account.provider }
                    accounts.append(account)
                }
            case "chats", "history", "step", "turn", "queue":
                chats.onEvent(topic ?? "", body)
            case "hearing", "heard", "woke", "talk", "speaking", "owner", "taught", "not_owner":
                voice.onEvent(topic ?? "", body)
            #if os(iOS)
                case "serve_model":
                    serveModel(body)
                case "stop_model_server":
                    if let port = (try? JSONDecoder().decode([String: Int].self, from: body))?["port"] {
                        ModelServer.stop(port: port)
                    }
            #endif
            case "need":
                Task { @MainActor in gate.need(body) }
            case "tool":
                runTool(body)
            case "cancel_tool":  // nothing waits for the call's result any more, as when its turn was stopped
                if let id = (try? JSONDecoder().decode([String: String].self, from: body))?["id"] { runningTools[id]?.cancel() }
            default:
                break
            }
        }
    }
}

struct Question: Decodable, Identifiable {
    let question: Word
    let yes: Word
    let id = UUID()

    private enum CodingKeys: String, CodingKey {
        case question, yes
    }
}

private struct NeedAnswer: Encodable {
    let id: String
    let allow: Bool
}

private struct AskCall: Decodable {
    let arguments: Question
}

private struct NotifyCall: Decodable {
    let arguments: Notice
}

private struct WatchOpened: Decodable {
    let device: String
    let control: Bool
}

#if os(macOS)
    private let hostname = (Host.current().localizedName ?? "mac").lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
        .replacingOccurrences(of: " ", with: "-")
    private let label = Host.current().localizedName ?? "Mac"
    let thisDeviceKind = "laptop"
    private let platform = "macos"
#else
    private let onIpad = UIDevice.current.userInterfaceIdiom == .pad
    private let hostname = onIpad ? "ipad" : "iphone"
    private let label = UIDevice.current.name
    let thisDeviceKind = onIpad ? "tablet" : "phone"
    private let platform = "ios"
#endif

// API keys, in the Keychain.
let keys = Valet.valet(with: Identifier(nonEmpty: "xenon")!, accessibility: .afterFirstUnlock)
