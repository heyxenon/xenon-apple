#if os(macOS)
import AppKit

// tap presses an element with its own action where it has one, else clicks
// its centre.
struct Tap: Tool {
    let name = "tap"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let ref = args["ref"] as? String else {
            throw ToolError("ref is missing.")
        }
        try await press(try elements.find(ref))
        return try await elements.settled().json
    }

    func press(_ element: Elements.Element) async throws {
        let pressed = element.press && AXUIElementPerformAction(element.ax, kAXPressAction as CFString) == .success
        if !pressed {
            try await Input.front(element.ax)
            try await Input.click(at: CGPoint(x: element.frame.midX, y: element.frame.midY))
        }
    }
}
#endif
