#if os(macOS)
import AppKit

// press_key presses a key, or a shortcut written as cmd+shift+s, in the app
// in front.
struct PressKey: Tool {
    let name = "press_key"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        var parts = (args["key"] as? String ?? "").lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = parts.popLast(), let code = Input.keys[key] else {
            throw ToolError("That isn't a key xenon knows: a letter, a digit, F1 to F12, enter, tab, space, delete, esc, an arrow (left, right, up, down), home, end, pageup or pagedown.")
        }
        var flags: CGEventFlags = []
        for part in parts {
            guard let flag = Input.modifiers[part] else {
                throw ToolError("\(part) isn't a modifier: cmd, ctrl, alt and shift are.")
            }
            flags.insert(flag)
        }
        let window = try FrontWindow()
        try await Input.front(window.element)
        Input.press(code, with: flags, to: window.pid)
        return try await elements.settled().json
    }
}
#endif
