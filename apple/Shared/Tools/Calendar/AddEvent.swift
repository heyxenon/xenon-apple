#if os(iOS)
import EventKit

// add_event adds the event to the default calendar, after the person allows it.
struct AddEvent: Tool {
    let name = "add_event"
    let needs = [Access.calendar]

    func run(_ args: [String: Any]) async throws -> [String: Any] {
        guard let title = args["title"] as? String else {
            throw ToolError("title is missing.")
        }
        guard let start = localTime.date(from: args["start"] as? String ?? "") else {
            throw ToolError("start must look like 2026-11-02 15:30.")
        }
        let minutes = args["minutes"] as? Int ?? 60
        guard await allowed("Add “\(title)” to the calendar at \(localTime.string(from: start)), for \(minutes) minutes?") else {
            throw ToolError("The person didn't allow the event.")
        }
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = start.addingTimeInterval(TimeInterval(minutes * 60))
        event.calendar = store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent)
        return ["title": title, "start": localTime.string(from: start), "minutes": minutes]
    }
}
#endif
