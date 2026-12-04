import AVFoundation
#if os(macOS)
import CoreAudio
#endif

// Sound is xenon's ears and mouth on this device: one audio engine whose mic,
// while open, runs through the system's echo cancelling and goes to heard in
// 16 kHz mono float32 blocks; and which plays xenon's natural voice and its
// device voice, so the echo canceller hears all xenon says. Go calls it from
// its own threads.
final class Sound: NSObject, @unchecked Sendable {
    var heard: (Data) -> Void = { _ in }
    var reopened: (_ cantHear: String?) -> Void = { _ in } // the mic opened again, after a call, a new mic or a switch
    var speaking: (Bool) -> Void = { _ in } // xenon started speaking, or the person heard all it said
    var loudness: (Float) -> Void = { _ in } // the mic's level, 0 to 1, every levelSamples
    private(set) var cancelsEcho = false

    private static let spoken = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
    private static let hearing = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private static let levelSamples = 800 // 50 ms of the mic: often enough for the level to look live
    private static let device = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == AVSpeechSynthesisVoice.currentLanguageCode() && $0.gender == .female }
        .max { $0.quality.rawValue < $1.quality.rawValue }

    private let lock = NSLock()
    private let synthesizer = AVSpeechSynthesizer()
    private let feeding = DispatchQueue(label: "xenon-hear")
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private var listening = false
    private var hushes = 0 // a buffer scheduled before the last hush counts for nothing
    private var made: Int64 = 0 // natural voice samples scheduled since the last hush
    private var samples: Int64 = 0 // of those, played
    private var given: Int64 = 0 // device voice characters given since the last hush
    private var told: Int64 = 0 // of those, handed to the synthesizer
    private var characters: Int64 = 0 // of those, spoken
    private var unsaid: [String] = [] // for the device voice, the first being made now
    private var converter: AVAudioConverter?
    private var deaf: String?
    private var saying = false // xenon is speaking, until the person heard all of it
    private var squares: Float = 0, measured = 0 // the mic's level so far, on the feeding queue

    override init() {
        super.init()
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: .AVAudioEngineConfigurationChange, object: nil)
        #if os(iOS)
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable { self?.moved() }
        }
        #else
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in self?.moved() }
        #endif
    }

    // listen opens or closes the mic.
    func listen(_ on: Bool) {
        guard lock.withLock({ defer { listening = on }; return listening != on }) else { return }
        rebuild()
    }

    // play plays the next sound of the natural voice, 24 kHz mono float32, as
    // it comes.
    func play(_ pcm: Data) {
        guard let buffer = AVAudioPCMBuffer(floats: pcm, format: Self.spoken) else { return }
        lock.withLock {
            made += Int64(buffer.frameLength)
            spoke(true)
            schedule(buffer) { self.samples += Int64(buffer.frameLength) }
        }
    }

    // say speaks text in the device voice, after what is already said.
    func say(_ text: String) {
        let first = lock.withLock {
            given += Int64(text.unicodeScalars.count)
            unsaid.append(text)
            spoke(true)
            return unsaid.count == 1
        }
        if first { render(text) }
    }

    // render has the device voice make text's sound, then the next text's:
    // given two at once, it can make the second first. As each sound plays,
    // the person has heard up to the word it reaches.
    private func render(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.device
        let count = Int64(text.unicodeScalars.count)
        let (mine, from) = lock.withLock {
            told += count
            return (hushes, told - count)
        }
        var words: [(offset: Int, at: Int64)] = []
        var made = 0
        synthesizer.write(utterance, toBufferCallback: { [self] sound in
            guard let sound = sound as? AVAudioPCMBuffer else { return }
            let next: String? = lock.withLock {
                guard mine == hushes else { return nil }
                guard sound.frameLength == 0 else {
                    made += Int(sound.frameLength * sound.format.streamDescription.pointee.mBytesPerFrame)
                    let end = made
                    if let converted = convert(sound) { schedule(converted) { self.characters = from + (words.last { $0.offset < end }?.at ?? 0) } }
                    return nil
                }
                schedule(AVAudioPCMBuffer(floats: Data(count: 4), format: Self.spoken)!) { self.characters = from + count }
                unsaid.removeFirst()
                return unsaid.first
            }
            if let next { render(next) }
        }, toMarkerCallback: { [self] marks in
            lock.withLock {
                words += marks.map { ($0.byteSampleOffset, Int64(String(text.utf16.prefix($0.textRange.location))?.unicodeScalars.count ?? 0)) }
            }
        })
    }

    // hush stops what xenon says, at once.
    func hush() {
        let player = lock.withLock {
            hushes += 1
            (made, samples, given, told, characters, unsaid) = (0, 0, 0, 0, 0, [])
            converter?.reset()
            spoke(false)
            return self.player
        }
        synthesizer.stopSpeaking(at: .immediate)
        player.stop()
    }

    // played is how far the person has heard what xenon said since the last
    // hush: samples of the natural voice and characters of the device voice.
    func played() -> Int64 {
        lock.withLock { samples + characters }
    }

    // schedule plays buffer after what is queued, then counts it as played.
    // With no speaker to play on, it counts as played at once, so talk
    // doesn't wait for it. The lock is held.
    private func schedule(_ buffer: AVAudioPCMBuffer, played: @escaping () -> Void) {
        guard engine.isRunning || (try? engine.start()) != nil else {
            played()
            return heardAll()
        }
        let mine = hushes
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [self] _ in
            lock.withLock {
                guard mine == hushes else { return }
                played()
                heardAll()
            }
        }
        if !player.isPlaying { player.play() }
    }

    // heardAll says xenon stopped speaking once the person heard all it
    // said. The lock is held.
    private func heardAll() {
        if samples >= made && characters >= given { spoke(false) }
    }

    // spoke tells speaking when xenon starts or stops. The lock is held.
    private func spoke(_ on: Bool) {
        guard on != saying else { return }
        saying = on
        speaking(on)
    }

    private func convert(_ sound: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != sound.format { converter = AVAudioConverter(from: sound.format, to: Self.spoken) }
        return converter?.converted(sound)
    }

    // changed rebuilds the engine once a new mic or speaker stopped it.
    @objc private func changed(_ note: Notification) {
        if lock.withLock({ note.object as AnyObject === engine && !engine.isRunning }) { rebuild() }
    }

    // rebuild makes a new engine, with the mic through echo cancelling while
    // listening: voice processing can only change on a stopped engine, and a
    // new one also recovers from a route change or a call. What the old one
    // hadn't said yet is dropped and counts as heard, so talk doesn't wait
    // for it.
    @objc private func rebuild() {
        let old = lock.withLock { engine }
        old.stop()
        synthesizer.stopSpeaking(at: .immediate)
        let (line, open) = lock.withLock {
            hushes += 1
            (samples, told, characters, unsaid) = (made, given, given, [])
            converter?.reset()
            spoke(false)
            build()
            return (deaf, listening)
        }
        if open { reopened(line) }
    }

    private func moved() {
        if lock.withLock({ listening }) { rebuild() }
    }

    private func build() {
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: Self.spoken)
        #if os(iOS)
        if listening {
            // Playing too, for xenon's voice: out loud, not the earpiece, with other sound lowered;
            // a voice chat, so the echo of xenon's voice is cancelled.
            try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
        deaf = nil
        guard listening else { return }
        let input = engine.inputNode
        cancelsEcho = (try? input.setVoiceProcessingEnabled(true)) != nil
        let mic = AVAudioFormat(standardFormatWithSampleRate: input.outputFormat(forBus: 0).sampleRate, channels: 1)!
        guard mic.sampleRate > 0, let toHearing = AVAudioConverter(from: mic, to: Self.hearing) else { deaf = Self.cantHear(); return }
        let sink = AVAudioSinkNode { [self] _, frames, list in
            guard let first = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list)).first?.mData,
                  let buffer = AVAudioPCMBuffer(pcmFormat: mic, frameCapacity: frames) else { return noErr }
            buffer.frameLength = frames
            memcpy(buffer.floatChannelData![0], first, Int(frames) * 4)
            feeding.async { [self] in
                guard let out = toHearing.converted(buffer), out.frameLength > 0 else { return }
                heard(Data(bytes: out.floatChannelData![0], count: Int(out.frameLength) * 4))
                measure(out)
            }
            return noErr
        }
        engine.attach(sink)
        engine.connect(input, to: sink, format: nil)
        if (try? engine.start()) == nil { deaf = Self.cantHear() }
    }

    // measure tells loudness the mic's level, as the screens show it, every
    // levelSamples. On the feeding queue.
    private func measure(_ sound: AVAudioPCMBuffer) {
        let samples = UnsafeBufferPointer(start: sound.floatChannelData![0], count: Int(sound.frameLength))
        squares += samples.reduce(0) { $0 + $1 * $1 }
        measured += samples.count
        guard measured >= Self.levelSamples else { return }
        let loud = (squares / Float(measured)).squareRoot()
        loudness(min(1, (loud * 10).squareRoot())) // speech is quiet next to full scale, so it's lifted
        (squares, measured) = (0, 0)
    }

    // The mic's name, as the person knows it.
    static var mic: String? {
        #if os(iOS)
        AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName
        #else
        AVCaptureDevice.default(for: .audio)?.localizedName
        #endif
    }

    private static func cantHear() -> String {
        mic.map(Words.Voice.cantHearThrough) ?? Words.Voice.cantHear
    }
}

extension AVAudioPCMBuffer {
    convenience init?(floats: Data, format: AVAudioFormat) {
        let count = floats.count / 4
        guard count > 0 else { return nil }
        self.init(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))
        frameLength = AVAudioFrameCount(count)
        floats.withUnsafeBytes { _ = memcpy(floatChannelData![0], $0.baseAddress!, count * 4) }
    }
}

extension AVAudioConverter {
    // converted converts buffer as the next part of one stream, so a
    // resampler carries over from the buffer before.
    func converted(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let room = AVAudioFrameCount(Double(buffer.frameLength) * outputFormat.sampleRate / inputFormat.sampleRate) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: room) else { return nil }
        var given = false
        convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        return out
    }
}
