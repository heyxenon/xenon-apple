import AppIntents

// The Shortcuts action Tell xenon, which sets off this device's plugins
// waiting for its signal, without opening xenon.
struct TellXenon: AppIntent {
    static let title = LocalizedStringResource("plugins.tell_xenon", table: "Words")
    static let description = IntentDescription(LocalizedStringResource("plugins.tell_xenon_about", table: "Words"))
    static let openAppWhenRun = false

    @Parameter(title: LocalizedStringResource("plugins.signal_name", table: "Words"))
    var signal: String

    @Parameter(title: LocalizedStringResource("plugins.signal_text", table: "Words"))
    var text: String?

    // The app's one device, static since an intent is Sendable and it isn't.
    @MainActor static weak var device: Device?

    @MainActor
    func perform() async throws -> some IntentResult {
        try await Self.device?.signal(signal, text: text)
        return .result()
    }
}

struct XenonShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TellXenon(), phrases: ["Tell \(.applicationName)"], shortTitle: LocalizedStringResource("plugins.tell_xenon", table: "Words"), systemImageName: "bolt")
    }
}
