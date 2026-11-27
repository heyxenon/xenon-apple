#if os(macOS)
import AppKit

// allowed asks the person, in a stock alert, whether a tool may go ahead.
@MainActor
func allowed(_ question: LocalizedStringResource) async -> Bool {
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: question)
    alert.addButton(withTitle: String(localized: "Allow"))
    alert.addButton(withTitle: String(localized: "Don't Allow"))
    return alert.runModal() == .alertFirstButtonReturn
}
#else
import UIKit

// allowed asks the person, in a stock alert, whether a tool may go ahead.
@MainActor
func allowed(_ question: LocalizedStringResource) async -> Bool {
    let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
    // An alert shows over whatever is presented already, such as a sheet.
    var top = scene?.keyWindow?.rootViewController
    while let presented = top?.presentedViewController {
        top = presented
    }
    // One question at a time: an alert can't show over another.
    guard let screen = top, !(screen is UIAlertController) else { return false }
    return await withCheckedContinuation { answer in
        let alert = UIAlertController(title: String(localized: question), message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Allow"), style: .default) { _ in answer.resume(returning: true) })
        alert.addAction(UIAlertAction(title: String(localized: "Don't Allow"), style: .cancel) { _ in answer.resume(returning: false) })
        screen.present(alert, animated: true)
    }
}
#endif
