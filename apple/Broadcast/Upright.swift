import ReplayKit
import VideoToolbox

// Upright turns the broadcast's frames the way the screen shows them: iOS
// captures them upright to the phone, so a landscape app would come on its
// side.
final class Upright {
    private var session: VTPixelRotationSession?
    private var pool: CVPixelBufferPool?
    private var pooled = (width: 0, height: 0)  // the size of pool's buffers

    // turned is sample's picture as the screen shows it.
    func turned(_ sample: CMSampleBuffer) -> CVImageBuffer? {
        guard let image = sample.imageBuffer else { return nil }
        let said = CMGetAttachment(sample, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber
        guard let rotation = said.flatMap({ CGImagePropertyOrientation(rawValue: $0.uint32Value) }).flatMap(Self.rotation) else {
            return image
        }
        let width = CVPixelBufferGetWidth(image)
        let height = CVPixelBufferGetHeight(image)
        let quarter = rotation != kVTRotation_180
        guard let out = buffer(width: quarter ? height : width, height: quarter ? width : height, like: image),
            let session = session(rotation)
        else { return image }
        return VTPixelRotationSessionRotateImage(session, image, out) == noErr ? out : image
    }

    // rotation turns a picture captured with orientation upright; nil when it is already.
    private static func rotation(_ orientation: CGImagePropertyOrientation) -> CFString? {
        switch orientation {
        case .left: kVTRotation_CW90
        case .right: kVTRotation_CCW90
        case .down: kVTRotation_180
        default: nil
        }
    }

    private func session(_ rotation: CFString) -> VTPixelRotationSession? {
        if session == nil {
            VTPixelRotationSessionCreate(nil, &session)
        }
        guard let session else { return nil }
        VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: rotation)
        return session
    }

    private func buffer(width: Int, height: Int, like image: CVImageBuffer) -> CVPixelBuffer? {
        if pool == nil || pooled != (width, height) {
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: CVPixelBufferGetPixelFormatType(image),
                kCVPixelBufferWidthKey: width,
                kCVPixelBufferHeightKey: height,
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            ]
            pool = nil
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
            pooled = (width, height)
        }
        guard let pool else { return nil }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        return out
    }
}
