import SwiftUI
import UserNotifications

// Gate checks that a tool has what it needs. It never waits: it asks the
// person, or leaves a notification when xenon isn't in front, and fails at
// once. The model tries again once the person taps Continue.
@Observable
final class Gate: NSObject, UNUserNotificationCenterDelegate {
    // missing is what the last tool lacked, for the Continue button.
    private(set) var missing: [Access] = []

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    @MainActor
    func require(_ needs: [Access]) throws {
        let lacking = needs.filter { !$0.granted }
        missing = lacking
        guard !lacking.isEmpty else { return }
        let what = lacking.map(\.what).joined(separator: " and ")
        Task {
            if inFront {
                await lacking[0].ask()
            } else {
                await notify(lacking[0].needs, as: "access")
            }
        }
        throw ToolError("xenon needs \(what). Ask the person to allow it, then tap Continue.")
    }

    func continued() {
        missing = []
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    func notify(_ title: String, as id: String) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    // Tapping the notification brings xenon to the front, which asks; a
    // question waits in the window, which may be closed on the Mac.
    @MainActor
    func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.notification.request.identifier == "question" {
            #if os(macOS)
            AskPanel.openMain()
            #endif
        } else {
            await missing.first?.ask()
        }
    }
}

@MainActor
var inFront: Bool {
    #if os(macOS)
    NSApplication.shared.isActive
    #else
    UIApplication.shared.applicationState == .active
    #endif
}
