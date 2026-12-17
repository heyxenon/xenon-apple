#if os(macOS)
    import AppKit
    import Carbon.HIToolbox

    // Input posts mouse and keyboard events, as the person's own hands would.
    @MainActor
    enum Input {
        // keys are the keys press_key knows, by the names it takes.
        static let keys: [String: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
            "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
            "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
            "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
            "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
            "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "enter": kVK_Return, "return": kVK_Return, "tab": kVK_Tab, "space": kVK_Space,
            "delete": kVK_Delete, "backspace": kVK_Delete, "forwarddelete": kVK_ForwardDelete,
            "esc": kVK_Escape, "escape": kVK_Escape,
            "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow,
            "home": kVK_Home, "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown,
            "f1": kVK_F1, "f2": kVK_F2, "f3": kVK_F3, "f4": kVK_F4, "f5": kVK_F5, "f6": kVK_F6,
            "f7": kVK_F7, "f8": kVK_F8, "f9": kVK_F9, "f10": kVK_F10, "f11": kVK_F11, "f12": kVK_F12,
        ]

        static let modifiers: [String: CGEventFlags] = [
            "cmd": .maskCommand, "command": .maskCommand,
            "ctrl": .maskControl, "control": .maskControl,
            "alt": .maskAlternate, "option": .maskAlternate,
            "shift": .maskShift,
        ]

        // front brings the app that owns element to the front, so the events
        // reach its window and not one over it. macOS ignores activate() from an
        // app that isn't in front itself, so it asks through Accessibility too, and
        // fails if the app still isn't in front after a second.
        static func front(_ element: AXUIElement) async throws {
            // Every tool that clicks, types or presses keys comes here first.
            try PermissionPrompt.refuseIfShowing(acting: element)
            var pid: pid_t = 0
            AXUIElementGetPid(element, &pid)
            if isFront(pid) {
                return
            }
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            NSRunningApplication(processIdentifier: pid)?.activate()
            for _ in 0..<10 {
                try await Task.sleep(for: .milliseconds(100))
                if isFront(pid) {
                    return
                }
            }
            // The element's window, or the element itself when it's a window or an
            // app; a window without a title goes by its app's name.
            let window = element.element(kAXWindowAttribute) ?? element
            var title = window.string(kAXTitleAttribute) ?? ""
            if title.isEmpty {
                title = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "The app"
            }
            throw ToolError(word: "tools.not_in_front", ["title": title])
        }

        private static func isFront(_ pid: pid_t) -> Bool {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }

        // click presses at point and lets go after seconds; right clicks with the
        // right button.
        // A stopped call still lets go of the button.
        static func click(at point: CGPoint, holding seconds: Double = 0, right: Bool = false) async throws {
            let button: CGMouseButton = right ? .right : .left
            post(right ? .rightMouseDown : .leftMouseDown, at: point, button: button)
            defer { post(right ? .rightMouseUp : .leftMouseUp, at: point, button: button) }
            try await Task.sleep(for: .seconds(seconds))
        }

        // drag presses at start, moves to end over seconds, and lets go there.
        // A stopped call lets go of the button where the drag is.
        static func drag(from start: CGPoint, to end: CGPoint, seconds: Double) async throws {
            let steps = max(1, Int(seconds * 60))
            var at = start
            post(.leftMouseDown, at: start)
            defer { post(.leftMouseUp, at: at) }
            for step in 1...steps {
                let part = Double(step) / Double(steps)
                at = CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
                post(.leftMouseDragged, at: at)
                try await Task.sleep(for: .seconds(seconds / Double(steps)))
            }
        }

        // scroll turns the wheel five lines at point; up shows what is above.
        static func scroll(_ direction: String, at point: CGPoint) throws {
            var vertical: Int32 = 0
            var horizontal: Int32 = 0
            switch direction {
            case "up": vertical = 5
            case "down": vertical = -5
            case "left": horizontal = 5
            case "right": horizontal = -5
            default: throw ToolError(word: "tools.direction_scroll")
            }
            // The wheel turns whatever is under the pointer.
            post(.mouseMoved, at: point)
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: vertical, wheel2: horizontal, wheel3: 0)
            wheel?.location = point
            wheel?.post(tap: .cghidEventTap)
        }

        // zoom turns the wheel three notches at point with cmd held, which zooms
        // maps, Preview and many other apps. There is no public way to pinch.
        // Posting cmd with the wheel leaves macOS holding cmd afterwards, which
        // turns the person's typing into shortcuts, so cmd is let go of after it.
        static func zoom(closer: Bool, at point: CGPoint) {
            // A cmd the person is holding themselves stays theirs to let go of.
            let personHoldsCommand = CGEventSource.flagsState(.hidSystemState).contains(.maskCommand)
            post(.mouseMoved, at: point)
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: closer ? 3 : -3, wheel2: 0, wheel3: 0)
            wheel?.location = point
            wheel?.flags = .maskCommand
            wheel?.post(tap: .cghidEventTap)
            if !personHoldsCommand {
                letGoOfCommand()
            }
        }

        // letGoOfCommand sends what the cmd key itself sends, a press and then a
        // release as modifier changes, from the hidSystemState source, where macOS
        // keeps the cmd the wheel left held. A release alone isn't what the key
        // sends, and the pair is what clears it.
        private static func letGoOfCommand() {
            let source = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                let cmd = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Command), keyDown: down)
                cmd?.type = .flagsChanged
                cmd?.flags = down ? .maskCommand : []
                cmd?.post(tap: .cghidEventTap)
            }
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

        static func press(_ key: Int, with flags: CGEventFlags, to pid: pid_t) {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: down)
                event?.flags = flags
                event?.postToPid(pid)
            }
        }

        private static func typePiece(_ units: [UniChar], to pid: pid_t) {
            guard !units.isEmpty else { return }
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                // No modifiers, whatever is held, so the text never reads as a shortcut.
                event?.flags = []
                event?.postToPid(pid)
            }
        }

        private static func post(_ type: CGEventType, at point: CGPoint, button: CGMouseButton = .left) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)?.post(tap: .cghidEventTap)
        }
    }
#endif
