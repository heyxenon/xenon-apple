#if os(macOS)
import Foundation

// The shortcuts command, after the person allows it.
struct RunShortcut: Tool {
    let name = "run_shortcut"
    private let limit = Duration.seconds(60)

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let shortcut = args["name"] as? String else {
            throw ToolError("name is missing.")
        }
        guard await allowed("Run the shortcut “\(shortcut)”?") else {
            throw ToolError("The person didn't allow the shortcut “\(shortcut)”.")
        }
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let output = folder.appending(path: "output.txt")

        var arguments = ["run", shortcut, "--output-path", output.path, "--output-type", "public.plain-text"]
        if let input = args["input"] as? String {
            let given = folder.appending(path: "input.txt")
            try input.write(to: given, atomically: true, encoding: .utf8)
            arguments += ["--input-path", given.path]
        }
        let shortcuts = Process()
        shortcuts.executableURL = URL(filePath: "/usr/bin/shortcuts")
        shortcuts.arguments = arguments
        let errors = Pipe()
        shortcuts.standardError = errors
        guard try await shortcuts.run(stoppingAfter: limit) else {
            throw ToolError("The shortcut didn't finish within a minute.")
        }
        guard shortcuts.terminationStatus == 0 else {
            let reason = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw ToolError("The shortcut failed: \(reason.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        let text = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        return ["output": text.trimmingCharacters(in: .whitespacesAndNewlines)]
    }
}
#endif
