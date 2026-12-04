#if os(iOS)
import AVFoundation

extension AVAudioSession {
    // iOS lets xenon go on behind other apps only while it plays audio; mixed,
    // the person's music plays on.
    static func playAlongside() {
        try? sharedInstance().setCategory(.playback, options: .mixWithOthers)
        try? sharedInstance().setActive(true)
    }
}
#endif
