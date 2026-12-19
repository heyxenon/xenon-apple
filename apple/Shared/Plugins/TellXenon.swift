import AppIntents

// The Shortcuts action Tell xenon, which sets off this device's plugins
// waiting for its signal, without opening xenon. The store build has no plugins.
#if !STORE
    struct TellXenon: AppIntent {
        static let title = LocalizedStringResource("plugins.tell_xenon", table: "Words")
        static let description = IntentDescription(LocalizedStringResource("plugins.tell_xenon_about", table: "Words"))
        static let openAppWhenRun = false

        @Parameter(title: LocalizedStringResource("plugins.signal_name", table: "Words"))
        var signal: String

        @Parameter(title: LocalizedStringResource("plugins.signal_text", table: "Words"))
        var text: String?

        @Dependency private var held: HeldDevice

        @MainActor
        func perform() async throws -> some IntentResult {
            try await held.device.signal(signal, text: text)
            return .result()
        }
    }
#endif

// The app's device, for the intent, which must be Sendable: a main-actor
// class is, and the device is used only there.
@MainActor
final class HeldDevice: Sendable {
    let device: Device

    init(_ device: Device) {
        self.device = device
    }
}

// The app's shortcuts, all in one, as an app may list them only once.
struct XenonShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        #if !STORE
            AppShortcut(
                intent: TellXenon(), phrases: ["Tell \(.applicationName)"],
                shortTitle: LocalizedStringResource("plugins.tell_xenon", table: "Words"), systemImageName: "bolt")
        #endif
        #if os(iOS)
            AppShortcut(intent: TalkIntent(), phrases: ["Talk to \(.applicationName)"], shortTitle: "Talk to xenon", systemImageName: "mic")
        #endif
    }
}
