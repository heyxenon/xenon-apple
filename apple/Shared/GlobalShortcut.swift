#if os(macOS)
import AppKit
import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    // xenon is the xenon shortcut, ⌥⇧Space.
    static let xenon = Self("xenon", initial: .init(.space, modifiers: [.option, .shift]))
}

// GlobalShortcut brings xenon's window to the front from any app when the
// person presses the xenon shortcut. The chat focuses its message box on the
// same shortcut, with .onGlobalKeyboardShortcut.
@MainActor
enum GlobalShortcut {
    private static var listening = false

    // listen starts listening, once; open brings the window forward.
    static func listen(open: @escaping () -> Void) {
        guard !listening else { return }
        listening = true
        KeyboardShortcuts.onKeyUp(for: .xenon, action: open)
    }
}

// MenuBarLabel is xenon's icon in the menu bar. It stays for as long as xenon
// runs, window or no window, so it's where the shortcut starts: opening the
// window takes the openWindow action, which only a view can get.
struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image("MenuBarIcon")
            .accessibilityLabel(Words.App.name)
            .task {
                GlobalShortcut.listen {
                    openWindow(id: "xenon")
                    NSApp.activate()
                }
            }
    }
}
#endif
