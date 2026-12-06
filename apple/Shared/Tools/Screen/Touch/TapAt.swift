#if os(macOS)
import AppKit

// tap_at clicks a place in the window in front, read off a screenshot.
struct TapAt: Tool {
    let name = "tap_at"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let x = args["x"] as? Int, let y = args["y"] as? Int else {
            throw ToolError(word: "tools.xy_missing")
        }
        let seconds = args["seconds"] as? Double ?? 0
        guard (0...5).contains(seconds) else {
            throw ToolError(word: "tools.seconds_5")
        }
        let window = try FrontWindow()
        let point = try window.point(x: x, y: y)
        try await Input.front(window.element)
        await Cursor.tap(at: point, holding: seconds)
        try await Input.click(at: point, holding: seconds, right: args["right"] as? Bool == true)
        return try await elements.settled().json
    }
}
#endif
