#if os(macOS)
import AppKit

// allowed asks the person, in a stock alert, whether a tool may go ahead.
@MainActor
func allowed(_ question: String) async -> Bool {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = question
    alert.addButton(withTitle: "Allow")
    alert.addButton(withTitle: "Don't Allow")
    return alert.runModal() == .alertFirstButtonReturn
}
#endif
