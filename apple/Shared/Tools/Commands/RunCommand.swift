#if os(macOS)
    import Foundation
    import System

    // A zsh login shell in xenon's folder, where files sent to this Mac arrive,
    // stopped with everything it started after two minutes.
    struct RunCommand: Tool {
        let name = "run_command"
        private let limit = Duration.seconds(120)
        private let mostPrinted = 8_000

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let command = args["command"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "command"])
            }
            let files = FileManager.default
            // Go keeps the xenon folder in the network folder the app gives it.
            let folder = Device.folder.appending(path: "network/xenon")
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            let log = files.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? files.removeItem(at: log) }
            let printed = try FileDescriptor.create(log)
            defer { try? printed.close() }
            let status = try await runStopping("/bin/zsh", ["-lc", command], in: folder, printingTo: printed, limit: limit)

            var output = String(decoding: try Data(contentsOf: log), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if output.count > mostPrinted {
                // The end is where errors and results usually are.
                output = "…" + output.suffix(mostPrinted)
            }
            if status.stopped {
                throw ToolError(word: "tools.command_timeout", ["output": output])
            }
            guard case .exited(let code) = status else {
                throw ToolError(word: "tools.command_crashed", ["status": "\(status)", "output": output])
            }
            return ["exit_code": code, "output": output]
        }
    }
#endif
