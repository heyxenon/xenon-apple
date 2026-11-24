#if os(macOS)
// list_windows lists the open windows: title, app and whether it's minimized.
// With Accessibility, xenon can operate every window it lists.
struct ListWindows: Tool {
    let name = "list_windows"
    let needs = [Access.accessibility]

    func run(_: [String: Any]) -> [String: Any] {
        var windows: [[String: Any]] = []
        for window in OpenWindow.all() {
            windows.append(["title": window.title, "app": window.app.localizedName ?? "", "minimized": window.minimized])
        }
        return ["windows": windows]
    }
}
#endif
