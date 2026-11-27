#if os(macOS)
import AppKit

// drag drags from one place in the window in front to another, each 0 to
// 1000 across it.
struct Drag: Tool {
    let name = "drag"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let fromX = args["from_x"] as? Int, let fromY = args["from_y"] as? Int,
              let toX = args["to_x"] as? Int, let toY = args["to_y"] as? Int else {
            throw ToolError("from_x, from_y, to_x and to_y are needed.")
        }
        guard fromX != toX || fromY != toY else {
            throw ToolError("A drag needs two different points.")
        }
        let seconds = args["seconds"] as? Double ?? 0.3
        guard (0.05...5).contains(seconds) else {
            throw ToolError("seconds is 0.05 to 5.")
        }
        let window = try FrontWindow()
        let start = try window.point(x: fromX, y: fromY)
        let end = try window.point(x: toX, y: toY)
        try await Input.front(window.element)
        await Cursor.drag(from: start, to: end, seconds: seconds)
        try await Input.drag(from: start, to: end, seconds: seconds)
        return try await elements.settled().json
    }
}
#endif
