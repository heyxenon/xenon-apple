#if os(macOS)
import AppKit

// type types into the focused element of the app in front, as key presses.
struct TypeText: Tool {
    let name = "type"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let text = args["text"] as? String else {
            throw ToolError(word: "tools.missing", ["name": "text"])
        }
        let window = try FrontWindow()
        let app = AXUIElementCreateApplication(window.pid)
        guard let field = app.element(kAXFocusedUIElementAttribute), takesText(field) else {
            throw ToolError(word: "tools.no_text_field")
        }
        try await Input.front(field)
        await Cursor.type(at: field.frame.map { CGPoint(x: $0.midX, y: $0.midY) })
        if args["clear"] as? Bool == true {
            AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
        }
        Input.type(text, to: window.pid)
        var screen = try await elements.settled().json
        screen["field"] = field.string(kAXValueAttribute) ?? ""
        return screen
    }

    // takesText is whether typing goes into the element: a text field, a text
    // area or a combo box, or anything else whose text can be set. A focused
    // window or button doesn't take it.
    private func takesText(_ element: AXUIElement) -> Bool {
        if let role = element.string(kAXRoleAttribute), [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) {
            return true
        }
        return element.canSet(kAXValueAttribute) && element.string(kAXValueAttribute) != nil
    }
}
#endif
