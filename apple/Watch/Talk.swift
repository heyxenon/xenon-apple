import AVFAudio
import Foundation

// Talking to the device that answers: the watch sends it the mic and plays
// the voice that comes back. It hears and speaks nothing itself.
@Observable
final class Talk {
    var talking = false
    var speaking = false
    var line: String?  // why talking failed
    @ObservationIgnored var watch: Watch?
    @ObservationIgnored let sound = Sound()
    @ObservationIgnored private var opening = false  // the core gives no "talk" event for a talk not yet open
    #if HEARS_FILES
        @ObservationIgnored var playingFile = false  // the mic's sound is not sent
    #endif

    init() {
        sound.heard = { [weak self] pcm in
            #if HEARS_FILES
                if self?.playingFile == true { return }
            #endif
            self?.watch?.hear(pcm: pcm)
        }
        sound.reopened = { [weak self] cantHear in
            guard let cantHear else { return }
            DispatchQueue.main.async { self?.line = cantHear }
        }
    }

    // talk starts talking to device, asking for the mic first, or ends it.
    func talk(_ on: Bool, to device: String) {
        line = nil
        guard on else {
            if opening {
                opening = false
                return ended()
            }  // hung up once it opens
            watch?.stopTalking()  // which tells "talk" ended
            return
        }
        AVAudioApplication.requestRecordPermission { allowed in
            DispatchQueue.main.async {
                if allowed {
                    self.start(device)
                } else {
                    self.line = Words.Voice.noMic
                }
            }
        }
    }

    private func start(_ device: String) {
        sound.listen(true)  // before the talk opens, which says whether the mic cancels the echo
        talking = true
        opening = true
        let (watch, cancelsEcho) = (watch, sound.cancelsEcho)
        // Off the main thread, as it waits for a link opening again after the app woke.
        DispatchQueue.global().async {
            do {
                try watch?.talk(device: device, chat: UUID().uuidString, cancelsEcho: cancelsEcho)
                DispatchQueue.main.async {
                    if !self.opening { watch?.stopTalking() }
                    self.opening = false
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.opening else { return }
                    self.opening = false
                    self.ended()
                    self.line = said(error)
                }
            }
        }
    }

    // onEvent takes what the device talked to says of the talk, on the main thread.
    func onEvent(_ topic: String, _ body: Data) {
        let event = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        switch topic {
        case "talk" where event["on"] as? Bool == false:
            ended()
        case "speaking":
            speaking = event["on"] as? Bool ?? false
        case "hearing" where event["state"] as? String == "failed":
            let why = event["why"].flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .fragmentsAllowed) }
            line = why.map { Word.say(String(decoding: $0, as: UTF8.self)) }
        default:
            break
        }
    }

    private func ended() {
        talking = false
        speaking = false
        sound.hush()
        sound.listen(false)
    }
}
