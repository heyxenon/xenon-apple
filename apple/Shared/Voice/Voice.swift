import AVFoundation
import SwiftUI
import Xenon

// Voice is talking with xenon on this device. Go hears and answers; this
// opens the mic while the wake word, talking or teaching is on, says what Go
// says through Sound, and holds what the screens show of it. On an iPhone
// "Hey xenon" listens only while xenon is open, and talking started there
// keeps going behind Home.
@Observable
final class Voice {
    private(set) var wake = UserDefaults.standard.bool(forKey: "wake")
    private(set) var onlyMine = UserDefaults.standard.object(forKey: "onlyMine") as? Bool ?? true
    private(set) var natural = UserDefaults.standard.bool(forKey: "natural")
    private(set) var talking = false
    private(set) var teaching = false
    private(set) var taught: String? // how teaching xenon the person's voice goes
    private(set) var words = "" // what the person is saying, as Go hears it
    private(set) var line: String? // how hearing gets ready, or why xenon can't hear
    @ObservationIgnored let sound = Sound()
    @ObservationIgnored weak var chats: Chats? // the chat on screen is the one talking and a wake talk in
    @ObservationIgnored var xenon: BindXenon? {
        didSet { sound.heard = { [xenon] in xenon?.hear($0) } }
    }
    @ObservationIgnored private var away = false
    #if os(macOS)
    @ObservationIgnored private var listening: NSObjectProtocol? // keeps App Nap from slowing the mic
    #else
    // "Talk to xenon", the App Shortcut, asks this way.
    static let talkAsked = Notification.Name("xenon.talk")
    #endif

    init() {
        // Each time the mic opens, Go starts the wake word over.
        sound.reopened = { [weak self] cantHear in
            DispatchQueue.main.async {
                if let cantHear { self?.line = cantHear }
                self?.tellHearing()
            }
        }
        #if os(iOS)
        let center = NotificationCenter.default
        center.addObserver(forName: Self.talkAsked, object: nil, queue: .main) { [weak self] _ in self?.talk(true) }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.away = true
            self?.listen()
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.away = false
            self?.listen()
        }
        #endif
    }

    // joined shows talking off for a new Go, which starts with it off, and
    // tells it the wake word as the person left it.
    func joined() {
        talked(false)
        tellHearing()
        listen()
    }

    // inChat tells Go the chat on screen changed, which a wake talks in now.
    func inChat() {
        if wake { tellHearing() }
    }

    func setWake(_ on: Bool) {
        wake = on
        UserDefaults.standard.set(on, forKey: "wake")
        tellHearing()
        listen()
    }

    func setOnlyMine(_ on: Bool) {
        onlyMine = on
        UserDefaults.standard.set(on, forKey: "onlyMine")
        tellHearing()
    }

    func setNatural(_ on: Bool) {
        natural = on
        UserDefaults.standard.set(on, forKey: "natural")
        tellHearing()
    }

    func talk(_ on: Bool) {
        call("talk", ["chat": chats?.open.id ?? "", "on": on], failed: teachFirst) { self.talked(on) }
    }

    // teach starts teaching xenon the person's voice over, or stops, then
    // saying after.
    func teach(_ on: Bool, after: String? = nil) {
        call("teach", ["on": on]) {
            self.teaching = on
            self.taught = on ? Words.Voice.teachSay : after
            self.listen()
        }
    }

    // tellHearing tells Go whether the wake word is on, the chat it talks
    // in, whether the mic cancels the echo of xenon's voice, whether
    // anyone's voice is answered, and whether xenon speaks in the natural
    // voice; each time, Go also starts the wake word over.
    private func tellHearing() {
        let args: [String: Any] = ["wake": wake, "chat": chats?.open.id ?? "", "cancelsEcho": sound.cancelsEcho, "anyone": !onlyMine, "natural": natural]
        call("hearing", args, failed: teachFirst) {}
    }

    // teachFirst shows why Go refused; with only the person's voice
    // answered, Go waits to wake or talk until it knows their voice, so the
    // wake switch or the mic button teaches it first.
    private func teachFirst(_ why: String) {
        if !why.contains("voice.teach_first") {
            line = Word.say(why)
        } else if !teaching {
            teach(true)
        }
    }

    // Go's voice events, on the main thread.
    func onEvent(_ topic: String, _ body: Data) {
        let json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        switch topic {
        case "hearing":
            switch json["state"] as? String {
            case "getting_ready": line = Words.Voice.gettingReady(String(json["percent"] as? Int ?? 0))
            case "failed": line = said(json["why"])
            default: line = nil
            }
        case "heard":
            words = json["words"] as? String ?? ""
        case "woke", "talk":
            if let why = json["why"] as? String { line = Word.say(why) } // the turn heard didn't go
            MainActor.assumeIsolated {
                if let chat = json["chat"] as? String, !chat.isEmpty, chat != chats?.open.id {
                    chats?.show(chat)
                }
                #if os(macOS)
                if topic == "woke" { AskPanel.show() }
                #endif
            }
            talked(topic == "woke" || json["on"] as? Bool == true)
        case "taught":
            let takes = json["takes"] as? Int ?? 0
            let of = json["of"] as? Int ?? 0
            if let why = json["why"] { line = said(why) } // the take wasn't kept
            if let read = said(json["read"]) {
                taught = Words.Voice.teachRead + "\n" + read
            } else if takes < of {
                taught = Words.Voice.teachAgain(String(takes), String(of))
            } else {
                teach(false, after: Words.Voice.taught)
                if wake { tellHearing() } // the wake word waited for the person's voice
            }
        default:
            break
        }
    }

    // talked shows talking on or off, whoever turned it.
    private func talked(_ on: Bool) {
        guard on != talking else { return }
        talking = on
        words = ""
        listen()
    }

    // listen opens the mic while the wake word, talking or teaching is on,
    // once the person allows it, and closes it after.
    private func listen() {
        #if os(iOS)
        let wanted = talking || ((wake || teaching) && !away)
        #else
        let wanted = wake || talking || teaching
        #endif
        guard wanted else { return hear(false) }
        Task { @MainActor in
            guard await AVAudioApplication.requestRecordPermission() else {
                line = Words.Voice.noMic
                if wake { setWake(false) }
                if talking { talk(false) }
                if teaching { teach(false) }
                return
            }
            hear(true)
        }
    }

    // hear opens or closes the mic; on a Mac it keeps xenon awake while open.
    private func hear(_ on: Bool) {
        sound.listen(on)
        #if os(macOS)
        if on, listening == nil {
            listening = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: Words.Voice.listeningForWake)
        } else if !on, let activity = listening {
            ProcessInfo.processInfo.endActivity(activity)
            listening = nil
        }
        #endif
    }

    // said says a word Go sent inside an event.
    private func said(_ word: Any?) -> String? {
        guard let word, let json = try? JSONSerialization.data(withJSONObject: word, options: .fragmentsAllowed) else { return nil }
        return Word.say(String(decoding: json, as: UTF8.self))
    }

    // call runs a Go call off the main thread, then done on it, or failed
    // with Go's why.
    private func call(_ name: String, _ args: [String: Any], failed: ((String) -> Void)? = nil, done: @escaping () -> Void) {
        let json = String(decoding: try! JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        Thread { [xenon] in
            var error: NSError?
            _ = xenon?.call(name, args: json, error: &error)
            DispatchQueue.main.async {
                guard let error else { return done() }
                if let failed { failed(error.localizedDescription) } else { self.line = error.said }
            }
        }.start()
    }
}

// The message box's mic: it talks with xenon in the chat, and stops.
struct MicButton: View {
    let voice: Voice

    var body: some View {
        Button {
            voice.talk(!voice.talking)
        } label: {
            Label(voice.talking ? Words.Voice.stopTalking : Words.Voice.talk, image: "mic")
        }
        .buttonStyle(.round)
    }
}

// Above the message box: what the person says as xenon hears it, or how
// hearing is.
struct HeardLine: View {
    let voice: Voice

    var body: some View {
        if let said = voice.line ?? (voice.words.isEmpty ? nil : voice.words) ?? (voice.talking ? Words.Voice.listening : nil) {
            Text(said)
                .font(.look(.callout))
                .foregroundStyle(Look.quiet)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

// The Model page's Voice: the wake word, teaching xenon the person's
// voice, and on the Mac the natural voice; the iPhone speaks in its own.
struct VoiceSection: View {
    let voice: Voice

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { voice.wake }, set: voice.setWake)) {
                Text(Words.Voice.wake)
                #if os(iOS)
                Text(voice.line ?? Words.Voice.wakeWhileOpen)
                #else
                if let line = voice.line { Text(line) }
                #endif
            }
            Toggle(Words.Voice.onlyMine, isOn: Binding(get: { voice.onlyMine }, set: voice.setOnlyMine))
            Toggle(isOn: Binding(get: { voice.teaching }, set: { voice.teach($0) })) {
                Text(Words.Voice.teach)
                if let taught = voice.taught { Text(taught) }
            }
            #if os(macOS)
            Toggle(Words.Voice.natural, isOn: Binding(get: { voice.natural }, set: voice.setNatural))
            #endif
        } header: {
            Text(Words.Voice.title)
        }
    }
}
