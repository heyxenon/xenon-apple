import ReplayKit

// SampleHandler runs while the person broadcasts this iPhone's screen to
// xenon: it encodes the screen while the app asks, as Go does while anyone
// watches, and sends each frame to the app, which sends it on. Its state
// lives on one queue.
final class SampleHandler: RPBroadcastSampleHandler {
    private let queue = DispatchQueue(label: "xenon-broadcast")
    private var link: BroadcastLink?
    private var asked: BroadcastLink.Ask? // what the app asks now; nil until it asks to encode
    private var encoder: Encoder?
    private var longest = 0 // the long side encoder encodes at
    private var last: CVImageBuffer? // sent again as a key frame: a still screen sends no new one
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
            finish(Words.Share.nobodyWatching) // the app closed the link, or quit
        }.start()
    }

    override func broadcastFinished() {
        link?.close()
        queue.async { [self] in
            encoder?.stop()
            encoder = nil
        }
    }

    override func processSampleBuffer(_ sample: CMSampleBuffer, with type: RPSampleBufferType) {
        guard type == .video, let image = sample.imageBuffer else { return }
        queue.sync { encode(image) }
    }

    private func hear(_ ask: BroadcastLink.Ask) {
        if ask.stop {
            return finish(Words.Share.nobodyWatching)
        }
        if ask.keyFrame {
            if let last { encoder?.encode(last, key: true) }
            return
        }
        asked = ask
        if let bitrate = ask.bitrate, Encoder.longest(fitting: ask.size) == longest {
            encoder?.retune(bitrate)
        } else { // the next frame starts one at the new size
            encoder?.stop()
            encoder = nil
        }
    }

    // ponytail: the picture stays upright as the phone is; a landscape app shows on its side.
    private func encode(_ image: CVImageBuffer) {
        last = image
        guard let bitrate = asked?.bitrate else { return }
        if encoder == nil {
            longest = Encoder.longest(fitting: asked?.size)
            let size = Encoder.fit(width: Double(CVPixelBufferGetWidth(image)), height: Double(CVPixelBufferGetHeight(image)), longest: longest)
            encoder = Encoder(width: size.width, height: size.height, bitrate: bitrate) { [link] frame, micros in
                link?.send(withUnsafeBytes(of: micros.bigEndian) { Data($0) } + frame)
            }
        }
        encoder?.encode(image, key: false)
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
