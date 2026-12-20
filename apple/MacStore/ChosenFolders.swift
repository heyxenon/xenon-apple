import SwiftUI
import UniformTypeIdentifiers

// The sandbox lets the store Mac read only the folders the person chose here.
// Bookmarks keep them chosen across launches, and each stays open until xenon quits.
private enum Chosen {
    private static let key = "chosenFolders"

    static var folders: [URL] = {
        let saved = UserDefaults.standard.array(forKey: key) as? [Data] ?? []
        let opened = saved.compactMap { bookmark -> URL? in
            var stale = false
            let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale)
            return url?.startAccessingSecurityScopedResource() == true ? url : nil
        }
        save(opened)  // renews stale bookmarks and drops folders that are gone
        return opened
    }()

    static func add(_ urls: [URL]) {
        for url in urls where !folders.contains(url) && url.startAccessingSecurityScopedResource() {
            folders.append(url)
        }
        save(folders)
    }

    static func remove(_ url: URL) {
        url.stopAccessingSecurityScopedResource()
        folders.removeAll { $0 == url }
        save(folders)
    }

    private static func save(_ urls: [URL]) {
        UserDefaults.standard.set(urls.compactMap { try? $0.bookmarkData(options: .withSecurityScope) }, forKey: key)
    }
}

// Permissions' Files row: the folders xenon may read, with Choose a folder.
struct ChosenFolders: View {
    @State private var folders = Chosen.folders

    var body: some View {
        LabeledContent {
            Button(Words.Permissions.chooseFolder, action: choose)
        } label: {
            Label {
                VStack(alignment: .leading) {
                    Text(Words.Permissions.files)
                    Text(Words.Permissions.filesFoldersAbout)
                        .font(.caption)
                        .foregroundStyle(Look.quiet)
                }
            } icon: {
                Image("document")
            }
        }
        ForEach(folders, id: \.self) { folder in
            LabeledContent(folder.lastPathComponent) {
                Button(Words.Common.remove) {
                    Chosen.remove(folder)
                    folders = Chosen.folders
                }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        Chosen.add(panel.urls)
        folders = Chosen.folders
    }
}

// Go's files.* calls, by which it reads files outside xenon's folder: core/libxenon/files/app.go.

struct ListChosen: Tool {
    let name = "files.folders"

    func run(_: [String: Any]) -> [String: Any] {
        ["folders": Chosen.folders.map(\.path)]
    }
}

struct ListFolder: Tool {
    let name = "files.list"

    func run(_ args: [String: Any]) throws -> [String: Any] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: URL(filePath: args["path"] as? String ?? ""), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        let files = try urls.map { url -> [String: Any] in
            let values = try url.resourceValues(forKeys: keys)
            var file: [String: Any] = [
                "name": url.lastPathComponent,
                "modified": (values.contentModificationDate ?? .distantPast).ISO8601Format(),
            ]
            if values.isDirectory == true {
                file["folder"] = true
            } else {
                file["bytes"] = values.fileSize ?? 0
            }
            return file
        }
        return ["files": files]
    }
}

// Go checked that the file is in a chosen folder, which is open already.
struct OpenFile: Tool {
    let name = "files.open"

    func run(_ args: [String: Any]) -> [String: Any] {
        let path = args["path"] as? String ?? ""
        return ["path": path, "name": URL(filePath: path).lastPathComponent]
    }
}

// send_files' "photo": the person picks one in the open panel.
struct PickPhoto: Tool {
    let name = "files.pick"

    func run(_: [String: Any]) throws -> [String: Any] {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else {
            throw ToolError("The person didn't pick a photo.")
        }
        return ["path": url.path, "name": url.lastPathComponent]
    }
}
