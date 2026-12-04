import AppIntents

// "Talk to xenon": "Hey Siri, talk to xenon", the Action button or a Vocal
// Shortcut opens xenon talking, as iOS lets "Hey xenon" listen only while
// xenon is open. Siri reads these words at build time, so they're here, not
// in common/words.
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to xenon"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: Voice.talkAsked, object: nil)
        return .result()
    }
}

struct TalkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkIntent(), phrases: ["Talk to \(.applicationName)"], shortTitle: "Talk to xenon", systemImageName: "mic")
    }
}
