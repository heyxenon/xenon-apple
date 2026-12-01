import AVFoundation
import ReplayKit

// Broadcast is this iPhone's screen as its broadcast extension captures it.
// Only the person can start one, from Show or Control Center. While it runs
// xenon plays silence, since iOS would otherwise pause the app, and with it Go,
// which sends the frames on.
@Observable
final class Broadcast {
    private(set) var on = false // the extension is capturing
    @ObservationIgnored private var link: BroadcastLink?
    @ObservationIgnored private var asked: BroadcastLink.Ask? // told again to an extension that starts later
    @ObservationIgnored private let audio = AVAudioEngine()
    @ObservationIgnored private let silence = AVAudioPlayerNode()
    @ObservationIgnored private let picker = RPSystemBroadcastPickerView()

    init() {
        picker.preferredExtension = Bundle.main.bundleIdentifier! + ".broadcast"
        picker.showsMicrophoneButton = false
        audio.attach(silence)
        audio.connect(silence, to: audio.mainMixerNode, format: nil)
        silence.volume = 0
    }

    // start waits for the extension, sending each frame it captures to sent;
    // ended hears each broadcast end, also one the person ended from iOS.
    func start(sent: @escaping (Data, Int64) -> Void, ended: @escaping () -> Void) {
        Thread { [self] in
            guard let listening = try? BroadcastLink.listening() else { return }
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

    // pick opens iOS's sheet that starts the broadcast, through the picker's
    // own button. The button presents the sheet only from a window, so the
    // picker sits in xenon's, unseen.
    @MainActor
    func pick() {
        if picker.window == nil {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.addSubview(picker)
        }
        (picker.subviews.first { $0 is UIButton } as? UIButton)?.sendActions(for: .touchUpInside)
    }

    // ask tells the extension what Go asks for, now or once it starts. The
    // first ask for frames with no broadcast running offers one, which the
    // person, or this iPhone's Bluetooth keyboard, starts.
    func ask(_ ask: BroadcastLink.Ask) {
        let offer = link == nil && asked == nil && ask.bitrate != nil
        if !ask.keyFrame {
            asked = ask.stop == nil ? ask : nil
        }
        if let link {
            link.send(try! JSONEncoder().encode(ask))
        }
        if offer {
            Task { @MainActor in pick() }
        }
    }

    private func linked(_ link: BroadcastLink) {
        self.link = link
        on = true
        if let asked {
            link.send(try! JSONEncoder().encode(asked))
        }
        stayAwake()
    }

    private func unlinked(_ link: BroadcastLink) {
        guard self.link === link else { return }
        self.link = nil
        on = false
        silence.stop()
        audio.stop()
    }

    private func stayAwake() {
        AVAudioSession.playAlongside()
        let format = audio.mainMixerNode.outputFormat(forBus: 0)
        guard let second = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate)), (try? audio.start()) != nil else { return }
        second.frameLength = second.frameCapacity
        silence.scheduleBuffer(second, at: nil, options: .loops)
        silence.play()
    }
}
