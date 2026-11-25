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
#else
import UIKit

// The Shortcuts app's x-callback-url runs the shortcut, after the person
// allows it, and calls back to xenon://shortcut/<id>/… with its text.
struct RunShortcut: Tool {
    let name = "run_shortcut"
    private let limit = Duration.seconds(60)

    // running names the one run the Shortcuts app may call back to, and
    // waiting is where its answer goes.
    @MainActor private static var running: UUID?
    @MainActor private static var waiting: CheckedContinuation<[String: Any], Error>?

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let shortcut = args["name"] as? String else {
            throw ToolError("name is missing.")
        }
        // Claimed before the first await, so no other run starts while this one asks.
        guard Self.running == nil else {
            throw ToolError("Another shortcut is still running.")
        }
        let id = UUID()
        Self.running = id
        defer { Self.running = nil }
        guard await allowed("Run the shortcut “\(shortcut)”?") else {
            throw ToolError("The person didn't allow the shortcut “\(shortcut)”.")
        }
        var query = [URLQueryItem(name: "name", value: shortcut)]
        if let input = args["input"] as? String {
            query += [URLQueryItem(name: "input", value: "text"), URLQueryItem(name: "text", value: input)]
        }
        for answer in ["success", "error", "cancel"] {
            query.append(URLQueryItem(name: "x-\(answer)", value: "xenon://shortcut/\(id.uuidString)/\(answer)"))
        }
        var link = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        link.queryItems = query
        guard await UIApplication.shared.open(link.url!) else {
            throw ToolError("The Shortcuts app isn't on this phone.")
        }
        let timeout = Task {
            try await Task.sleep(for: limit)
            Self.finish(.failure(ToolError("The shortcut didn't finish within a minute.")))
        }
        defer { timeout.cancel() }
        return try await withCheckedThrowingContinuation { Self.waiting = $0 }
    }

    // returned takes the Shortcuts app's call back to
    // xenon://shortcut/<id>/<answer>, and ignores one for any other run.
    @MainActor
    static func returned(_ url: URL) {
        // xenon://shortcut/<id>/<answer> has pathComponents ["/", id, answer].
        let path = url.pathComponents
        guard url.host == "shortcut", path.count == 3, path[1] == running?.uuidString else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String {
            query.first { $0.name == name }?.value ?? ""
        }
        switch path[2] {
        case "success":
            finish(.success(["output": value("result")]))
        case "cancel":
            finish(.failure(ToolError("The shortcut was cancelled.")))
        default:
            finish(.failure(ToolError("The shortcut failed: \(value("errorMessage"))")))
        }
    }

    @MainActor
    private static func finish(_ result: Result<[String: Any], Error>) {
        waiting?.resume(with: result)
        waiting = nil
    }
}
#endif
