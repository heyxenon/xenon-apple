#if os(macOS)
import AppKit
import ScreenCaptureKit

// longestSide is the most pixels a picture has across or down, the size every
// platform sends.
private let longestSide = 1024.0

extension FrontWindow {
    // picture is a JPEG of the window, the area that tap_at, drag and zoom
    // count 0 to 1000 across, at most longestSide pixels across or down.
    func picture() async throws -> [String: Any] {
        let content = try await SCShareableContent.current
        // ScreenCaptureKit keeps its own list of windows; this one has the same app and frame.
        let shown = content.windows.first { $0.owningApplication?.processID == pid && $0.frame == frame }
        guard let shown, frame.width > 0, frame.height > 0 else {
            throw ToolError("The window in front can't be seen right now.")
        }
        // Up to 2 pixels a point, as a Retina screen shows it.
        let scale = min(longestSide / max(frame.width, frame.height), 2)
        let settings = SCStreamConfiguration()
        settings.width = Int(frame.width * scale)
        settings.height = Int(frame.height * scale)
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: shown), configuration: settings)
        guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else {
            throw ToolError("The picture of the window couldn't be made.")
        }
        return ["type": "image/jpeg", "data": jpeg.base64EncodedString()]
    }
}
#endif
