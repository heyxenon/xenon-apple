#if os(macOS)
import AppKit
import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    // xenon is the xenon shortcut, ⌥⇧Space.
    static let xenon = Self("xenon", initial: .init(.space, modifiers: [.option, .shift]))
}

// GlobalShortcut opens the quick-ask panel from any app when the person
// presses the xenon shortcut.
@MainActor
enum GlobalShortcut {
    private static var listening = false

    // How the shortcut reads, such as "⌥⇧Space"; the person can change it.
    static var shown: String {
        KeyboardShortcuts.getShortcut(for: .xenon)?.description ?? ""
    }

    // listen starts listening, once.
    static func listen(open: @escaping () -> Void) {
        guard !listening else { return }
        listening = true
        KeyboardShortcuts.onKeyUp(for: .xenon, action: open)
    }
}

// MenuBarLabel is xenon's icon in the menu bar. It stays for as long as xenon
// runs, window or no window, so it's where the panel and the shortcut start:
// opening the window takes the openWindow action, which only a view can get.
struct MenuBarLabel: View {
    let device: Device
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image("MenuBarIcon")
            .accessibilityLabel(Words.App.name)
            .task {
                AskPanel.setUp(device: device) {
                    openWindow(id: "xenon")
                    NSApp.activate()
                }
                GlobalShortcut.listen { AskPanel.show(typing: true) }
                WatchPanel.shared.setUp(device: device)
            }
    }
}
#endif
