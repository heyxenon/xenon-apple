#if os(macOS)
import AppKit

// Input posts mouse and keyboard events, as the person's own hands would.
@MainActor
enum Input {
    // front brings the app that owns element to the front, so the events
    // reach its window and not one over it.
    static func front(_ element: AXUIElement) async throws {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != pid else { return }
        NSRunningApplication(processIdentifier: pid)?.activate()
        try await Task.sleep(for: .milliseconds(300))
    }

    static func click(at point: CGPoint) {
        post(.leftMouseDown, at: point)
        post(.leftMouseUp, at: point)
    }

    private static func post(_ type: CGEventType, at point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
}
#endif
