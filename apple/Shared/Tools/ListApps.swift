#if os(macOS)
import Foundation

struct ListApps: Tool {
    let name = "list_apps"

    func run(_: [String: Any]) -> [String: Any] {
        let files = FileManager.default
        var apps = Set<String>()
        for folder in files.urls(for: .applicationDirectory, in: .allDomainsMask) {
            // Goes through subfolders such as Utilities, but not into the apps.
            let found = files.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants, .skipsHiddenFiles])
            while let url = found?.nextObject() as? URL {
                if url.pathExtension == "app" {
                    apps.insert(url.deletingPathExtension().lastPathComponent)
                }
            }
        }
        return ["apps": apps.sorted { $0.localizedStandardCompare($1) == .orderedAscending }]
    }
}
#endif
