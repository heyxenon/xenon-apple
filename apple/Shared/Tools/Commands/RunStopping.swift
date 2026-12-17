#if os(macOS)
    import Foundation
    import Subprocess
    import System

    // runStopping runs a program and waits for it to end. The program runs in a
    // session of its own, so a stop, past limit or when the calling task is
    // cancelled, reaches everything it started:
    // SIGTERM to them all, then SIGKILL two seconds later. What it prints, errors
    // too, goes to a file, which a program that prints a lot can't fill and stall on.
    func runStopping(_ path: String, _ arguments: [String], in folder: URL? = nil, printingTo file: FileDescriptor, limit: Duration)
        async throws -> TerminationStatus
    {
        var options = PlatformOptions()
        options.createSession = true
        options.teardownSequence = [.gracefulShutDown(toProcessGroup: true, allowedDurationToNextStep: .seconds(2))]
        let running = Task {
            try await Subprocess.run(
                .path(FilePath(path)),
                arguments: Arguments(arguments),
                workingDirectory: folder.map { FilePath($0.path) },
                platformOptions: options,
                output: .fileDescriptor(file, closeAfterSpawningProcess: false),
                error: .combinedWithOutput
            ).terminationStatus
        }
        // Cancelling the run is what stops the program.
        let timeout = Task {
            try await Task.sleep(for: limit)
            running.cancel()
        }
        defer { timeout.cancel() }
        return try await withTaskCancellationHandler {
            try await running.value
        } onCancel: {
            running.cancel()
        }
    }

    extension TerminationStatus {
        // stopped is whether the program ended on the signals a stop sends.
        var stopped: Bool {
            self == .signaled(SIGTERM) || self == .signaled(SIGKILL)
        }
    }

    extension FileDescriptor {
        // create makes an empty file to write to.
        static func create(_ url: URL) throws -> FileDescriptor {
            try open(FilePath(url.path), .writeOnly, options: [.create, .truncate], permissions: .ownerReadWrite)
        }
    }
#endif
