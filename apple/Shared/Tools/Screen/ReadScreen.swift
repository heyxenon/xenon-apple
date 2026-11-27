#if os(macOS)
// screen lists the window in front and its elements, with a picture of it.
struct ReadScreen: Tool {
    let name = "screen"
    let needs = [Access.accessibility, Access.screenRecording]
    let elements: Elements

    func run(_: [String: Any]) async throws -> [String: Any] {
        var screen = try elements.read().json
        screen["picture"] = try await FrontWindow().picture()
        return screen
    }
}
#endif
