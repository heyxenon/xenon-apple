#if os(macOS)
    import AppKit

    // OpenWindow is a window of an app in the Dock, minimized ones too. A window on
    // another Space has no element: Accessibility only sees the current Space.
    struct OpenWindow {
        let app: NSRunningApplication
        let element: AXUIElement?
        let title: String
        let minimized: Bool

        var onOtherSpace: Bool { element == nil }

        // all lists the open windows, xenon's own left out.
        @MainActor
        static func all() -> [OpenWindow] {
            let here = onThisSpace()
            return here + onOtherSpaces(besides: here)
        }

        @MainActor
        private static func onThisSpace() -> [OpenWindow] {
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

        // onOtherSpaces lists the windows the window server has off screen that
        // Accessibility didn't list; minimized windows and hidden apps' windows are
        // off screen too, but Accessibility lists those. Titles need Screen
        // Recording, and a window without one is left out.
        @MainActor
        private static func onOtherSpaces(besides here: [OpenWindow]) -> [OpenWindow] {
            let listed = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            var windows: [OpenWindow] = []
            for info in listed {
                guard info[kCGWindowLayer as String] as? Int == 0,
                    info[kCGWindowIsOnscreen as String] as? Bool != true,
                    let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                    let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                    let title = info[kCGWindowName as String] as? String, !title.isEmpty
                else { continue }
                let seen = here.contains { $0.app == app && $0.title == title }
                if !seen {
                    windows.append(OpenWindow(app: app, element: nil, title: title, minimized: false))
                }
            }
            return windows
        }
    }
#endif
