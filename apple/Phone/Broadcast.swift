import AVFoundation
import ReplayKit

// Broadcast is this iPhone's screen as its broadcast extension captures it.
// It starts from iOS's sheet, which xenon offers once asked for frames and
// which the person, or this iPhone's Bluetooth keyboard, answers. While it
// runs xenon plays silence, since iOS would otherwise pause the app, and with
// it Go, which sends the frames on.
@Observable
final class Broadcast {
    private(set) var on = false  // the extension is capturing
    @ObservationIgnored private var link: BroadcastLink?
    @ObservationIgnored private var listener: BroadcastLink?
    @ObservationIgnored private var asked: BroadcastLink.Ask?  // told again to an extension that starts later
    @ObservationIgnored private let audio = AVAudioEngine()
    @ObservationIgnored private let silence = AVAudioPlayerNode()
    @ObservationIgnored private let picker = RPSystemBroadcastPickerView()
    @ObservationIgnored private var picking = false  // the sheet was asked for, and hasn't closed
    @ObservationIgnored private var skipped = false  // a sheet asked for while xenon wasn't in front
    // offering hears when the sheet starts and stops showing, for the keyboard to press Start Sharing.
    @ObservationIgnored var offering: (Bool) -> Void = { _ in }

    init() {
        picker.preferredExtension = Bundle.main.bundleIdentifier! + ".broadcast"
        picker.showsMicrophoneButton = false
        audio.attach(silence)
        audio.connect(silence, to: audio.mainMixerNode, format: nil)
        silence.volume = 0
        // The mic opening or closing changes the shared session, which stops the silence.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main) { [weak self] _ in
            guard let self, on, !audio.isRunning else { return }
            stayAwake()
        }
        // The sheet runs outside xenon: it takes the front from xenon while it shows, and gives it back once it closes.
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.resignedActive() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.becameActive() }
        }
    }

    // start waits for the extension, sending each frame it captures to sent;
    // ended hears each broadcast end, also one the person ended from iOS.
    func start(sent: @escaping (Data, Int64) -> Void, ended: @escaping () -> Void) {
        guard listener == nil, let listening = try? BroadcastLink.listening() else { return }
        listener = listening
        Thread { [self] in
            while let link = listening.accept() {
                DispatchQueue.main.async { self.linked(link) }
                while let message = link.receive(), message.count > 8 {
                    let micros = message.prefix(8).reduce(Int64(0)) { $0 << 8 | Int64($1) }
                    sent(message.dropFirst(8), micros)
                }
                link.close()
                DispatchQueue.main.async {
                    self.unlinked(link)
                    ended()
                }
            }
        }.start()
    }

    func stop() {
        listener?.close()
        listener = nil
    }

    deinit { stop() }

    // pick opens iOS's sheet that starts the broadcast, through the picker's
    // own button. The button presents the sheet only from a window, so the
    // picker sits in xenon's, unseen.
    // iOS shows it only over the app in front, so one asked for behind
    // other apps waits until xenon comes to the front.
    @MainActor
    func pick() {
        if picker.window == nil {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.addSubview(picker)
        }
        guard UIApplication.shared.applicationState == .active else {
            skipped = true
            return
        }
        guard picker.window != nil, let button = picker.subviews.first(where: { $0 is UIButton }) as? UIButton else { return }
        button.sendActions(for: .touchUpInside)
        picking = true
    }

    // ask tells the extension what Go asks for, now or once it starts. The
    // first ask for frames with no broadcast running offers one, which the
    // person, or this iPhone's Bluetooth keyboard, starts.
    func ask(_ ask: BroadcastLink.Ask) {
        let offer = link == nil && asked == nil && ask.bitrate != nil
        if !ask.keyFrame {
            asked = ask.stop == nil ? ask : nil
        }
        if let link, let data = try? JSONEncoder().encode(ask) {
            link.send(data)
        }
        if offer {
            Task { @MainActor in pick() }
        }
    }

    // xenon leaving the front right after asking for the sheet is the sheet
    // showing: iOS tells nothing else about it.
    @MainActor
    private func resignedActive() {
        if picking {
            offering(true)
        }
    }

    // Back in front, the sheet has closed, or one asked for while xenon was
    // behind other apps shows now.
    @MainActor
    private func becameActive() {
        if picking {
            picking = false
            offering(false)
        }
        if skipped {
            skipped = false
            pick()
        }
    }

    private func linked(_ link: BroadcastLink) {
        self.link = link
        on = true
        if let asked, let data = try? JSONEncoder().encode(asked) {
            link.send(data)
        }
        stayAwake()
    }

    private func unlinked(_ link: BroadcastLink) {
        guard self.link === link else { return }
        self.link = nil
        on = false
        silence.stop()
        audio.stop()
        AudioSession.need(.alongside, false)
    }

    private func stayAwake() {
        AudioSession.need(.alongside, true)
        let format = audio.mainMixerNode.outputFormat(forBus: 0)
        guard let second = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate)),
            (try? audio.start()) != nil
        else { return }
        second.frameLength = second.frameCapacity
        silence.scheduleBuffer(second, at: nil, options: .loops)
        silence.play()
    }
}
