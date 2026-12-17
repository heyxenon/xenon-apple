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
    private(set) var speaking = false  // until the person heard all xenon said, as Go says
    private(set) var level: Float = 0  // how loud the mic is, 0 to 1, while open
    private(set) var teaching = false
    private(set) var taught = false  // xenon knows the person's voice, as Go says
    private(set) var lesson = Lesson()  // how far teaching xenon the person's voice is
    var showsTeaching = false {  // the teaching screen is up
        didSet { if !showsTeaching { forgetTeachFirst() } }
    }
    private(set) var words = ""  // what the person is saying, as Go hears it
    private(set) var notYou = false  // the last wake or turn wasn't the person's voice
    private(set) var line: String?  // how hearing gets ready, or why xenon can't hear
    private(set) var noNatural: String?  // why the natural voice doesn't speak
    @ObservationIgnored let sound = Sound()
    @ObservationIgnored weak var chats: Chats?  // the chat on screen is the one talking and a wake talk in
    @ObservationIgnored var xenon: BindXenon? {
        didSet { sound.heard = { [xenon] in xenon?.hear($0) } }
    }
    @ObservationIgnored private var away = false
    #if os(macOS)
        @ObservationIgnored private var listening: NSObjectProtocol?  // keeps App Nap from slowing the mic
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
        sound.loudness = { [weak self] level in DispatchQueue.main.async { self?.level = level } }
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
        keepWake(on)
        tellHearing(asked: on)
    }

    private func keepWake(_ on: Bool) {
        wake = on
        UserDefaults.standard.set(on, forKey: "wake")
        listen()
    }

    func setOnlyMine(_ on: Bool) {
        onlyMine = on
        UserDefaults.standard.set(on, forKey: "onlyMine")
        tellHearing(asked: on)
    }

    func setNatural(_ on: Bool) {
        natural = on
        noNatural = nil
        UserDefaults.standard.set(on, forKey: "natural")
        tellHearing()
    }

    // talk turns talking on or off. The mic opens first, and Go learns
    // whether it cancels the echo, which a device talked to needs to hear
    // the person over xenon's voice.
    func talk(_ on: Bool) {
        line = nil
        guard on else { return askTalk(false) }
        Task { @MainActor in
            guard await AVAudioApplication.requestRecordPermission() else {
                line = Words.Voice.noMic
                return
            }
            hear(true)
            tellHearing { self.askTalk(true) }
        }
    }

    private func askTalk(_ on: Bool) {
        call(
            "talk", ["chat": chats?.open.id ?? "", "on": on],
            failed: {
                self.teachFirst($0)
                self.listen()
            },
            done: { _ in self.talked(on) }
        )
    }

    // openTeaching shows the teaching screen from its start.
    func openTeaching() {
        lesson = Lesson()
        notYou = false
        showsTeaching = true
    }

    // teach starts teaching xenon the person's voice over, or stops.
    func teach(_ on: Bool) {
        call("teach", ["on": on]) { answer in
            self.teaching = on
            if on {
                self.lesson = (try? JSONDecoder().decode(Lesson.self, from: Data(answer.utf8))) ?? Lesson()
                self.notYou = false
                self.line = nil  // Go says again if hearing isn't ready
            }
            self.listen()
        }
    }

    // tellHearing tells Go whether the wake word is on, the chat it talks
    // in, whether the mic cancels the echo of xenon's voice, whether
    // anyone's voice is answered, and whether xenon speaks in the natural
    // voice; each time, Go also starts the wake word over.
    private func tellHearing(asked: Bool = false, then: @escaping () -> Void = {}) {
        let args: [String: Any] = [
            "wake": wake, "chat": chats?.open.id ?? "", "cancelsEcho": sound.cancelsEcho, "anyone": !onlyMine, "natural": natural,
        ]
        call(
            "hearing", args,
            failed: {
                self.teachFirst($0, asked: asked)
                then()
            },
            done: { _ in
                self.forgetTeachFirst()
                then()
            }
        )
    }

    // forgetTeachFirst takes the teach-first line away once it no longer
    // holds: Go accepted the settings, or the person taught or turned the
    // check off.
    func forgetTeachFirst() {
        if line == Words.Voice.teachFirst { line = nil }
    }

    // teachFirst shows why Go refused; with only the person's voice
    // answered, Go waits to wake or talk until it knows their voice: the
    // wake stays off, and the teaching screen opens if the person asked.
    private func teachFirst(_ why: String, asked: Bool = true) {
        line = Word.say(why)
        guard why.contains("voice.teach_first") else { return }
        keepWake(false)
        if asked { openTeaching() }
    }

    // Go's voice events, on the main thread.
    func onEvent(_ topic: String, _ body: Data) {
        let json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        switch topic {
        case "hearing" where json["natural"] as? Bool == true:
            noNatural = said(json["why"])
        case "hearing":
            switch json["state"] as? String {
            case "getting_ready": line = Words.Voice.gettingReady(String(json["percent"] as? Int ?? 0))
            case "failed": line = said(json["why"])
            default: line = nil
            }
        case "heard":
            words = json["words"] as? String ?? ""
            notYou = false
            if !words.isEmpty { line = nil }  // it hears again
        case "not_owner":  // dropped, so what it heard goes too
            words = ""
            notYou = true
        case "woke", "talk":
            MainActor.assumeIsolated {
                if let chat = json["chat"] as? String, !chat.isEmpty, chat != chats?.open.id {
                    chats?.show(chat)
                }
                #if os(macOS)
                    if topic == "woke" { AskPanel.show() }
                #endif
            }
            talked(topic == "woke" || json["on"] as? Bool == true)
            if let why = json["why"] as? String { line = Word.say(why) }  // the turn heard didn't go
        case "speaking":
            spoke(json["on"] as? Bool == true)
        case "owner":
            taught = json["taught"] as? Bool == true
            guard teaching else { break }
            lesson.takes = json["takes"] as? Int ?? lesson.takes
            if lesson.done {
                teaching = false  // at once, so the hearing told next doesn't end it again
                line = nil
                teach(false)
                setWake(true)  // so the person can try it at once
            }
        case "taught":
            if let read = said(json["read"]) { lesson.lines.append(read) }
            if let why = json["why"] { line = said(why) }  // the take wasn't kept
        default:
            break
        }
    }

    // spoke shows xenon speaking, or done; what the person said before is
    // answered by then.
    private func spoke(_ on: Bool) {
        speaking = on
        if on { words = "" }
    }

    // talked shows talking on or off, whoever turned it; turned on, an old
    // line no longer holds.
    private func talked(_ on: Bool) {
        guard on != talking else { return }
        talking = on
        words = ""
        if on { line = nil }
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
                if wake { setWake(false) }
                if talking { talk(false) }
                if teaching { teach(false) }
                line = Words.Voice.noMic
                return
            }
            hear(true)
        }
    }

    // hear opens or closes the mic; on a Mac it keeps xenon awake while open.
    private func hear(_ on: Bool) {
        sound.listen(on)
        if !on { level = 0 }
        #if os(macOS)
            if on, listening == nil {
                listening = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: Words.Voice.listeningForWake)
            } else if !on, let activity = listening {
                ProcessInfo.processInfo.endActivity(activity)
                listening = nil
            }
        #endif
    }

    #if HEARS_FILES
        // hearFile is for tests, as Android's HearFile, one ask a link:
        // xenon://hear?talk=true turns talking on or off, as the mic button does;
        // xenon://hear?path=Documents/hello.wav has xenon hear a 16 kHz WAV or
        // .f32 file as if from the mic, at its pace. A path not from / is in the
        // app's home.
        func hearFile(_ url: URL) {
            guard url.scheme == "xenon", url.host == "hear" else { return }
            let asked = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let on = asked.first(where: { $0.name == "talk" })?.value {
                talk(on == "true")
            } else if let path = asked.first(where: { $0.name == "path" })?.value {
                call("hear_file", ["path": path.hasPrefix("/") ? path : NSHomeDirectory() + "/" + path]) { _ in }
            }
        }
    #endif

    // said says a word Go sent inside an event.
    private func said(_ word: Any?) -> String? {
        guard let word, let json = try? JSONSerialization.data(withJSONObject: word, options: .fragmentsAllowed) else { return nil }
        return Word.say(String(decoding: json, as: UTF8.self))
    }

    // call runs a Go call off the main thread, then done on it with Go's
    // answer, or failed with Go's why.
    private func call(_ name: String, _ args: [String: Any], failed: ((String) -> Void)? = nil, done: @escaping (_ answer: String) -> Void)
    {
        let json = String(decoding: try! JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        Thread { [xenon] in
            var error: NSError?
            let answer = xenon?.call(name, args: json, error: &error) ?? ""
            DispatchQueue.main.async {
                guard let error else { return done(answer) }
                if let failed { failed(error.localizedDescription) } else { self.line = error.said }
            }
        }.start()
    }
}

// How far teaching xenon the person's voice is: "Hey xenon" phrases times,
// then sentences read out, as Go's teach answered.
struct Lesson: Decodable {
    var phrases = 0, sentences = 0
    var takes = 0  // kept so far
    var lines: [String] = []  // the sentences to read out, as Go names each

    var of: Int { phrases + sentences }
    var done: Bool { of > 0 && takes >= of }

    private enum CodingKeys: CodingKey {
        case phrases, sentences
    }
}
