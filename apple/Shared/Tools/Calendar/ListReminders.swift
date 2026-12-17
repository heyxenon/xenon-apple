#if os(iOS)
    import EventKit

    struct ListReminders: Tool {
        let name = "list_reminders"
        let needs = [Access.reminders]

        func run(_ args: [String: Any]) async -> [String: Any] {
            let limit = args["limit"] as? Int ?? 10
            let store = EKEventStore()
            let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
            let found = await withCheckedContinuation { done in
                store.fetchReminders(matching: open) { done.resume(returning: $0 ?? []) }
            }
            let newest = found.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
            var reminders: [[String: Any]] = []
            for reminder in newest.prefix(limit) {
                var entry: [String: Any] = ["title": reminder.title ?? ""]
                if let components = reminder.dueDateComponents, let due = Calendar.current.date(from: components) {
                    entry["start"] = localTime.string(from: due)
                }
                reminders.append(entry)
            }
            return ["reminders": reminders]
        }
    }
#endif
