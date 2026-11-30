import UserNotifications

// A notice Go posts, with its buttons and reply box; the person's answer goes
// back to the plugin that posted it, if any.
struct Notice: Decodable {
    let id: String
    let plugin: String?
    let title: String
    let text: String
    let buttons: [String]?
    let reply: String? // the reply box's hint; no box without one
}

private let replyAction = "reply" // a button's action is its index

// A plugin's notice goes back to Go; the others are the gate's.
extension Device: UNUserNotificationCenterDelegate {
    @MainActor
    func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if isNotice(response.notification) {
            answered(response)
        } else {
            await gate.tapped(response.notification.request.identifier)
        }
    }

    // The gate's notifications come only while xenon isn't in front.
    func userNotificationCenter(_: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        isNotice(notification) ? [.banner, .list] : []
    }
}

private func isNotice(_ notification: UNNotification) -> Bool {
    notification.request.content.userInfo["notice"] != nil
}

extension Device {
    @MainActor
    func show(_ notice: Notice) async {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.text
        content.userInfo = ["plugin": notice.plugin ?? "", "notice": notice.id, "buttons": notice.buttons ?? []]
        content.categoryIdentifier = notice.id
        setCategory(UNNotificationCategory(identifier: notice.id, actions: actions(notice), intentIdentifiers: [], options: .customDismissAction))
        await showNotification(content, as: notice.id)
    }

    // Tapping the notice itself only opens xenon; any answer, or closing it,
    // ends its category.
    @MainActor
    func answered(_ response: UNNotificationResponse) {
        let info = response.notification.request.content.userInfo
        noticeCategories = noticeCategories.filter { $0.identifier != response.notification.request.identifier }
        UNUserNotificationCenter.current().setNotificationCategories(noticeCategories)
        guard let plugin = info["plugin"] as? String, !plugin.isEmpty else { return }
        var answer = ["plugin": plugin]
        let buttons = info["buttons"] as? [String] ?? []
        if let typed = response as? UNTextInputNotificationResponse {
            answer["text"] = typed.userText
        } else if let index = Int(response.actionIdentifier), buttons.indices.contains(index) {
            answer["button"] = buttons[index]
        } else {
            return
        }
        Task { try? await xenon?.runInBackground("plugin.answer", answer) }
    }

    // Categories are set only here, on the main actor, so two notices can't
    // race to register theirs.
    @MainActor
    private func setCategory(_ category: UNNotificationCategory) {
        noticeCategories.insert(category)
        UNUserNotificationCenter.current().setNotificationCategories(noticeCategories)
    }

    private func actions(_ notice: Notice) -> [UNNotificationAction] {
        var actions = (notice.buttons ?? []).enumerated().map { UNNotificationAction(identifier: String($0.offset), title: $0.element) }
        if let hint = notice.reply {
            actions.append(UNTextInputNotificationAction(identifier: replyAction, title: Words.Plugins.reply, textInputButtonTitle: Words.Plugins.reply, textInputPlaceholder: hint))
        }
        return actions
    }
}
