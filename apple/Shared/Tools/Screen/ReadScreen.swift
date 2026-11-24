#if os(macOS)
// screen lists the window in front and its elements. It sends no picture: an
// app tool's result is JSON, which carries no image.
struct ReadScreen: Tool {
    let name = "screen"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_: [String: Any]) throws -> [String: Any] {
        try elements.read().json
    }
}
#endif
