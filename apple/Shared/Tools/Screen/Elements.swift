#if os(macOS)
import AppKit

// Elements reads the window in front through the Accessibility API and keeps
// what it listed. Its refs (e1, e2, …) name the elements until the next read.
@MainActor
final class Elements {
    struct Element {
        let ax: AXUIElement
        let kind: String
        let label: String
        let frame: CGRect
        let press: Bool
        let edit: Bool
        let scroll: Bool
    }

    struct View: Equatable {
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

    private var latest: [String: Element] = [:]

    // Tools makes one at launch, before the main actor is involved.
    nonisolated init() {}

    // read reads the window in front and keeps its elements as the latest screen.
    func read() throws -> View {
        let window = try FrontWindow()
        var found: [Element] = []
        visit(window.element, depth: 0, within: window.frame, into: &found)
        latest = [:]
        var lines: [String] = []
        for element in found {
            let ref = "e\(lines.count + 1)"
            latest[ref] = element
            lines.append(line(ref, element))
        }
        return View(inFront: "“\(window.title)” — \(window.app)", elements: lines)
    }

    // settled reads again until the window stops changing, for at most a
    // second and a half, so a tool returns the screen its action led to.
    func settled() async throws -> View {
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

    // waitFor reads the screen every half second until the text is on it, for
    // at most 15 seconds, as old xenon did.
    func waitFor(_ text: String) async throws -> View {
        let until = ContinuousClock.now + .seconds(15)
        while true {
            let screen = try read()
            if screen.shows(text) {
                return screen
            }
            if ContinuousClock.now >= until {
                throw ToolError("“\(text)” didn't appear within 15 seconds.")
            }
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    // ref is the text itself when it's a ref on the latest screen. Otherwise
    // the text is a label, looked up on the screen as it is now: the element
    // with that label, or else the first whose label holds it, ignoring case.
    func ref(for text: String) throws -> String {
        if latest[text] != nil {
            return text
        }
        _ = try read()
        let refs = (0..<latest.count).map { "e\($0 + 1)" }
        if let ref = refs.first(where: { latest[$0]!.label.caseInsensitiveCompare(text) == .orderedSame }) {
            return ref
        }
        if let ref = refs.first(where: { latest[$0]!.label.localizedCaseInsensitiveContains(text) }) {
            return ref
        }
        throw ToolError("Nothing called “\(text)” is on the screen.")
    }

    func find(_ ref: String) throws -> Element {
        guard let element = latest[ref] else {
            throw ToolError("There is no \(ref) on the latest screen. Read the screen again.")
        }
        return element
    }

    private func visit(_ element: AXUIElement, depth: Int, within window: CGRect, into found: inout [Element]) {
        guard depth < Self.deepest, found.count < Self.mostElements else { return }
        let label = oneLine(text(of: element))
        let role = element.string(kAXRoleAttribute)
        let press = element.actions.contains(kAXPressAction)
        let edit = element.canSet(kAXValueAttribute) && role != kAXScrollBarRole
        let scroll = role == kAXScrollAreaRole
        let useful = !label.isEmpty || press || edit || scroll
        if useful, let box = element.frame, box.intersects(window) {
            let kind = element.string(kAXRoleDescriptionAttribute) ?? ""
            found.append(Element(ax: element, kind: kind, label: label, frame: box, press: press, edit: edit, scroll: scroll))
        }
        for child in element.children {
            visit(child, depth: depth + 1, within: window, into: &found)
        }
    }

    // line reads as "e3 button “OK” invoke".
    private func line(_ ref: String, _ element: Element) -> String {
        var parts = [ref, element.kind]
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

    // text is the first of the element's title, description, value and
    // placeholder that it has.
    private func text(of element: AXUIElement) -> String {
        for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXPlaceholderValueAttribute] {
            if let text = element.string(name), !text.isEmpty {
                return text
            }
        }
        return ""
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

    @MainActor
    init() throws {
        guard let pid = frontApp() else {
            throw ToolError("No app is in front.")
        }
        let app = AXUIElementCreateApplication(pid)
        // Chrome and Electron apps only build their accessibility tree when asked.
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "An app"
        guard let window = app.element(kAXFocusedWindowAttribute) else {
            throw ToolError("\(name) has no window in front.")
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
            throw ToolError("x and y are 0 to 1000 across the window in front.")
        }
        return CGPoint(x: frame.minX + frame.width * Double(x) / 1000, y: frame.minY + frame.height * Double(y) / 1000)
    }
}

// OpenWindow is a window of an app in the Dock, minimized ones too.
struct OpenWindow {
    let app: NSRunningApplication
    let element: AXUIElement
    let title: String
    let minimized: Bool

    // all lists the open windows, xenon's own left out.
    @MainActor
    static func all() -> [OpenWindow] {
        var windows: [OpenWindow] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != getpid() {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            for window in ax.value(kAXWindowsAttribute) as? [AXUIElement] ?? [] {
                let title = window.string(kAXTitleAttribute) ?? ""
                let minimized = window.value(kAXMinimizedAttribute) as? Bool ?? false
                windows.append(OpenWindow(app: app, element: window, title: title, minimized: minimized))
            }
        }
        return windows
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

extension AXUIElement {
    func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    func string(_ attribute: String) -> String? {
        value(attribute) as? String
    }

    func element(_ attribute: String) -> AXUIElement? {
        value(attribute).map { $0 as! AXUIElement }
    }

    var children: [AXUIElement] {
        value(kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    var frame: CGRect? {
        guard let position = value(kAXPositionAttribute), let size = value(kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        return CGRect(origin: origin, size: extent)
    }

    var actions: [String] {
        var names: CFArray?
        AXUIElementCopyActionNames(self, &names)
        return names as? [String] ?? []
    }

    func canSet(_ attribute: String) -> Bool {
        var settable = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(self, attribute as CFString, &settable)
        return settable.boolValue
    }
}
#endif
