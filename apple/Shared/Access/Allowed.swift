#if os(macOS)
    import AppKit

    // allowed asks the person, in a stock alert, whether a tool may go ahead.
    @MainActor
    func allowed(_ question: String) async -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = question
        alert.addButton(withTitle: Words.Common.allow)
        alert.addButton(withTitle: Words.Common.dontAllow)
        return alert.runModal() == .alertFirstButtonReturn
    }
#else
    import UIKit

    // allowed asks the person, in a stock alert, whether a tool may go ahead.
    @MainActor
    func allowed(_ question: String) async -> Bool {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        // An alert shows over whatever is presented already, such as a sheet.
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        // One question at a time: an alert can't show over another.
        guard let screen = top, !(screen is UIAlertController) else { return false }
        return await withCheckedContinuation { answer in
            let alert = UIAlertController(title: question, message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: Words.Common.allow, style: .default) { _ in answer.resume(returning: true) })
            alert.addAction(UIAlertAction(title: Words.Common.dontAllow, style: .cancel) { _ in answer.resume(returning: false) })
            screen.present(alert, animated: true)
        }
    }
#endif
