#if os(macOS)
    import AppKit
    import IOKit.hidsystem

    // media presses the Mac's own play, next or previous key, which reaches
    // whichever app plays. The Mac has one key for play and pause, which toggles,
    // so pause is refused rather than maybe starting what was paused.
    struct Media: Tool {
        let name = "media"
        let needs = [Access.accessibility]

        func run(_ args: [String: Any]) throws -> [String: Any] {
            if args["do"] as? String == "pause" {
                throw ToolError(word: "tools.mac_play_only")
            }
            let keys = ["play": NX_KEYTYPE_PLAY, "next": NX_KEYTYPE_NEXT, "previous": NX_KEYTYPE_PREVIOUS]
            guard let given = args["do"] as? String, let key = keys[given] else {
                throw ToolError(word: "tools.media_do")
            }
            press(key)
            return [:]
        }

        // A media key is a system-defined event of the aux control buttons
        // subtype; data1 holds the key and whether it's down, as the flags do.
        private func press(_ key: Int32) {
            for state in [keyDown, keyUp] {
                let event = NSEvent.otherEvent(
                    with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)), timestamp: 0,
                    windowNumber: 0, context: nil, subtype: auxControlButtons, data1: Int(key) << 16 | state << 8, data2: -1)
                event?.cgEvent?.post(tap: .cghidEventTap)
            }
        }
    }

    private let auxControlButtons: Int16 = 8  // NX_SUBTYPE_AUX_CONTROL_BUTTONS
    private let keyDown = 0xa  // NX_KEYDOWN
    private let keyUp = 0xb  // NX_KEYUP
#endif
