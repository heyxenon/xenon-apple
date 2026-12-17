import ReplayKit

// SampleHandler runs while the person broadcasts this iPhone's screen to
// xenon: it encodes the screen while the app asks, as Go does while anyone
// watches, and sends each frame to the app, which sends it on. Its state
// lives on one queue.
final class SampleHandler: RPBroadcastSampleHandler {
    private let queue = DispatchQueue(label: "xenon-broadcast")
    private var link: BroadcastLink?
    private var asked: BroadcastLink.Ask?  // what the app asks now; nil until it asks to encode
    private var encoder: Encoder?
    private var longest = 0  // the long side encoder encodes at
    private var source = (width: 0, height: 0)  // the size of the pictures encoder takes, which turns with the screen
    private let upright = Upright()
    private var finished = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let link = try? BroadcastLink.connected() else {
            return finish(Words.Share.openXenon)
        }
        self.link = link
        Thread { [self] in
            while let message = link.receive() {
                guard let ask = try? JSONDecoder().decode(BroadcastLink.Ask.self, from: message) else { continue }
                queue.async { self.hear(ask) }
            }
            finish(Words.Share.openXenon)  // xenon quit
        }.start()
    }

    override func broadcastFinished() {
        queue.sync {
            finished = true  // the link closing below isn't xenon quitting
            encoder?.stop()
            encoder = nil
        }
        link?.close()
    }

    override func processSampleBuffer(_ sample: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .video else { return }
        queue.sync {
            if let image = upright.turned(sample) { encode(image) }
        }
    }

    private func hear(_ ask: BroadcastLink.Ask) {
        if let why = ask.stop {
            return finish(why)
        }
        if ask.keyFrame {
            encoder?.keyFrame()
            return
        }
        asked = ask
        if let bitrate = ask.bitrate, Encoder.longest(fitting: ask.size) == longest {
            encoder?.retune(bitrate)
        } else {  // the next frame starts one at the new size
            encoder?.stop()
            encoder = nil
        }
    }

    private func encode(_ image: CVImageBuffer) {
        guard let bitrate = asked?.bitrate else { return }
        let width = CVPixelBufferGetWidth(image)
        let height = CVPixelBufferGetHeight(image)
        if encoder == nil || source != (width, height) {
            encoder?.stop()
            source = (width, height)
            longest = Encoder.longest(fitting: asked?.size)
            let size = Encoder.fit(width: Double(width), height: Double(height), longest: longest)
            encoder = Encoder(width: size.width, height: size.height, bitrate: bitrate) { [link] frame, micros in
                link?.send(withUnsafeBytes(of: micros.bigEndian) { Data($0) } + frame)
            }
        }
        encoder?.encode(image)
    }

    // finish ends the broadcast once; iOS shows why.
    private func finish(_ why: String) {
        queue.async { [self] in
            guard !finished else { return }
            finished = true
            finishBroadcastWithError(NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: why]))
        }
    }
}
