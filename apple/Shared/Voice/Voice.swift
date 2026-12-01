import AVFoundation
import SwiftUI
import Xenon

// Voice is talking with xenon on this device. Go hears and answers; this
// opens the mic while talking is on, says what Go says through Sound, and
// holds what the screens show of it.
@Observable
final class Voice {
    private(set) var talking = false
    private(set) var words = "" // what the person is saying, as Go hears it
    private(set) var line: String? // how hearing gets ready, or why xenon can't hear
    @ObservationIgnored let sound = Sound()
    @ObservationIgnored weak var chats: Chats? // the chat on screen is the one talking talks in
    @ObservationIgnored var xenon: BindXenon? {
        didSet { sound.heard = { [xenon] in xenon?.hear($0) } }
    }

    init() {
        sound.reopened = { [weak self] cantHear in
            DispatchQueue.main.async {
                if let cantHear { self?.line = cantHear }
                self?.tellHearing()
            }
        }
    }

    // joined shows talking off for a new Go, which starts with it off.
    func joined() {
        talked(false)
    }

    func talk(_ on: Bool) {
        call("talk", ["chat": chats?.open.id ?? "", "on": on]) { self.talked(on) }
    }

    // tellHearing tells Go, each time the mic opens, whether it cancels the
    // echo of xenon's voice.
    private func tellHearing() {
        call("hearing", ["cancelsEcho": sound.cancelsEcho]) {}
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
        case "talk":
            if let why = json["why"] as? String { line = Word.say(why) } // the turn heard didn't go
            MainActor.assumeIsolated {
                if let chat = json["chat"] as? String, !chat.isEmpty, chat != chats?.open.id {
                    chats?.show(chat)
                }
            }
            talked(json["on"] as? Bool == true)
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

    // listen opens the mic while talking, once the person allows it, and
    // closes it after.
    private func listen() {
        guard talking else { return sound.listen(false) }
        Task { @MainActor in
            guard await AVAudioApplication.requestRecordPermission() else {
                line = Words.Voice.noMic
                if talking { talk(false) }
                return
            }
            sound.listen(true)
        }
    }

    // said says a word Go sent inside an event.
    private func said(_ word: Any?) -> String? {
        guard let word, let json = try? JSONSerialization.data(withJSONObject: word, options: .fragmentsAllowed) else { return nil }
        return Word.say(String(decoding: json, as: UTF8.self))
    }

    // call runs a Go call off the main thread, then done on it, or shows
    // Go's why.
    private func call(_ name: String, _ args: [String: Any], done: @escaping () -> Void) {
        let json = String(decoding: try! JSONSerialization.data(withJSONObject: args), as: UTF8.self)
        Thread { [xenon] in
            var error: NSError?
            _ = xenon?.call(name, args: json, error: &error)
            DispatchQueue.main.async {
                guard let error else { return done() }
                self.line = error.said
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
