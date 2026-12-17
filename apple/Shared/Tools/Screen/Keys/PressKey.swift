#if os(macOS)
    import AppKit

    // press_key presses a key, or a shortcut written as cmd+shift+s, in the app
    // in front.
    struct PressKey: Tool {
        let name = "press_key"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let given = args["key"] as? String, !given.isEmpty else {
                throw ToolError(word: "tools.missing", ["name": "key"])
            }
            var parts = given.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
            // A key of "+" alone splits into nothing, so it's named as given.
            let key = parts.popLast() ?? given
            guard let code = Input.keys[key] else {
                throw ToolError(word: "tools.no_key", ["key": key])
            }
            var flags: CGEventFlags = []
            for part in parts {
                guard let flag = Input.modifiers[part] else {
                    throw ToolError(word: "tools.no_modifier", ["modifier": part])
                }
                flags.insert(flag)
            }
            let window = try elements.target()
            try await Input.front(window.element)
            Cursor.key(given)
            Input.press(code, with: flags, to: window.pid)
            return await elements.look(did: "Pressed \(given)")
        }
    }
#endif
