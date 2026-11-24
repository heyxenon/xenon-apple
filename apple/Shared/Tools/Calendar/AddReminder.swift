#if os(iOS)
import EventKit

// add_reminder adds a reminder that alerts at its time to the default list,
// after the person allows it.
struct AddReminder: Tool {
    let name = "add_reminder"
    let needs = [Access.reminders]

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let title = args["title"] as? String else {
            throw ToolError("title is missing.")
        }
        guard let start = localTime.date(from: args["start"] as? String ?? "") else {
            throw ToolError("start must look like 2026-11-02 15:30.")
        }
        guard await allowed("Add the reminder “\(title)” at \(localTime.string(from: start))?") else {
            throw ToolError("The person didn't allow the reminder.")
        }
        let store = EKEventStore()
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = store.defaultCalendarForNewReminders()
        reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: start)
        reminder.addAlarm(EKAlarm(absoluteDate: start))
        try store.save(reminder, commit: true)
        return ["title": title, "start": localTime.string(from: start)]
    }
}
#endif
