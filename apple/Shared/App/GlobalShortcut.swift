#if os(macOS)
    import AppKit
    import KeyboardShortcuts

    extension KeyboardShortcuts.Name {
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

        // Once, since each onKeyUp adds another handler.
        static func listen(open: @escaping () -> Void) {
            guard !listening else { return }
            listening = true
            KeyboardShortcuts.onKeyUp(for: .xenon, action: open)
        }
    }
#endif
