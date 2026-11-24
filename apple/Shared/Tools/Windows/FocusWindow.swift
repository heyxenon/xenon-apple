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
        let window = try find(name)
        AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        try await Input.front(window.element)
        return try await elements.settled().json
    }

    // find takes part of a window's title, or its app's name.
    @MainActor
    private func find(_ name: String) throws -> OpenWindow {
        let windows = OpenWindow.all()
        if let byTitle = windows.first(where: { $0.title.localizedCaseInsensitiveContains(name) }) {
            return byTitle
        }
        if let byApp = windows.first(where: { ($0.app.localizedName ?? "").localizedCaseInsensitiveContains(name) }) {
            return byApp
        }
        throw ToolError("No open window called \(name). See list_windows.")
    }
}
#endif
