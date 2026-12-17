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
                let toX = args["to_x"] as? Int, let toY = args["to_y"] as? Int
            else {
                throw ToolError(word: "tools.drag_points_missing")
            }
            guard fromX != toX || fromY != toY else {
                throw ToolError(word: "tools.drag_same_point")
            }
            let seconds = args["seconds"] as? Double ?? 0.3
            guard (0.05...5).contains(seconds) else {
                throw ToolError(word: "tools.seconds_drag")
            }
            let window = try elements.target()
            let start = try window.point(x: fromX, y: fromY)
            let end = try window.point(x: toX, y: toY)
            try await Input.front(window.element)
            await Cursor.drag(from: start, to: end, seconds: seconds)
            try await Input.drag(from: start, to: end, seconds: seconds)
            return await elements.look(did: "Dragged from \(fromX), \(fromY) to \(toX), \(toY)")
        }
    }
#endif
