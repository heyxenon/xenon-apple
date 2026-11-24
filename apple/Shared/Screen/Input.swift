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

    // type posts text as key events to the app with pid. One key event carries
    // at most 20 UTF-16 units, so longer text goes in pieces, whole characters
    // each.
    static func type(_ text: String, to pid: pid_t) {
        var piece: [UniChar] = []
        for character in text {
            let units = Array(String(character).utf16)
            if piece.count + units.count > 20 {
                typePiece(piece, to: pid)
                piece = []
            }
            piece += units
        }
        typePiece(piece, to: pid)
    }

    private static func typePiece(_ units: [UniChar], to pid: pid_t) {
        guard !units.isEmpty else { return }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.postToPid(pid)
        }
    }

    private static func post(_ type: CGEventType, at point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
}
#endif
