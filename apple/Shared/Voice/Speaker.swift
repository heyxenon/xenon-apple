import AVFoundation

// Speaker is xenon's device voice: the system's own speech, one piece after
// the other, counting how far the person has heard it since the last hush.
// Go calls it from its own threads.
final class Speaker: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private static let voice = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == AVSpeechSynthesisVoice.currentLanguageCode() && $0.gender == .female }
        .max { $0.quality.rawValue < $1.quality.rawValue }

    private let lock = NSLock()
    private let synthesizer = AVSpeechSynthesizer()
    private var unsaid: [AVSpeechUtterance] = [] // since the last hush, the first being said now
    private var spoken: Int64 = 0 // characters said since the last hush
    private var saying: Int64 = 0 // characters into the one being said

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // say speaks text after what is already said.
    func say(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice
        lock.withLock { unsaid.append(utterance) }
        synthesizer.speak(utterance)
    }

    // hush stops what xenon says, at once.
    func hush() {
        lock.withLock { (unsaid, spoken, saying) = ([], 0, 0) }
        synthesizer.stopSpeaking(at: .immediate)
    }

    // played is how far the person has heard what xenon said since the last
    // hush, in characters.
    func played() -> Int64 {
        lock.withLock { spoken + saying }
    }

    func speechSynthesizer(_: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        lock.withLock {
            guard unsaid.first === utterance else { return }
            saying = Int64(String(utterance.speechString.utf16.prefix(range.location))?.unicodeScalars.count ?? 0)
        }
    }

    func speechSynthesizer(_: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        said(utterance)
    }

    // One cut off without a hush, as by a call, counts as heard, so Go doesn't wait for it.
    func speechSynthesizer(_: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        said(utterance)
    }

    private func said(_ utterance: AVSpeechUtterance) {
        lock.withLock {
            guard unsaid.first === utterance else { return }
            unsaid.removeFirst()
            spoken += Int64(utterance.speechString.unicodeScalars.count)
            saying = 0
        }
    }
}
