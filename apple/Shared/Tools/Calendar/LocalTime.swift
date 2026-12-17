#if os(iOS)
    import Foundation

    // localTime reads and writes times as the calendar and reminder tools give
    // them, 2026-11-02 15:30, in this device's time zone.
    let localTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
#endif
