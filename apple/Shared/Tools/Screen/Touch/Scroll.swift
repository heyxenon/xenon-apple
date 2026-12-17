#if os(macOS)
    import AppKit

    // scroll turns the wheel at the centre of the window in front.
    struct Scroll: Tool {
        let name = "scroll"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            let direction = args["direction"] as? String ?? ""
            let window = try elements.target()
            let centre = CGPoint(x: window.frame.midX, y: window.frame.midY)
            try await Input.front(window.element)
            await Cursor.scroll(at: centre, direction: direction)
            try Input.scroll(direction, at: centre)
            return await elements.look(did: "Scrolled \(direction)")
        }
    }
#endif
