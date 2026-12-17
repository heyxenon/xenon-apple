#if os(macOS)
    // list_windows lists the open windows: title, app, whether it's minimized, and
    // whether it's on another Space, where focus_window brings it here first.
    struct ListWindows: Tool {
        let name = "list_windows"
        let needs = [Access.accessibility]

        func run(_: [String: Any]) -> [String: Any] {
            var windows: [[String: Any]] = []
            for window in OpenWindow.all() {
                windows.append([
                    "title": window.title,
                    "app": window.app.localizedName ?? "",
                    "minimized": window.minimized,
                    "on_other_space": window.onOtherSpace,
                ])
            }
            return ["windows": windows]
        }
    }
#endif
