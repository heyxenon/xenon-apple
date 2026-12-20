import Foundation

// Tool is one tool this app runs. Go describes it to the model, in
// core/libxenon/tools/catalogue/<size>/<name>.jsonc.
protocol Tool {
    var name: String { get }

    // needs is what the tool can't run without; Tools checks it first.
    var needs: [Access] { get }

    // run returns the tool's result, or throws if it can't run.
    @MainActor func run(_ args: [String: Any]) async throws -> [String: Any]
}

extension Tool {
    var needs: [Access] { [] }
}

// Tools are the tools this app offers, one per line in alphabetical order.
enum Tools {
    #if os(macOS) && STORE
        // The store Mac acts on nothing of its own. It has only Go's calls that
        // read the folders the person chose, which the model never sees as tools.
        private static let all: [any Tool] = [ListChosen(), ListFolder(), OpenFile(), PickPhoto()]
    #elseif os(macOS)
        private static let elements = Elements()
        private static let all: [any Tool] = [
            DeviceState(),
            Do(elements: elements),
            Drag(elements: elements),
            FocusWindow(elements: elements),
            ListApps(),
            ListWindows(),
            LockScreen(),
            Media(),
            OpenApp(elements: elements),
            PressKey(elements: elements),
            ReadScreen(elements: elements),
            RunCommand(),
            RunShortcut(),
            Scroll(elements: elements),
            Tap(elements: elements),
            TapAt(elements: elements),
            TypeText(elements: elements),
            WaitFor(elements: elements),
            Zoom(elements: elements),
        ]
    #else
        private static let all: [any Tool] = [
            AddEvent(),
            AddReminder(),
            DeviceState(),
            FindContacts(),
            ListEvents(),
            ListReminders(),
            RunShortcut(),
            Vibrate(),
            WhereAmI(),
        ]
    #endif

    #if os(macOS) && STORE
        static let names: [String] = []
    #else
        static var names: [String] { all.map(\.name) }
    #endif

    @MainActor
    static func run(_ name: String, _ args: [String: Any], gate: Gate) async throws -> [String: Any] {
        guard let tool = all.first(where: { $0.name == name }) else {
            throw ToolError(word: "tools.no_tool", ["name": name])
        }
        try gate.require(tool.needs)
        return try await tool.run(args)
    }
}

struct ToolError: LocalizedError {
    let errorDescription: String?

    init(_ description: String) {
        errorDescription = description
    }

    // A word for Go, as the apps say Go's errors, e.g. {"word":"bluetooth.off","args":{}}.
    init(word: String, _ args: [String: String] = [:]) {
        self.init(json(["word": word, "args": args]))
    }
}

// json is value as JSON for Go, or {} when it isn't JSON.
func json(_ value: Any) -> String {
    guard JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value) else { return "{}" }
    return String(decoding: data, as: UTF8.self)
}
