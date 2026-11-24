#if os(macOS)
import AppKit

// type types into the focused element of the app in front, as key presses.
struct TypeText: Tool {
    let name = "type"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let text = args["text"] as? String else {
            throw ToolError("text is missing.")
        }
        let window = try FrontWindow()
        let app = AXUIElementCreateApplication(window.pid)
        guard let field = app.element(kAXFocusedUIElementAttribute) else {
            throw ToolError("Nothing has keyboard focus. Tap a text field first.")
        }
        try await Input.front(field)
        if args["clear"] as? Bool == true {
            AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
        }
        Input.type(text, to: window.pid)
        var screen = try await elements.settled().json
        screen["field"] = field.string(kAXValueAttribute) ?? ""
        return screen
    }
}
#endif
