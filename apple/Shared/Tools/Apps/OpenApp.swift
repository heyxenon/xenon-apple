#if os(macOS)
    import AppKit

    // open_app opens an app by its package or its name, and returns its
    // screen once it's in front.
    struct OpenApp: Tool {
        let name = "open_app"
        let needs = [Access.accessibility]
        let elements: Elements

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let wanted = args["app"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "app"])
            }
            guard let url = appURL(wanted) else {
                throw ToolError(word: "tools.no_app", ["name": wanted])
            }
            let app = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            // An app can take a few seconds to start and show its window.
            for _ in 0..<25 {
                if NSWorkspace.shared.frontmostApplication == app {
                    break
                }
                try await Task.sleep(for: .milliseconds(200))
            }
            return await elements.look(did: "Opened \(app.localizedName ?? wanted)")
        }

        // appURL finds the app by its package, the bundle id list_apps gives, or
        // else by its name, or by part of it.
        private func appURL(_ wanted: String) -> URL? {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: wanted) {
                return url
            }
            let apps = ListApps.installed()
            let names = apps.keys.sorted()
            let exact = names.first { $0.caseInsensitiveCompare(wanted) == .orderedSame }
            let partly = names.first { $0.localizedCaseInsensitiveContains(wanted) }
            guard let found = exact ?? partly else { return nil }
            return apps[found]
        }
    }
#endif
