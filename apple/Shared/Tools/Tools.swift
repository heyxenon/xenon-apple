import Foundation

// Tool is one tool this app runs. Go describes it to the model, in
// shared/libxenon/tools/catalogue/<size>/<name>.jsonc.
protocol Tool {
    var name: String { get }

    // run returns the tool's result, or throws if it can't run.
    @MainActor func run(_ args: [String: Any]) async throws -> [String: Any]
}

// Tools are the tools this app offers, one per line in alphabetical order.
enum Tools {
    private static let all: [any Tool] = [
        DeviceState(),
    ]

    static var names: [String] { all.map(\.name) }

    @MainActor
    static func run(_ name: String, _ args: [String: Any]) async throws -> [String: Any] {
        guard let tool = all.first(where: { $0.name == name }) else {
            throw ToolError("There is no tool named \(name).")
        }
        return try await tool.run(args)
    }
}

struct ToolError: LocalizedError {
    let errorDescription: String?

    init(_ description: String) {
        errorDescription = description
    }
}
