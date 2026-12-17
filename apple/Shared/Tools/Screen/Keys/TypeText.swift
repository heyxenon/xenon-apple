#if os(macOS)
    import AppKit

    // type posts keys, which every app takes, and sets the field's value only when
    // the field stayed as it was, so the text never lands twice.
    struct TypeText: Tool {
        let name = "type"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let text = args["text"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "text"])
            }
            let window = try elements.target()
            let app = AXUIElementCreateApplication(window.pid)
            guard let field = app.element(kAXFocusedUIElementAttribute), takesText(field) else {
                throw ToolError(word: "tools.no_text_field")
            }
            try await Input.front(field)
            await Cursor.type(at: field.frame.map { CGPoint(x: $0.midX, y: $0.midY) })
            let clear = args["clear"] as? Bool == true
            if clear {
                AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString)
            }
            let before = field.string(kAXValueAttribute)
            Input.type(text, to: window.pid)
            var held = try await landed(field, before)
            if let now = held, now == before {
                AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, (now + text) as CFString)
                held = try await landed(field, before)
            }
            let checked = held.map { "the field holds “\(String($0.suffix(200)))”" }
            return await elements.look(did: "Typed “\(text)”", checked: checked)
        }

        // landed reads the field until it changes, for up to 1.5 s: a slow app takes posted keys late.
        private func landed(_ field: AXUIElement, _ before: String?) async throws -> String? {
            for _ in 0..<15 {
                let held = field.string(kAXValueAttribute)
                if held == nil || held != before {
                    return held
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            return field.string(kAXValueAttribute)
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
