#if os(macOS)
import Foundation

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
