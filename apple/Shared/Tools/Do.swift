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
                throw ToolError(word: "tools.missing", ["name": "steps"])
            }
            // Each step reads the screen again, which numbers its refs anew, so the
            // refs the tap steps name are looked up first, on the screen the model read.
            var tapTargets: [Int: Elements.Element] = [:]
            for (index, step) in steps.enumerated() {
                if let ref = step["tap"] as? String, Elements.isRef(ref) {
                    tapTargets[index] = try elements.find(ref)
                }
            }
            // The steps are meant for the app in front now, or the one an open_app
            // or focus_window step brings forward. Another app that comes forward,
            // by the person or by a step, stops the run before it acts there.
            var front = try? FrontWindow()
            for (index, step) in steps.enumerated() {
                guard let kind = step.keys.first, let value = step[kind] as? String else {
                    throw ToolError(word: "tools.step_no_action", ["step": String(index + 1)])
                }
                let now = try? FrontWindow()
                if now?.pid != front?.pid {
                    return try await stopped("Step \(index + 1) stopped: \(now?.app ?? "another app") came to the front.")
                }
                do {
                    try await take(kind, value, tapping: tapTargets[index])
                } catch {
                    return try await stopped("Step \(index + 1), \(kind): \(error.localizedDescription)")
                }
                if kind == "open_app" || kind == "focus_window" {
                    front = try? FrontWindow()
                }
            }
            return await elements.look(did: "Took all \(steps.count) steps")
        }

        // stopped ends the run early: the screen as it is, with what stopped it.
        private func stopped(_ failure: String) async throws -> [String: Any] {
            var screen = await elements.look(did: nil)
            screen["failure"] = failure
            return screen
        }

        // take takes one step. A tap step taps the element its ref named, or else
        // the one its label names on the screen the step before left.
        @MainActor
        private func take(_ kind: String, _ value: String, tapping element: Elements.Element?) async throws {
            elements.stepping = true
            defer { elements.stepping = false }
            switch kind {
            case "tap":
                let tap = Tap(elements: elements)
                try await tap.press(element ?? elements.find(value))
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
                throw ToolError(word: "tools.not_mac_step", ["kind": kind])
            }
        }
    }
#endif
