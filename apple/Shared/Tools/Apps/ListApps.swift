#if os(macOS)
import Foundation

struct ListApps: Tool {
    let name = "list_apps"

    func run(_: [String: Any]) -> [String: Any] {
        ["apps": Self.installed().keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }]
    }

    // installed maps each app's name to where it is, in the Applications
    // folders and their subfolders such as Utilities.
    static func installed() -> [String: URL] {
        let files = FileManager.default
        var apps: [String: URL] = [:]
        for folder in files.urls(for: .applicationDirectory, in: .allDomainsMask) {
            // Goes through subfolders, but not into the apps.
            let found = files.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants, .skipsHiddenFiles])
            while let url = found?.nextObject() as? URL {
                let name = url.deletingPathExtension().lastPathComponent
                if url.pathExtension == "app" && apps[name] == nil {
                    apps[name] = url
                }
            }
        }
        return apps
    }
}
#endif
