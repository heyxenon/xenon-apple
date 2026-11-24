#if os(macOS)
import Foundation

// A zsh login shell in xenon's workspace folder, stopped after two minutes.
struct RunCommand: Tool {
    let name = "run_command"
    private let limit = Duration.seconds(120)
    private let mostPrinted = 8_000

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let command = args["command"] as? String else {
            throw ToolError("command is missing.")
        }
        let files = FileManager.default
        let workspace = URL.applicationSupportDirectory.appending(path: "Xenon/workspace")
        try files.createDirectory(at: workspace, withIntermediateDirectories: true)
        // A file, not a pipe: a command that prints a lot can't fill it and stall.
        let log = files.temporaryDirectory.appending(path: UUID().uuidString)
        files.createFile(atPath: log.path, contents: nil)
        defer { try? files.removeItem(at: log) }

        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/zsh")
        shell.arguments = ["-lc", command]
        shell.currentDirectoryURL = workspace
        shell.standardInput = FileHandle.nullDevice
        let printed = try FileHandle(forWritingTo: log)
        shell.standardOutput = printed
        shell.standardError = printed
        let finished = try await shell.run(stoppingAfter: limit)

        var output = String(decoding: try Data(contentsOf: log), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if output.count > mostPrinted {
            // The end is where errors and results usually are.
            output = "…" + output.suffix(mostPrinted)
        }
        guard finished else {
            throw ToolError("Stopped after two minutes. It printed: \(output)")
        }
        return ["exit_code": shell.terminationStatus, "output": output]
    }
}

extension Process {
    // run starts the process and waits for it to exit, stopping it after
    // limit. It returns false if it had to stop it.
    func run(stoppingAfter limit: Duration) async throws -> Bool {
        let started = ContinuousClock.now
        let stop = Task {
            try await Task.sleep(for: limit)
            terminate()
        }
        defer { stop.cancel() }
        try await withCheckedThrowingContinuation { (exited: CheckedContinuation<Void, Error>) in
            terminationHandler = { _ in exited.resume() }
            do {
                try run()
            } catch {
                exited.resume(throwing: error)
            }
        }
        return ContinuousClock.now - started < limit
    }
}
#endif
