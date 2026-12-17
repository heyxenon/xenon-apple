#if HEARS_FILES
    import AVFAudio
    import Foundation

    // For tests, as the phone's hearFile, with files put in the app's Documents
    // (simctl get_app_container): "talk-on" and "talk-off" turn talking on or
    // off as the button does; a 16 kHz mono WAV is sent as if from the mic, at
    // its pace, then a second of quiet to end the turn.
    extension Talk {
        func hearFiles(to device: @escaping () -> String) {
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                let documents = URL.documentsDirectory
                for name in (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? [] {
                    let file = documents.appending(path: name)
                    switch name {
                    case "talk-on": self.talk(true, to: device())
                    case "talk-off": self.talk(false, to: device())
                    case _ where name.hasSuffix(".wav"): self.send(file)
                    default: continue
                    }
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }

        private func send(_ wav: URL) {
            guard let file = try? AVAudioFile(forReading: wav, commonFormat: .pcmFormatFloat32, interleaved: false),
                let sound = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                (try? file.read(into: sound)) != nil
            else { return }
            let pcm = Data(bytes: sound.floatChannelData![0], count: Int(sound.frameLength) * 4) + Data(count: 16_000 * 4)
            let piece = 1_600 * 4  // 100 ms
            playingFile = true
            Thread { [self] in
                for start in stride(from: 0, to: pcm.count, by: piece) {
                    watch?.hear(pcm: pcm.subdata(in: start..<min(start + piece, pcm.count)))
                    Thread.sleep(forTimeInterval: 0.1)
                }
                playingFile = false
            }.start()
        }
    }
#endif
