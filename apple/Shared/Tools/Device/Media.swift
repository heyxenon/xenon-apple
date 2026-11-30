#if os(macOS)
import AppKit
import IOKit.hidsystem

// media presses the Mac's own play, next or previous key, which reaches
// whichever app plays. The Mac has one key for play and pause.
struct Media: Tool {
    let name = "media"
    let needs = [Access.accessibility]

    func run(_ args: [String: Any]) throws -> [String: Any] {
        let keys = ["play": NX_KEYTYPE_PLAY, "pause": NX_KEYTYPE_PLAY, "next": NX_KEYTYPE_NEXT, "previous": NX_KEYTYPE_PREVIOUS]
        guard let given = args["do"] as? String, let key = keys[given] else {
            throw ToolError("do is one of play, pause, next or previous.")
        }
        press(key)
        return [:]
    }

    // A media key is a system-defined event, NX_SUBTYPE_AUX_CONTROL_BUTTONS,
    // with the key and whether it's down in data1.
    private func press(_ key: Int32) {
        for (flags, state) in [(0xa00, 0xa), (0xb00, 0xb)] {
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)), timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: Int(key) << 16 | state << 8, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
#endif
