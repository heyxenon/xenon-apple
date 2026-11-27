#if os(macOS)
import AppKit

// focus_window brings an open window to the front, so the other tools act on it.
struct FocusWindow: Tool {
    let name = "focus_window"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let name = args["window"] as? String else {
            throw ToolError("window is missing.")
        }
        var window = try find(name)
        let app = AXUIElementCreateApplication(window.app.processIdentifier)
        if window.onOtherSpace {
            // macOS moves to a Space with the app's windows when the app comes to the front.
            try await Input.front(app)
            window = try find(window.title)
        }
        guard let element = window.element else {
            throw ToolError("“\(window.title)” is on another Space. Ask the person to switch to it.")
        }
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        try await Input.front(element)
        // The app is in front now; its window in front must be this one.
        guard let focused = app.element(kAXFocusedWindowAttribute), CFEqual(focused, element) else {
            throw ToolError("“\(window.title)” didn't come to the front. Ask the person to click it, then try again.")
        }
        return try await elements.settled().json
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
        throw ToolError("No open window called \(name). See list_windows.")
    }
}
#endif
