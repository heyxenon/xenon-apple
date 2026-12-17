#if os(macOS)
    import AppKit

    // focus_window brings an open window to the front, so the other tools act on it.
    struct FocusWindow: Tool {
        let name = "focus_window"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let name = args["window"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "window"])
            }
            var window = try find(name)
            let app = AXUIElementCreateApplication(window.app.processIdentifier)
            if window.onOtherSpace {
                // macOS moves to a Space with the app's windows when the app comes to the front.
                try await Input.front(app)
                window = try find(window.title)
            }
            guard let element = window.element else {
                throw ToolError(word: "tools.other_space", ["title": window.title])
            }
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            try await Input.front(element)
            // The app is in front now; its window in front must be this one.
            guard let focused = app.element(kAXFocusedWindowAttribute), CFEqual(focused, element) else {
                throw ToolError(word: "tools.not_in_front", ["title": window.title])
            }
            return await elements.look(did: "Brought “\(window.title)” to the front")
        }

        // find takes a window's title, else part of it, else its app's name.
        @MainActor
        private func find(_ name: String) throws -> OpenWindow {
            let windows = OpenWindow.all()
            if let byTitle = windows.first(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) {
                return byTitle
            }
            if let byPartOfTitle = windows.first(where: { $0.title.localizedCaseInsensitiveContains(name) }) {
                return byPartOfTitle
            }
            if let byApp = windows.first(where: { ($0.app.localizedName ?? "").localizedCaseInsensitiveContains(name) }) {
                return byApp
            }
            throw ToolError(word: "tools.no_window_named", ["name": name])
        }
    }
#endif
