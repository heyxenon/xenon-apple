#if os(macOS)
// do takes several steps in one call. Each step but wait_for is the tool of
// the same name, given its one argument; tap takes a ref or a label.
struct Do: Tool {
    let name = "do"
    let needs = [Access.accessibility]
    let elements: Elements

    // run takes the steps in order. A failed step ends the run, and the screen
    // comes back with what failed.
    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let steps = args["steps"] as? [[String: Any]] else {
            throw ToolError("steps is missing.")
        }
        // Each step reads the screen again, which numbers its refs anew, so the
        // refs the tap steps name are looked up first, on the screen the model read.
        var tapTargets: [Int: Elements.Element] = [:]
        for (index, step) in steps.enumerated() {
            if let ref = step["tap"] as? String, isRef(ref) {
                tapTargets[index] = try elements.find(ref)
            }
        }
        for (index, step) in steps.enumerated() {
            guard let kind = step.keys.first, let value = step[kind] as? String else {
                throw ToolError("Step \(index + 1) has no action.")
            }
            do {
                try await take(kind, value, tapping: tapTargets[index])
            } catch {
                var screen = try await elements.settled().json
                screen["failure"] = "Step \(index + 1), \(kind): \(error.localizedDescription)"
                return screen
            }
        }
        return try await elements.settled().json
    }

    // take takes one step. A tap step taps the element its ref named, or else
    // the one its label names now.
    private func take(_ kind: String, _ value: String, tapping element: Elements.Element?) async throws {
        switch kind {
        case "tap":
            let tap = Tap(elements: elements)
            if let element {
                try await tap.press(element)
            } else {
                try await tap.press(elements.element(labelled: value))
            }
            _ = try await elements.settled()
        case "type":
            _ = try await TypeText(elements: elements).run(["text": value])
        case "press_key":
            _ = try await PressKey(elements: elements).run(["key": value])
        case "scroll":
            _ = try await Scroll(elements: elements).run(["direction": value])
        case "open_app":
            _ = try await OpenApp(elements: elements).run(["app": value])
        case "focus_window":
            _ = try await FocusWindow(elements: elements).run(["window": value])
        case "wait_for":
            _ = try await elements.waitFor(value)
        default:
            throw ToolError("\(kind) is not a step on the Mac.")
        }
    }

    private func isRef(_ text: String) -> Bool {
        text.hasPrefix("e") && Int(text.dropFirst()) != nil
    }
}
#endif
