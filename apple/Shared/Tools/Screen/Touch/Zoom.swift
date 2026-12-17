#if os(macOS)
    import AppKit

    // zoom zooms in or out at a place in the window in front, 0 to 1000 across it.
    struct Zoom: Tool {
        let name = "zoom"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let x = args["x"] as? Int, let y = args["y"] as? Int else {
                throw ToolError(word: "tools.xy_missing")
            }
            let direction = args["direction"] as? String
            guard direction == "in" || direction == "out" else {
                throw ToolError(word: "tools.direction_in_out")
            }
            let window = try elements.target()
            let point = try window.point(x: x, y: y)
            try await Input.front(window.element)
            // Zooming in spreads the fingers, as a pinch out does.
            await Cursor.pinch(at: point, out: direction == "in", seconds: CursorLook.zoom)
            Input.zoom(closer: direction == "in", at: point)
            return await elements.look(did: "Zoomed \(direction ?? "") at \(x), \(y)")
        }
    }
#endif
