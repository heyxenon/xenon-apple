#if os(macOS)
    import AppKit

    // tap presses an element, named by its ref or its label, with its own action
    // where it has one, else clicks its centre.
    struct Tap: Tool {
        let name = "tap"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let target = args["ref"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "ref"])
            }
            let element = try elements.find(target)
            let before = elements.shown
            try await press(element)
            return await elements.look(did: "Tapped \(element.ref) “\(element.label)”", before: before)
        }

        // press reads where the element is now, since the window may have changed
        // since the screen was read, then presses it.
        @MainActor
        func press(_ element: Elements.Element) async throws {
            guard let frame = element.ax.frame else {
                throw ToolError(word: "tools.element_gone", ["element": element.ref])
            }
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            if element.press {
                try PermissionPrompt.refuseIfShowing(acting: element.ax)
                await Cursor.tap(at: centre)
                guard AXUIElementPerformAction(element.ax, kAXPressAction as CFString) == .success else {
                    throw ToolError(word: "tools.press_failed", ["element": element.ref])
                }
                return
            }
            try await Input.front(element.ax)
            await Cursor.tap(at: centre)
            try await Input.click(at: centre)
        }
    }
#endif
