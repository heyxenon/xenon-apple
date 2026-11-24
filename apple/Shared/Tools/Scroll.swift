#if os(macOS)
import AppKit

// scroll turns the wheel at the centre of the window in front.
struct Scroll: Tool {
    let name = "scroll"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        let window = try FrontWindow()
        try await Input.front(window.element)
        try Input.scroll(args["direction"] as? String ?? "", at: CGPoint(x: window.frame.midX, y: window.frame.midY))
        return try await elements.settled().json
    }
}
#endif
