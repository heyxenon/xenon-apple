#if os(macOS)
    import AppKit

    // Elements reads the window in front through the Accessibility API and keeps
    // what it listed. Its refs (e1, e2, …) name the elements until the next read.
    @MainActor
    final class Elements {
        struct Element {
            let ref: String
            let ax: AXUIElement
            let kind: String
            let label: String
            let press: Bool
            let edit: Bool
            let scroll: Bool
        }

        struct Reading: Equatable {
            let inFront: String
            let elements: [String]

            var json: [String: Any] { ["in_front": inFront, "elements": elements] }

            // shows is whether the text is in the window's name or an element's
            // line, ignoring case.
            func shows(_ text: String) -> Bool {
                if inFront.localizedCaseInsensitiveContains(text) {
                    return true
                }
                return elements.contains { $0.localizedCaseInsensitiveContains(text) }
            }
        }

        // mostElements bounds one screen, so a huge list or document can't flood the model.
        static let mostElements = 1_500
        private static let deepest = 40
        private static let longestLabel = 120

        // latest is the latest screen's elements, in ref order.
        private var latest: [Element] = []

        // meant is the app the latest screen read, so tools act where the model looked.
        private var meant: pid_t?

        // stepping is true while do takes its steps, which take no picture: do takes one at the end.
        var stepping = false

        // shown is the latest screen, as the model saw it.
        private(set) var shown: Reading?

        // Tools makes one at launch, before the main actor is involved.
        nonisolated init() {}

        // read reads the window in front and keeps its elements as the latest screen.
        func read() throws -> Reading {
            let window = try FrontWindow()
            meant = window.pid
            var found: [Element] = []
            visit(window.element, depth: 0, within: window.frame, into: &found)
            latest = found
            let reading = Reading(inFront: "“\(window.title)” — \(window.app)", elements: found.map { line($0) })
            shown = reading
            return reading
        }

        // settled reads again until the window stops changing, for at most a
        // second and a half, so a tool returns the screen its action led to.
        func settled() async throws -> Reading {
            var screen = try read()
            for _ in 0..<10 {
                try await Task.sleep(for: .milliseconds(150))
                let again = try read()
                if again == screen {
                    return again
                }
                screen = again
            }
            return screen
        }

        // look notes what it can't get in screen_error, so a failed look never fails a done action.
        func look(did: String?, checked: String? = nil, read: (() async throws -> Reading)? = nil, before: Reading? = nil) async -> [String:
            Any]
        {
            var result: [String: Any] = [:]
            result["did"] = did
            result["checked"] = checked
            var missing: [String] = []
            do {
                let screen = try await (read ?? { try await self.settled() })()
                result.merge(screen.json) { $1 }
                if let before {
                    result["checked"] = screen == before ? "no visible change" : "the screen changed"
                }
            } catch {
                missing.append("no elements: \(error.localizedDescription)")
            }
            if !stepping {
                do {
                    result["picture"] = try await target().picture()
                } catch {
                    missing.append("no picture: \(error.localizedDescription)")
                }
            }
            if !missing.isEmpty {
                result["screen_error"] = missing.joined(separator: "; ")
            }
            return result
        }

        // target is the window the tools act on: the focused window of the app of
        // the latest screen while it has one, else the window in front.
        func target() throws -> FrontWindow {
            if let meant, let window = try? FrontWindow(app: meant) {
                return window
            }
            return try FrontWindow()
        }

        // waitFor reads the screen every half second until the text is on it, for
        // at most the 15 seconds that wait_for's description promises.
        func waitFor(_ text: String) async throws -> Reading {
            let until = ContinuousClock.now + .seconds(15)
            while true {
                let screen = try read()
                if screen.shows(text) {
                    return screen
                }
                if ContinuousClock.now >= until {
                    throw ToolError(word: "tools.text_didnt_appear", ["text": text])
                }
                try await Task.sleep(for: .milliseconds(500))
            }
        }

        // find takes a ref, or else an element's label on the latest screen: the
        // whole label first, then part of it, ignoring case.
        func find(_ target: String) throws -> Element {
            if let element = latest.first(where: { $0.ref == target }) {
                return element
            }
            if Self.isRef(target) {
                throw ToolError(word: "tools.not_on_latest_screen", ["target": target])
            }
            if let element = latest.first(where: { $0.label.caseInsensitiveCompare(target) == .orderedSame }) {
                return element
            }
            if let element = latest.first(where: { $0.label.localizedCaseInsensitiveContains(target) }) {
                return element
            }
            throw ToolError(word: "tools.not_on_screen", ["target": target])
        }

        // isRef is whether the text is written as a ref, such as e12.
        nonisolated static func isRef(_ text: String) -> Bool {
            text.hasPrefix("e") && Int(text.dropFirst()) != nil
        }

        private func visit(_ element: AXUIElement, depth: Int, within window: CGRect, into found: inout [Element]) {
            guard depth < Self.deepest, found.count < Self.mostElements else { return }
            let label = oneLine(element.shownText)
            let role = element.string(kAXRoleAttribute)
            let press = element.actions.contains(kAXPressAction)
            let edit = element.canSet(kAXValueAttribute) && role != kAXScrollBarRole
            let scroll = role == kAXScrollAreaRole
            let useful = !label.isEmpty || press || edit || scroll
            if useful, let frame = element.frame, frame.intersects(window) {
                let kind = element.string(kAXRoleDescriptionAttribute) ?? ""
                let ref = "e\(found.count + 1)"
                found.append(Element(ref: ref, ax: element, kind: kind, label: label, press: press, edit: edit, scroll: scroll))
            }
            for child in element.children {
                visit(child, depth: depth + 1, within: window, into: &found)
            }
        }

        // line reads as "e3 button “OK” invoke".
        private func line(_ element: Element) -> String {
            var parts = [element.ref, element.kind]
            if !element.label.isEmpty {
                parts.append("“\(element.label)”")
            }
            var accepts: [String] = []
            if element.press {
                accepts.append("invoke")
            }
            if element.edit {
                accepts.append("edit")
            }
            if element.scroll {
                accepts.append("scroll")
            }
            if !accepts.isEmpty {
                parts.append(accepts.joined(separator: ","))
            }
            return parts.joined(separator: " ")
        }

        private func oneLine(_ text: String) -> String {
            let line = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            return String(line.prefix(Self.longestLabel))
        }
    }

    // FrontWindow is the focused window of the app in front. When that's xenon,
    // it's the app just behind, since the person is likely asking from xenon.
    struct FrontWindow {
        let pid: pid_t
        let app: String
        let element: AXUIElement
        let title: String
        let frame: CGRect

        // init reads the focused window of app, or of the app in front.
        @MainActor
        init(app: pid_t? = nil) throws {
            guard let pid = app ?? frontApp() else {
                throw ToolError(word: "tools.no_window_to_read")
            }
            let app = AXUIElementCreateApplication(pid)
            // Chrome and Electron apps only build their accessibility tree when asked.
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "An app"
            guard let window = app.element(kAXFocusedWindowAttribute) else {
                throw ToolError(word: "tools.no_window_to_read")
            }
            self.pid = pid
            self.app = name
            self.element = window
            self.title = window.string(kAXTitleAttribute) ?? ""
            self.frame = window.frame ?? .zero
        }

        // point turns x and y, each 0 to 1000 across the window, into a place on
        // the screen.
        func point(x: Int, y: Int) throws -> CGPoint {
            guard (0...1000).contains(x), (0...1000).contains(y) else {
                throw ToolError(word: "tools.xy_range")
            }
            return CGPoint(x: frame.minX + frame.width * Double(x) / 1000, y: frame.minY + frame.height * Double(y) / 1000)
        }
    }

    @MainActor
    private func frontApp() -> pid_t? {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard front == getpid() else { return front }
        // The window list runs front to back; layer 0 holds the normal windows.
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows {
            let pid = window[kCGWindowOwnerPID as String] as? pid_t
            if window[kCGWindowLayer as String] as? Int == 0, let pid, pid != getpid() {
                return pid
            }
        }
        return nil
    }
#endif
