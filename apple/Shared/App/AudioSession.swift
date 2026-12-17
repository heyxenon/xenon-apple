#if !os(macOS)
    import AVFoundation

    // AudioSession owns the one audio session (iOS, watchOS) for all of xenon: the mic while
    // voice listens, and playing alongside other apps, which iOS needs to let a
    // screen broadcast or the picture in the corner go on behind them. It sets
    // the session for every need there is, and lets it go once none is left.
    enum AudioSession {
        enum Need {
            case mic, alongside
        }

        private static let lock = NSLock()  // the mic's need comes from audio threads
        private static var needs: Set<Need> = []

        // need adds or drops one need, then sets the session for all left.
        static func need(_ need: Need, _ on: Bool) {
            lock.withLock {
                if on {
                    needs.insert(need)
                } else {
                    needs.remove(need)
                }
                let session = AVAudioSession.sharedInstance()
                if needs.contains(.mic) {
                    // Playing too, for xenon's voice: out loud, not the earpiece, with other sound
                    // lowered but on; a voice chat, so the echo of xenon's voice is cancelled.
                    #if os(watchOS)
                        // the watch plays on its own speaker
                        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: .duckOthers)
                    #else
                        try? session.setCategory(
                            .playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
                    #endif
                } else if needs.contains(.alongside) {
                    try? session.setCategory(.playback, options: .mixWithOthers)  // the person's music plays on
                } else {
                    try? session.setActive(false, options: .notifyOthersOnDeactivation)
                    return
                }
                try? session.setActive(true)
            }
        }
    }
#endif
