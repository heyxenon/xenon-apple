import SwiftUI
import Valet
import Xenon

// Runs xenon here and keeps what the screens show.
@Observable
final class Device: NSObject, BindHostProtocol {
    struct Peer: Decodable, Identifiable {
        let name: String
        let os: String // as Tailscale names it: "macOS", "iOS", "android", "windows"…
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
        var label = "" // what people call it, e.g. "Gokul's iPhone"
        var kind = "" // e.g. "phone" or "watch"
        var platform = ""
        var presses = false
        var buddy = false
        var buddyFor: [String]? // null while it is no one's keyboard
        var controlledBy = "" // the device pressing on it now, or ""
        var model = "" // the model it answers with, or "" when it can't answer
    }

    // A subscription account, such as ChatGPT, signed in or not.
    struct Account: Decodable {
        let provider: String
        let name: String
        let email: String?
        let problem: Word?
    }

    // Who controls this device and what it controls, each through a pairing;
    // a list is null while empty.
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
    var said: String? // what the last step of controlling or sharing said
    var watchers: [String] = [] // the devices watching this screen now
    var controlled: String? // the device this one presses on now
    var watched: String? // the device whose screen shows here now
    var picturing = false // the watched screen's first frame has come
    var watchEnded: String? // why watching ended, shown until the person closes the view
    var status: Word? // what Go says about who answers: that nothing does, or that it's offline
    var modelFailed: String? // why the last model loaded in the background isn't in place
    var welcomed: Bool // first run is over
    var accounts: [Account] = [] // subscription accounts, signed in or not
    var requestedPage: Page? // a page another window asks the main window to show
    let chats = Chats()
    let gate = Gate()
    @ObservationIgnored weak var player: Player? // the remote's, for frame to feed
    @ObservationIgnored private var xenon: BindXenon?
    private var knownModels: [Provider] = []
    private let pressing = DispatchQueue(label: "xenon-press")
    @ObservationIgnored @MainActor private lazy var signInPage = SignInPage()
    #if os(macOS)
    @ObservationIgnored @MainActor private lazy var bluetooth = Radio()
    private let presser = Presser()
    @ObservationIgnored private var sharing: Sharing?
    @ObservationIgnored private var encoding = false // while Go asks for frames
    #endif

    // A device that already thinks finished first run before it existed.
    override init() {
        welcomed = UserDefaults.standard.bool(forKey: "welcomed") || UserDefaults.standard.string(forKey: "provider") != nil
        super.init()
        chats.gate = gate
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
        settings["model"] = who(thinkOn: thinkOn)
        var failed: NSError?
        let json = try! JSONSerialization.data(withJSONObject: settings)
        guard let xenon = BindNew(String(decoding: json, as: UTF8.self), self, &failed) else {
            error = failed?.said
            return
        }
        announce(xenon)
        self.xenon = xenon
        chats.xenon = xenon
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
        #if os(macOS)
        sharing?.stop()
        sharing = nil
        #endif
        Thread { [xenon] in
            xenon?.stop()
            DispatchQueue.main.async { self.start() }
        }.start()
    }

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

    // The network's devices that answer, which this one can think on.
    var answerers: [Peer] {
        peers.filter { !$0.state.model.isEmpty }
    }

    // What New and the "model" call take; an account's model, such as ChatGPT's, has no key.
    private func who(thinkOn: String?) -> [String: String] {
        var who: [String: String] = [:]
        if let provider, let model {
            who = ["provider": provider, "name": model, "key": (try? keys.string(forKey: provider)) ?? ""]
        }
        who["thinkOn"] = thinkOn
        return who
    }

    // Read once, and again after an account signs in and adds its models.
    @MainActor
    func models() async -> [Provider] {
        if knownModels.isEmpty, let xenon, let read: [Provider] = try? await xenon.callInBackground("models", [:]) {
            knownModels = read
        }
        return knownModels
    }

    // Who answers, as the person knows it once the models are read, or nil when nothing does.
    var whoAnswers: String? {
        if let thinkOn {
            guard let peer = peers.first(where: { $0.name == thinkOn }), !peer.state.model.isEmpty else { return thinkOn }
            return Words.Model.saved(peer.shownName, modelName(peer.state.model))
        }
        guard let provider, let model else { return nil }
        let providerName = knownModels.first { $0.id == provider }?.name ?? provider
        if let email = account(provider)?.email {
            return Words.Model.savedAccount(providerName, email)
        }
        return Words.Model.saved(providerName, modelName(model))
    }

    // This device answers itself from now on, saved only once Go can use the
    // model; an empty key keeps the saved one, and a running turn ends with
    // the model it began with.
    @MainActor
    func use(provider: String, model: String, key: String) async throws {
        let key = key.isEmpty ? (try? keys.string(forKey: provider)) ?? "" : key
        try await xenon?.runInBackground("model", ["provider": provider, "name": model, "key": key])
        if !key.isEmpty {
            try keys.setString(key, forKey: provider)
        }
        self.provider = provider
        self.model = model
        thinkOn = nil
    }

    // The chats this device would answer go to the device named, which
    // answers them with its model; this device keeps its own for later.
    @MainActor
    func think(on device: String) async throws {
        try await xenon?.runInBackground("model", who(thinkOn: device))
        thinkOn = device
    }

    // Nothing can be sent until something answers.
    var needsModel: Bool {
        status?.word == "model.nothing_answers"
    }

    // GGUF repos on Hugging Face that match query, for a model on this device.
    @MainActor
    func searchModels(_ query: String) async throws -> [String] {
        guard let xenon else { return [] }
        let found: [String]? = try await xenon.callInBackground("search_models", ["query": query])
        return found ?? []
    }

    // A repo's models, one per quantization, e.g. "unsloth/Qwen3.5-0.8B-GGUF:Q4_0".
    @MainActor
    func quants(_ repo: String) async throws -> [String] {
        guard let xenon else { return [] }
        let found: [String]? = try await xenon.callInBackground("quants", ["repo": repo])
        return found ?? []
    }

    // A model's name as its provider lists it, or its ID when unknown.
    func modelName(_ id: String) -> String {
        knownModels.lazy.flatMap(\.models).first { $0.id == id }?.name ?? id
    }

    // Signs in to a subscription account in the browser, then thinks with the first of its models.
    @MainActor
    func useAccount(_ provider: String) async throws {
        guard let xenon else { return }
        let account: Account = try await xenon.callInBackground("account.signIn", ["provider": provider])
        if let problem = account.problem {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: problem.said])
        }
        knownModels = [] // the account's models join the list once it's signed in
        guard let first = await models().first(where: { $0.id == provider })?.models.first else {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: Words.Account.signInFailed(account.name)])
        }
        try await use(provider: provider, model: first.id, key: "")
    }

    func account(_ provider: String) -> Account? {
        accounts.first { $0.provider == provider }
    }

    @MainActor
    func loadAccounts() async {
        if let xenon, let read: [Account] = try? await xenon.callInBackground("accounts", [:]) {
            accounts = read
        }
    }

    // Signed out here even when the provider can't be reached, as the account event then says.
    @MainActor
    func signOut(of provider: String) async {
        try? await xenon?.runInBackground("account.signOut", ["provider": provider])
    }

    // The network's sign-in, in xenon's own sheet rather than the browser, so
    // xenon is in front once it's done; joining closes it.
    @MainActor
    func join(_ link: URL, closed: @escaping () -> Void) {
        signInPage.open(link, cancelled: closed)
    }

    // The sign-in under way fails, as when the person closes its page.
    @MainActor
    func cancelSignIn() async {
        try? await xenon?.runInBackground("account.cancel", [:])
    }

    func welcome() {
        welcomed = true
        UserDefaults.standard.set(true, forKey: "welcomed")
    }

    // Leaves for good, as the chats README describes, then starts afresh to
    // sign in.
    @MainActor
    func leave(anyway: Bool) async throws {
        guard let xenon else { return }
        let args = anyway ? #"{"anyway":true}"# : "{}"
        _ = try await Task.detached { try xenon.call("leave", args: args) }.value
        restart()
    }

    // A Mac can be a buddy, and press on itself once Accessibility is on; an
    // iPhone can't.
    private func announce(_ xenon: BindXenon) {
        #if os(macOS)
        xenon.setBuddy(true)
        xenon.setPresses(AXIsProcessTrusted())
        #endif
    }

    #if os(macOS)
    // macOS sends no notice when Accessibility changes, so this checks again
    // on activation.
    @objc private func activated() {
        xenon?.setPresses(AXIsProcessTrusted())
    }

    // Go's "encode": capture and encode while anyone watches, at the bitrate
    // and size that suit them all.
    private func encode(_ asked: Encode) {
        encoding = asked.on
        guard asked.on, let bitrate = asked.bitrate else {
            sharing?.stop()
            sharing = nil
            return
        }
        let longest = Sharing.longest(fitting: asked.size)
        if let sharing, sharing.longest == longest {
            sharing.retune(bitrate)
            return
        }
        Task { @MainActor [self] in
            do {
                let started = try await Sharing(longest: longest, bitrate: bitrate, sent: { [xenon] in xenon?.shareFrame($0, micros: $1) },
                                                stopped: { self.stopShowing() })
                guard encoding else { return started.stop() } // the watchers left while it started
                sharing?.stop()
                sharing = started
            } catch {
                said = error.localizedDescription
            }
        }
    }

    #endif

    // IOBluetooth wants the main thread, and Go's thread waits for the
    // answer.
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

    // Go's Host.OpenURL: closing the sheet early cancels the sign-in, and the
    // "account" event closes it.
    func openURL(_ url: String?) throws {
        guard let url = url.flatMap(URL.init(string:)) else {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: "That isn't a web address."])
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

    func setSecret(_ name: String?, secret: String?) throws {
        try keys.setString(secret ?? "", forKey: name ?? "")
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
        }
    }

    // Go also asks "allow" this way, though it isn't a tool.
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

    // Go's "allow" for "files", answered {} once allowed: macOS asks for each
    // protected folder itself, and an iPhone app has only its own folder.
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
                Task { @MainActor in signInPage.close() } // the network's sign-in is done
                link = nil
                name = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["Name"] as? String
                chats.thisDevice = name ?? ""
            case "peers":
                peers = (try? JSONDecoder().decode([Peer].self, from: body)) ?? []
            case "model": // a model loaded in the background is in place, or why it isn't
                modelFailed = (try? JSONDecoder().decode([String: String].self, from: body))?["error"].map(Word.say)
            case "status": // {} while all is well
                status = try? JSONDecoder().decode(Word.self, from: body)
            case "state":
                state = (try? JSONDecoder().decode(State.self, from: body)) ?? State()
            case "control":
                control = (try? JSONDecoder().decode(ControlView.self, from: body)) ?? ControlView()
            case "watchOpened": // Go watches it already
                if let opened = try? JSONDecoder().decode(WatchOpened.self, from: body) { open(opened.device, control: opened.control) }
            case "watchers":
                watchers = (try? JSONDecoder().decode([String: [String]].self, from: body))?["devices"] ?? []
            case "released": // with why when control never started, e.g. the person there said no
                let released = try? JSONDecoder().decode([String: String].self, from: body)
                if let target = released?["target"], controlled == target {
                    controlled = nil // a watched screen stays, watch-only
                    said = released?["why"].map(Word.say) ?? Words.Control.ended
                }
            case "unwatched":
                if let device = watched, device == (try? JSONDecoder().decode([String: String].self, from: body))?["device"] {
                    // A watch that failed has said why already.
                    watchEnded = said ?? Words.Watching.ended(device)
                    watched = nil
                }
            #if os(macOS)
            case "encode":
                if let asked = try? JSONDecoder().decode(Encode.self, from: body) { encode(asked) }
            case "keyframe":
                sharing?.keyFrame()
            #endif
            case "removed":
                restart() // signs in again
            case "account":
                Task { @MainActor in signInPage.close() }
                if let account = try? JSONDecoder().decode(Account.self, from: body) {
                    accounts.removeAll { $0.provider == account.provider }
                    accounts.append(account)
                }
            case "chats", "history", "step", "turn", "queue":
                chats.onEvent(topic ?? "", body)
            case "tool":
                runTool(body)
            default:
                break
            }
        }
    }
}

private struct WatchOpened: Decodable {
    let device: String
    let control: Bool
}

#if os(macOS)
private struct Encode: Decodable {
    let on: Bool
    let bitrate: Int? // bits a second, while on
    let size: Int? // the long side of the largest picture a watcher shows, when one said
}

#endif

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

// gomobile's error pointer doesn't import as throwing.
extension BindXenon {
    func call(_ name: String, args: String) throws -> String {
        var error: NSError?
        let result = call(name, args: args, error: &error)
        if let error {
            throw error
        }
        return result
    }

    // Some calls read a lot or reach another device, so they run off the main
    // thread.
    func callInBackground<Answer: Decodable>(_ name: String, _ args: [String: String]) async throws -> Answer {
        let json = String(decoding: try JSONEncoder().encode(args), as: UTF8.self)
        let answer = try await Task.detached { try self.call(name, args: json) }.value
        return try JSONDecoder().decode(Answer.self, from: Data(answer.utf8))
    }
}

// API keys, in the Keychain.
let keys = Valet.valet(with: Identifier(nonEmpty: "xenon")!, accessibility: .afterFirstUnlock)
