import ScreenCaptureKit
import VideoToolbox

// Sharing captures the main display and encodes it as H.264 while Go asks
// for frames. Capture and encoding run on one queue; sent gets each frame on
// VideoToolbox's thread, one at a time.
final class Sharing: NSObject, SCStreamOutput, SCStreamDelegate {
    private static let sizes = [1920, 1280, 960, 640] // the long sides it captures at, largest first
    private static let framesPerSecond = 30
    private static let keyFrameSeconds = 2 // at least this often, so a watcher that lost the picture gets it back
    let longest: Int // pixels on the long side
    private let queue = DispatchQueue(label: "xenon-share")
    private let width, height: Int
    private let sent: (Data, Int64) -> Void
    private let stopped: () -> Void
    private var stream: SCStream?
    private var session: VTCompressionSession?
    private var last: CVImageBuffer? // sent again as a key frame: a still screen sends no new one

    // The largest size it captures at that fits a watcher's largest picture,
    // or the largest of all when none said.
    static func longest(fitting size: Int?) -> Int {
        guard let size, size > 0 else { return sizes[0] }
        return sizes.first { $0 <= size } ?? sizes.last!
    }

    // init starts capturing and encoding at bitrate, or throws why it can't.
    // sent gets each frame in Annex B with when it was encoded, in
    // microseconds. stopped is called on the main queue when macOS ends the
    // capture, e.g. from its menu bar; stop doesn't call it.
    init(longest: Int, bitrate: Int, sent: @escaping (Data, Int64) -> Void, stopped: @escaping () -> Void) async throws {
        let filter = SCContentFilter(display: try await Self.mainDisplay(), excludingWindows: [])
        let shown = SCShareableContent.info(for: filter)
        let points = shown.contentRect.size
        let scale = min(CGFloat(shown.pointPixelScale), CGFloat(longest) / max(points.width, points.height))
        width = Int(points.width * scale / 2) * 2 // H.264 wants even sizes
        height = Int(points.height * scale / 2) * 2
        self.longest = longest
        self.sent = sent
        self.stopped = stopped
        super.init()
        session = makeSession(bitrate: bitrate)
        let settings = SCStreamConfiguration()
        settings.width = width
        settings.height = height
        settings.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Self.framesPerSecond))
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
        queue.async { [self] in
            if let session { VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: bitrate as CFNumber) }
        }
    }

    // keyFrame sends the last frame captured again as a key frame, for a
    // watcher that just came or lost the picture.
    func keyFrame() {
        queue.async { [self] in
            if let last { compress(last, key: true) }
        }
    }

    // stop ends the capture and the encoding.
    func stop() {
        stream?.stopCapture()
        queue.async { [self] in
            if let session { VTCompressionSessionInvalidate(session) }
            session = nil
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
        compress(image, key: false)
    }

    // compress encodes image as the next frame, stamped now: a frame sent
    // again must still come after the one before.
    private func compress(_ image: CVImageBuffer, key: Bool) {
        guard let session else { return }
        let options = key ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), duration: .invalid,
                                        frameProperties: options, infoFlagsOut: nil) { [sent] status, _, encoded in
            guard status == noErr, let encoded else { return }
            sent(Self.annexB(encoded), Int64(encoded.presentationTimeStamp.seconds * 1_000_000))
        }
    }

    // makeSession makes an encoder for watching live: constrained baseline,
    // each frame out as soon as it is in, and no more than 2 s between key
    // frames. It is nil when VideoToolbox can't make one.
    private func makeSession(bitrate: Int) -> VTCompressionSession? {
        var made: VTCompressionSession?
        let lowLatency = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true] as CFDictionary
        VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264,
                                   encoderSpecification: lowLatency, imageBufferAttributes: nil, compressedDataAllocator: nil,
                                   outputCallback: nil, refcon: nil, compressionSessionOut: &made)
        if let made {
            VTSessionSetProperties(made, propertyDictionary: [
                kVTCompressionPropertyKey_RealTime: true,
                kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_ConstrainedBaseline_AutoLevel,
                kVTCompressionPropertyKey_AllowFrameReordering: false,
                kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: Self.keyFrameSeconds,
                kVTCompressionPropertyKey_ExpectedFrameRate: Self.framesPerSecond,
                kVTCompressionPropertyKey_AverageBitRate: bitrate,
            ] as CFDictionary)
        }
        return made
    }

    // annexB is encoded as H.264 Annex B: each unit after a start code in
    // place of its length, with SPS and PPS first on a key frame.
    private static func annexB(_ encoded: CMSampleBuffer) -> Data {
        let start = Data([0, 0, 0, 1])
        var out = Data()
        let attachments = CMSampleBufferGetSampleAttachmentsArray(encoded, createIfNecessary: false) as? [[CFString: Any]]
        let key = attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
        if key, let format = encoded.formatDescription {
            var count = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: 0, parameterSetPointerOut: nil, parameterSetSizeOut: nil,
                                                               parameterSetCountOut: &count, nalUnitHeaderLengthOut: nil)
            for index in 0..<count {
                var pointer: UnsafePointer<UInt8>?, size = 0
                CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: index, parameterSetPointerOut: &pointer,
                                                                   parameterSetSizeOut: &size, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
                out += start + Data(bytes: pointer!, count: size)
            }
        }
        let units = try! encoded.dataBuffer!.dataBytes()
        var at = 0
        while at < units.count {
            let length = units[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            out += start + units[at + 4..<at + 4 + length]
            at += 4 + length
        }
        return out
    }
}
