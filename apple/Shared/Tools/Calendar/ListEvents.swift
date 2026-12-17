#if os(iOS)
    import EventKit

    struct ListEvents: Tool {
        let name = "list_events"
        let needs = [Access.calendar]

        func run(_ args: [String: Any]) -> [String: Any] {
            let days = args["days"] as? Int ?? 7
            let store = EKEventStore()
            let now = Date.now
            let until = Calendar.current.date(byAdding: .day, value: days, to: now)!
            let found = store.events(matching: store.predicateForEvents(withStart: now, end: until, calendars: nil))
            var events: [[String: Any]] = []
            for event in found.sorted(by: { $0.startDate < $1.startDate }) {
                events.append([
                    "title": event.title ?? "",
                    "start": localTime.string(from: event.startDate),
                    "end": localTime.string(from: event.endDate),
                    "all_day": event.isAllDay,
                ])
            }
            return ["events": events]
        }
    }
#endif
