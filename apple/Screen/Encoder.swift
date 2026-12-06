import VideoToolbox

// Encoder encodes a screen as H.264 for watching live: constrained baseline,
// each frame out as soon as it is in, and a key frame at least every 2 s, so a
// watcher that lost the picture gets it back. One queue calls it; sent gets
// each frame on VideoToolbox's thread, one at a time.
final class Encoder {
    static let framesPerSecond = 30
    private static let sizes = [1920, 1280, 960, 640] // the long sides it encodes at, largest first
    private static let keyFrameSeconds = 2
    private let session: VTCompressionSession
    private let sent: (Data, Int64) -> Void
    private var last: CVImageBuffer? // sent again as a key frame: a still screen sends no new one

    // The largest long side it encodes at that fits a watcher's largest
    // picture, or the largest of all when none said.
    static func longest(fitting size: Int?) -> Int {
        guard let size, size > 0 else { return sizes[0] }
        return sizes.first { $0 <= size } ?? sizes.last!
    }

    // width × height made small enough for longest, in the even sizes H.264
    // wants.
    static func fit(width: Double, height: Double, longest: Int) -> (width: Int, height: Int) {
        let scale = min(1, Double(longest) / max(width, height))
        return (Int(width * scale / 2) * 2, Int(height * scale / 2) * 2)
    }

    // sent gets each frame in Annex B with when it was encoded, in
    // microseconds. It is nil when VideoToolbox can't make an encoder.
    init?(width: Int, height: Int, bitrate: Int, sent: @escaping (Data, Int64) -> Void) {
        var made: VTCompressionSession?
        let lowLatency = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true] as CFDictionary
        VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264,
                                   encoderSpecification: lowLatency, imageBufferAttributes: nil, compressedDataAllocator: nil,
                                   outputCallback: nil, refcon: nil, compressionSessionOut: &made)
        guard let made else { return nil }
        VTSessionSetProperties(made, propertyDictionary: [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_ConstrainedBaseline_AutoLevel,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: Self.keyFrameSeconds,
            kVTCompressionPropertyKey_ExpectedFrameRate: Self.framesPerSecond,
            kVTCompressionPropertyKey_AverageBitRate: bitrate,
        ] as CFDictionary)
        session = made
        self.sent = sent
    }

    // retune aims at the bitrate the slowest watcher carries.
    func retune(_ bitrate: Int) {
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: bitrate as CFNumber)
    }

    // encode encodes image as the next frame. VideoToolbox scales an image of
    // another size.
    func encode(_ image: CVImageBuffer) {
        last = image
        encode(image, key: false)
    }

    // keyFrame sends the last frame again as a key frame, for a watcher that
    // just came or lost the picture.
    func keyFrame() {
        if let last { encode(last, key: true) }
    }

    // Stamped now: a frame sent again as a key frame must still come after
    // the one before.
    private func encode(_ image: CVImageBuffer, key: Bool) {
        let options = key ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        VTCompressionSessionEncodeFrame(session, imageBuffer: image, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), duration: .invalid,
                                        frameProperties: options, infoFlagsOut: nil) { [sent] status, _, encoded in
            guard status == noErr, let encoded, let frame = Self.annexB(encoded) else { return }
            sent(frame, Int64(encoded.presentationTimeStamp.seconds * 1_000_000))
        }
    }

    func stop() {
        VTCompressionSessionInvalidate(session)
    }

    // annexB is encoded as H.264 Annex B: each unit after a start code in
    // place of its length, with SPS and PPS first on a key frame.
    private static func annexB(_ encoded: CMSampleBuffer) -> Data? {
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
                guard let pointer else { return nil }
                out += start + Data(bytes: pointer, count: size)
            }
        }
        guard let units = try? encoded.dataBuffer?.dataBytes() else { return nil }
        var at = 0
        while at < units.count {
            guard at + 4 <= units.count else { return nil }
            let length = units[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            guard at + 4 + length <= units.count else { return nil }
            out += start + units[at + 4..<at + 4 + length]
            at += 4 + length
        }
        return out
    }
}
