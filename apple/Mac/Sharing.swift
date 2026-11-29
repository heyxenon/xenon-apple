import ScreenCaptureKit

// Sharing captures the main display and encodes it while Go asks for frames.
// Capture and encoding run on one queue.
final class Sharing: NSObject, SCStreamOutput, SCStreamDelegate {
    let longest: Int // pixels on the long side
    private let queue = DispatchQueue(label: "xenon-share")
    private let stopped: () -> Void
    private var stream: SCStream?
    private var encoder: Encoder?

    // init starts capturing and encoding at bitrate, or throws why it can't.
    // sent gets each frame as Encoder sends it. stopped is called on the main
    // queue when macOS ends the capture, e.g. from its menu bar; stop doesn't
    // call it.
    init(longest: Int, bitrate: Int, sent: @escaping (Data, Int64) -> Void, stopped: @escaping () -> Void) async throws {
        let filter = SCContentFilter(display: try await Self.mainDisplay(), excludingWindows: [])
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

    // mainDisplay is the display to capture, or why it can't be.
    private static func mainDisplay() async throws -> SCDisplay {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch let error as SCStreamError where error.code == .userDeclined {
            // macOS words this in terms of its own internals.
            throw ToolError(Words.Share.screenRecordingOff)
        }
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw ToolError("This Mac's screen can't be found; try again.")
        }
        return display
    }

    // retune aims the encoder at the bitrate the slowest watcher carries.
    func retune(_ bitrate: Int) {
        queue.async { [self] in encoder?.retune(bitrate) }
    }

    func keyFrame() {
        queue.async { [self] in encoder?.keyFrame() }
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
        encoder?.encode(image)
    }
}
