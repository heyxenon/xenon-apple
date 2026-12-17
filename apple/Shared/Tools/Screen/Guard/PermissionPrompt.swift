#if os(macOS)
    import AppKit

    // PermissionPrompt keeps the tools that act off the system's permission
    // prompts: a click or a key there could give xenon access the person never
    // gave it. Reading them is fine.
    @MainActor
    enum PermissionPrompt {
        // The agents that ask the person: permission alerts, password sheets and
        // Touch ID sheets, by bundle id and by window owner name, since not every
        // agent shows up as a running app.
        private static let askerBundles: Set<String> = [
            "com.apple.UserNotificationCenter",
            "com.apple.SecurityAgent",
            "com.apple.LocalAuthentication.UIAgent",
        ]
        private static let askerNames: Set<String> = ["UserNotificationCenter", "SecurityAgent", "coreautha"]
        private static let settings = "com.apple.systempreferences"

        // refuseIfShowing fails while a permission prompt is on screen, or while
        // target, the element about to be acted on, is in System Settings and
        // about xenon. It follows target rather than the app in front, since the
        // tools act on the app behind xenon when xenon is in front.
        static func refuseIfShowing(acting target: AXUIElement) throws {
            if promptOnScreen() || settingsShowXenon(acting: target) {
                throw ToolError(word: "tools.permission_prompt")
            }
        }

        private static func promptOnScreen() -> Bool {
            let modalPanelLevel = Int(CGWindowLevelForKey(.modalPanelWindow))
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            for window in windows {
                let owner = window[kCGWindowOwnerName as String] as? String ?? ""
                let pid = window[kCGWindowOwnerPID as String] as? pid_t ?? 0
                let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
                if askerNames.contains(owner) || askerBundles.contains(bundle ?? "") {
                    return true
                }
                // A window at or above the level system alerts use, from something
                // that isn't a known app, is taken for a prompt. The window server's
                // own menu bar is up there too, and isn't one.
                let layer = window[kCGWindowLayer as String] as? Int ?? 0
                if bundle == nil && owner != "Window Server" && layer >= modalPanelLevel {
                    return true
                }
            }
            return false
        }

        // settingsShowXenon is whether target is in System Settings and about
        // xenon: the element itself names xenon, or its window's title, a heading,
        // or plain text in it does, as in a sheet asking to allow something for
        // xenon. A pane that only lists xenon in its rows stays usable.
        private static func settingsShowXenon(acting target: AXUIElement) -> Bool {
            var pid: pid_t = 0
            AXUIElementGetPid(target, &pid)
            guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == settings else { return false }
            let xenon = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
            if target.shownText.localizedCaseInsensitiveContains(xenon) {
                return true
            }
            let windows = AXUIElementCreateApplication(pid).value(kAXWindowsAttribute) as? [AXUIElement] ?? []
            return windows.contains { window in
                let title = window.string(kAXTitleAttribute) ?? ""
                return title.localizedCaseInsensitiveContains(xenon) || namesPlainly(xenon, in: window, insideActionable: false, depth: 0)
            }
        }

        // namesPlainly is whether a heading, or text the person can't act on,
        // shows the name, under element. Text in a list row or a button is part
        // of something the person can act on, so it doesn't count.
        private static func namesPlainly(_ name: String, in element: AXUIElement, insideActionable: Bool, depth: Int) -> Bool {
            let role = element.string(kAXRoleAttribute)
            let actionable = insideActionable || element.actions.contains(kAXPressAction) || role == kAXRowRole || role == kAXCellRole
            let plain = role == "AXHeading" || (role == kAXStaticTextRole && !actionable)
            if plain && element.shownText.localizedCaseInsensitiveContains(name) {
                return true
            }
            guard depth < 30 else { return false }
            return element.children.contains { namesPlainly(name, in: $0, insideActionable: actionable, depth: depth + 1) }
        }
    }
#endif
