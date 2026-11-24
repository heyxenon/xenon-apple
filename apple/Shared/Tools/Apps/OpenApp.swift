#if os(macOS)
import AppKit

// open_app opens an app by its name, or else by part of it, and returns its
// screen once it's in front.
struct OpenApp: Tool {
    let name = "open_app"
    let needs = [Access.accessibility]
    let elements: Elements

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let wanted = args["app"] as? String else {
            throw ToolError("app is missing.")
        }
        let apps = ListApps.installed()
        let names = apps.keys.sorted()
        let exact = names.first { $0.caseInsensitiveCompare(wanted) == .orderedSame }
        let partly = names.first { $0.localizedCaseInsensitiveContains(wanted) }
        guard let found = exact ?? partly, let url = apps[found] else {
            throw ToolError("No app called \(wanted). See list_apps.")
        }
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        // An app can take a few seconds to start and show its window.
        for _ in 0..<25 {
            if NSWorkspace.shared.frontmostApplication == app {
                break
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        return try await elements.settled().json
    }
}
#endif
