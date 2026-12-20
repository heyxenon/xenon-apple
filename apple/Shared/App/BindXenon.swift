import Foundation
import Xenon

// Calls into Go, by name with JSON in and out.
extension BindXenon {
    // gomobile's error pointer doesn't import as throwing.
    func call(_ name: String, args: String) throws -> String {
        var error: NSError?
        let result = call(name, args: args, error: &error)
        if let error {
            throw error
        }
        return result
    }

    // Some calls read a lot or reach another device, so they run off the main
    // thread.
    func callInBackground<Answer: Decodable>(_ name: String, _ args: some Encodable) async throws -> Answer {
        let json = String(decoding: try JSONEncoder().encode(args), as: UTF8.self)
        let answer = try await Task.detached { try self.call(name, args: json) }.value
        return try JSONDecoder().decode(Answer.self, from: Data(answer.utf8))
    }

    func callInBackground<Answer: Decodable>(_ name: String) async throws -> Answer {
        try await callInBackground(name, [String: String]())
    }

    // For calls that answer {}.
    func runInBackground(_ name: String, _ args: some Encodable) async throws {
        let _: Empty = try await callInBackground(name, args)
    }

    func runInBackground(_ name: String) async throws {
        try await runInBackground(name, [String: String]())
    }

    private struct Empty: Decodable {}
}

#if STORE
    // Only Go built with the store tag has Store, so a store build can't link the full library.
    private let storeLibrary = BindStore
#endif
