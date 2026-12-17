#if os(macOS)
    // wait_for returns the screen once the text is on it.
    struct WaitFor: Tool {
        let name = "wait_for"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let text = args["text"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "text"])
            }
            return try await elements.waitFor(text).json
        }
    }
#endif
