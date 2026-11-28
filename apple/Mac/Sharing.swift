import ScreenCaptureKit

// Sharing captures the main display and encodes it while Go asks for frames.
// Capture and encoding run on one queue.
final class Sharing: NSObject, SCStreamOutput, SCStreamDelegate {
    let longest: Int // pixels on the long side
    private let queue = DispatchQueue(label: "xenon-share")
    private let stopped: () -> Void
    private var stream: SCStream?
    private var encoder: Encoder?
    private var last: CVImageBuffer? // sent again as a key frame: a still screen sends no new one

    // init starts capturing and encoding at bitrate, or throws
    // ScreenCaptureKit's error. sent gets each frame as Encoder sends it.
    // stopped is called on the main queue when macOS ends the capture, e.g.
    // from its menu bar; stop doesn't call it.
    init(longest: Int, bitrate: Int, sent: @escaping (Data, Int64) -> Void, stopped: @escaping () -> Void) async throws {
        guard let display = try await SCShareableContent.current.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw NSError(domain: "xenon", code: 1, userInfo: [NSLocalizedDescriptionKey: "This Mac's screen can't be found; try again."])
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let shown = SCShareableContent.info(for: filter)
        let pixels = CGFloat(shown.pointPixelScale)
        let size = Encoder.fit(width: shown.contentRect.width * pixels, height: shown.contentRect.height * pixels, longest: longest)
        self.longest = longest
        self.stopped = stopped
        encoder = Encoder(width: size.width, height: size.height, bitrate: bitrate, sent: sent)
        super.init()
        let settings = SCStreamConfiguration()
        settings.width = size.width
        settings.height = size.height
        settings.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Encoder.framesPerSecond))
        settings.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let stream = SCStream(filter: filter, configuration: settings, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    // retune aims the encoder at the bitrate the slowest watcher carries.
    func retune(_ bitrate: Int) {
        queue.async { [self] in encoder?.retune(bitrate) }
    }

    // keyFrame sends the last frame captured again as a key frame, for a
    // watcher that just came or lost the picture.
    func keyFrame() {
        queue.async { [self] in
            if let last { encoder?.encode(last, key: true) }
        }
    }

    // stop ends the capture and the encoding.
    func stop() {
        stream?.stopCapture()
        queue.async { [self] in
            encoder?.stop()
            encoder = nil
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async(execute: stopped)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // ScreenCaptureKit also sends samples when nothing changed.
        let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first
        guard info?[.status] as? Int == SCFrameStatus.complete.rawValue, let image = sample.imageBuffer else { return }
        last = image
        encoder?.encode(image, key: false)
    }
}
