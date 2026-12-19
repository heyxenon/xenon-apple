import ActivityKit
import AppIntents

// The Live Activity shown while another device types on this iPhone, which
// the app starts and the widget extension draws.
struct TypingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {}

    let device: String  // as people call it
}

// Stop on the Live Activity, which iOS runs in the app, where Go is.
struct StopTyping: LiveActivityIntent {
    static let title = LocalizedStringResource("common.stop", table: "Words")

    #if WIDGET
        func perform() async throws -> some IntentResult { .result() }
    #else
        @Dependency private var held: HeldDevice

        @MainActor
        func perform() async throws -> some IntentResult {
            held.device.stopControl()
            return .result()
        }
    #endif
}
