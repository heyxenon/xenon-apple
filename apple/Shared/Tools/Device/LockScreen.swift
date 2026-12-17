#if os(macOS)
    import AppKit
    import Carbon.HIToolbox

    // lock_screen presses ctrl+cmd+Q, the Mac's own Lock Screen shortcut, since
    // macOS has no public call that locks.
    struct LockScreen: Tool {
        let name = "lock_screen"
        let needs = [Access.accessibility]

        func run(_: [String: Any]) -> [String: Any] {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_Q), keyDown: down)
                event?.flags = [.maskControl, .maskCommand]
                event?.post(tap: .cghidEventTap)
            }
            return [:]
        }
    }
#endif
