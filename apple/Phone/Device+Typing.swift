import ActivityKit
import UserNotifications

let typingNotice = "typing"  // the fallback notification's id, category and Stop action
private let typingCategory = UNNotificationCategory(
    identifier: typingNotice, actions: [UNNotificationAction(identifier: typingNotice, title: Words.Common.stop)],
    intentIdentifiers: [])

// A buddy usually types in another app, so the banner inside xenon isn't
// enough: a Live Activity says it outside, or a notification where iOS won't
// start one, such as while xenon is in the back.
extension Device {
    @MainActor
    func showTyping(was before: ControlView) {
        let typing = typingKeyboard(control)
        guard typing != typingKeyboard(before) else { return }
        Task {
            await endTyping()
            if let typing {
                await startTyping(shownName(of: typing))
            }
        }
    }

    private func typingKeyboard(_ view: ControlView) -> String? {
        (view.controlling ?? []).first { !$0.busy.isEmpty }?.device
    }

    @MainActor
    private func startTyping(_ device: String) async {
        let state = ActivityContent(state: TypingAttributes.ContentState(), staleDate: nil)
        if (try? Activity.request(attributes: TypingAttributes(device: device), content: state)) != nil {
            return
        }
        let content = UNMutableNotificationContent()
        content.title = Words.Control.controllingThisIphone(device)
        content.categoryIdentifier = typingNotice
        content.interruptionLevel = .timeSensitive
        noticeCategories.insert(typingCategory)
        UNUserNotificationCenter.current().setNotificationCategories(noticeCategories)
        _ = await showNotification(content, as: typingNotice)
    }

    private func endTyping() async {
        for activity in Activity<TypingAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [typingNotice])
    }
}
