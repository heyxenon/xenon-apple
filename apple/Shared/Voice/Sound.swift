import AVFoundation
#if os(macOS)
import CoreAudio
#endif

// Sound is xenon's ears and natural voice on this device: one audio engine
// whose mic, while open, goes to heard in 16 kHz mono float32 blocks, and
// which plays the natural voice. Go calls it from its own threads.
final class Sound: NSObject, @unchecked Sendable {
    var heard: (Data) -> Void = { _ in }
    var reopened: (_ cantHear: String?) -> Void = { _ in } // the mic opened again, after a call, a new mic or a switch

    private static let spoken = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
    private static let hearing = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!

    private let lock = NSLock()
    private let feeding = DispatchQueue(label: "xenon-hear")
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private var listening = false
    private var hushes = 0 // a buffer scheduled before the last hush counts for nothing
    private var made: Int64 = 0 // samples scheduled since the last hush
    private var samples: Int64 = 0 // of those, played
    private var deaf: String?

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
            // With no speaker to play on, it counts as heard, so talk doesn't wait for it.
            guard engine.isRunning || (try? engine.start()) != nil else {
                samples = made
                return
            }
            let mine = hushes
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [self] _ in
                lock.withLock { if mine == hushes { samples += Int64(buffer.frameLength) } }
            }
            if !player.isPlaying { player.play() }
        }
    }

    // hush stops the natural voice at once.
    func hush() {
        let player = lock.withLock {
            hushes += 1
            (made, samples) = (0, 0)
            return self.player
        }
        player.stop()
    }

    // played is how much of the natural voice the person has heard since the
    // last hush, in samples.
    func played() -> Int64 {
        lock.withLock { samples }
    }

    // changed rebuilds the engine once a new mic or speaker stopped it.
    @objc private func changed(_ note: Notification) {
        if lock.withLock({ note.object as AnyObject === engine && !engine.isRunning }) { rebuild() }
    }

    // rebuild makes a new engine, with the mic while listening: a new one
    // also recovers from a route change or a call. What the old one hadn't
    // played yet is dropped and counts as heard, so talk doesn't wait for it.
    @objc private func rebuild() {
        let old = lock.withLock { engine }
        old.stop()
        let (line, open) = lock.withLock {
            hushes += 1
            samples = made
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
            // Playing too, for xenon's voice: out loud, not the earpiece, with other sound lowered.
            try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
        deaf = nil
        guard listening else { return }
        let input = engine.inputNode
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
            }
            return noErr
        }
        engine.attach(sink)
        engine.connect(input, to: sink, format: nil)
        if (try? engine.start()) == nil { deaf = Self.cantHear() }
    }

    private static func cantHear() -> String {
        #if os(iOS)
        let name = AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName
        #else
        let name = AVCaptureDevice.default(for: .audio)?.localizedName
        #endif
        return name.map(Words.Voice.cantHearThrough) ?? Words.Voice.cantHear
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
