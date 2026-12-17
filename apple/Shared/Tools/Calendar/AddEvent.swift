#if os(iOS)
    import EventKit

    // add_event adds the event to the default calendar, after the person allows it.
    struct AddEvent: Tool {
        let name = "add_event"
        let needs = [Access.calendar]

        func run(_ args: [String: Any]) async throws -> [String: Any] {
            guard let title = args["title"] as? String else {
                throw ToolError(word: "tools.missing", ["name": "title"])
            }
            guard let start = localTime.date(from: args["start"] as? String ?? "") else {
                throw ToolError(word: "tools.start_format")
            }
            let minutes = args["minutes"] as? Int ?? 60
            guard await allowed(Words.Tools.addEventAsk(minutes, title, localTime.string(from: start))) else {
                throw ToolError(word: "tools.event_refused")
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
