import SwiftUI
import UserNotifications

// Gate checks that a tool has what it needs, and holds the "Needs your OK"
// card Go shows while it asks the person for what's lacking.
@Observable
final class Gate {
    // card is Go's event "need": the access it asks for, until it hides it.
    private(set) var card: NeedCard?

    // Go reads the lacking accesses from this error and asks the person.
    @MainActor
    func require(_ needs: [Access]) throws {
        let lacking = needs.filter { !$0.granted }.map(\.what)
        guard !lacking.isEmpty else { return }
        let json = try JSONSerialization.data(withJSONObject: ["needs": lacking])
        throw ToolError(String(decoding: json, as: UTF8.self))
    }

    // Go's "granted" {"accesses":[…]}, answered for the accesses this app has.
    @MainActor
    func granted(_ accesses: [String]) throws -> [String: Any] {
        #if os(iOS)
            // macOS asks for each protected folder itself; an iPhone app has only its own.
            if accesses.contains("files") {
                throw ToolError(word: "tools.files_own_folder")
            }
        #endif
        var said: [String: Any] = [:]
        for access in Access.allCases where accesses.contains(access.what) {
            said[access.what] = access.granted
        }
        return said
    }

    // Go's "need" {"id","access"}, or {} once it stops asking.
    @MainActor
    func need(_ body: Data) {
        let shown = try? JSONDecoder().decode(Shown.self, from: body)
        card = shown.flatMap { shown in
            Access.allCases.first { $0.what == shown.access }.map { NeedCard(id: shown.id, access: $0) }
        }
        guard let card else {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["access"])
            return
        }
        if !inFront {
            Task { await notify(card.access.asked, as: "access") }
        }
    }

    func notify(_ title: String, as id: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        await showNotification(content, as: id)
    }

    // Tapping a notification brings xenon to the front, where the card or
    // question waits; on the Mac the window may be closed.
    @MainActor
    func tapped(_ id: String) {
        #if os(macOS)
            if id == "access" || id == "question" {
                AskPanel.openMain()
            }
        #endif
    }

    private struct Shown: Decodable {
        let id: String
        let access: String
    }
}

struct NeedCard {
    let id: String
    let access: Access
}

extension Access {
    // What the card asks for: the access's own sentence, or its name where that sentence is the general one.
    var asked: String { needs == Words.Access.needs ? title : needs }
}

// It answers false when notifications are off for xenon, which the OS asks
// the person about the first time.
@discardableResult
func showNotification(_ content: UNNotificationContent, as id: String) async -> Bool {
    let center = UNUserNotificationCenter.current()
    guard (try? await center.requestAuthorization(options: [.alert])) == true else { return false }
    return (try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))) != nil
}

@MainActor
var inFront: Bool {
    #if os(macOS)
        NSApplication.shared.isActive
    #else
        UIApplication.shared.applicationState == .active
    #endif
}
