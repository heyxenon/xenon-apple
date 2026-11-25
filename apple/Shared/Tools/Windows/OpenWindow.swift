#if os(macOS)
import AppKit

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
#endif
