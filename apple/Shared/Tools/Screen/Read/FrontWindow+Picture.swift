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
            let shown = try await steadyWindow()
            // Up to 2 pixels a point, as a Retina screen shows it.
            let scale = min(longestSide / max(shown.frame.width, shown.frame.height), 2)
            let settings = SCStreamConfiguration()
            settings.width = Int(shown.frame.width * scale)
            settings.height = Int(shown.frame.height * scale)
            settings.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: shown), configuration: settings)
            guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else {
                throw ToolError(word: "tools.window_picture_failed")
            }
            return ["type": "image/jpeg", "data": jpeg.base64EncodedString()]
        }

        // steadyWindow finds the window in ScreenCaptureKit's own list, by its app
        // and its frame, once the frame has read the same twice 100 milliseconds
        // apart, for at most a second. Just after an app or Space switch the
        // window is still moving, and a picture taken then comes out shrunk or
        // with a margin.
        private func steadyWindow() async throws -> SCWindow {
            var lastFrame: CGRect?
            for _ in 0..<10 {
                let currentFrame = element.frame
                let content = try await SCShareableContent.current
                let shown = content.windows.first { $0.owningApplication?.processID == pid && $0.frame == currentFrame }
                if let shown, currentFrame == lastFrame, shown.frame.width > 0, shown.frame.height > 0 {
                    return shown
                }
                // A frame counts as read only when ScreenCaptureKit lists the window at it too.
                lastFrame = shown == nil ? nil : currentFrame
                try await Task.sleep(for: .milliseconds(100))
            }
            throw ToolError(word: "tools.window_not_visible")
        }
    }
#endif
