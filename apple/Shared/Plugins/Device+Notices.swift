import UserNotifications

// A notice Go posts, with its buttons and reply box; the person's answer goes
// back to Go, for the plugin that posted it or the reply it drafted.
struct Notice: Decodable {
    let id: String
    let plugin: String?
    let title: String
    let text: String
    let buttons: [String]?
    let reply: String? // the reply box's hint; no box without one
}

// No button's label is blank, so this is the reply box's alone.
private let replyAction = " "

extension Device {
    func show(_ notice: Notice) async {
        let content = UNMutableNotificationContent()
        content.title = Word.say(notice.title)
        content.body = Word.say(notice.text)
        content.userInfo = ["plugin": notice.plugin ?? "", "notice": notice.id]
        content.categoryIdentifier = await category(notice)
        await post(content, as: notice.id)
    }

    // Tapping the notice itself only opens xenon. A drafted reply's notice
    // has no plugin, yet Go sends the reply on its Send.
    func answered(_ response: UNNotificationResponse) {
        let info = response.notification.request.content.userInfo
        guard let plugin = info["plugin"] as? String, let notice = info["notice"] as? String else { return }
        var answer = ["plugin": plugin, "notice": notice]
        if let typed = response as? UNTextInputNotificationResponse {
            answer["text"] = typed.userText
        } else if response.actionIdentifier != UNNotificationDefaultActionIdentifier {
            answer["button"] = response.actionIdentifier
        } else {
            return
        }
        Task { try? await xenon?.runInBackground("plugin.answer", answer) }
    }

    // Notices with the same buttons and reply hint share a category, which
    // joins the ones registered already.
    private func category(_ notice: Notice) async -> String {
        let id = String(decoding: try! JSONEncoder().encode([notice.buttons ?? [], [notice.reply ?? ""]]), as: UTF8.self)
        let center = UNUserNotificationCenter.current()
        var known = await center.notificationCategories()
        if !known.contains(where: { $0.identifier == id }) {
            known.insert(UNNotificationCategory(identifier: id, actions: actions(notice), intentIdentifiers: []))
            center.setNotificationCategories(known)
        }
        return id
    }

    private func actions(_ notice: Notice) -> [UNNotificationAction] {
        // A button answers with its label as Go gave it, which may be a word.
        var actions = (notice.buttons ?? []).map { UNNotificationAction(identifier: $0, title: Word.say($0)) }
        if let hint = notice.reply {
            actions.append(UNTextInputNotificationAction(identifier: replyAction, title: Words.Plugins.reply, textInputButtonTitle: Words.Plugins.reply, textInputPlaceholder: hint))
        }
        return actions
    }
}
