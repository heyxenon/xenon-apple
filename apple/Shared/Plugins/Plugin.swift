import Foundation

// An entry of the "plugins" call and event: a program xenon wrote to run on
// this device. Code uses only its tools; a plugin that thinks has a prompt
// instead. problem is why its last run failed.
struct Plugin: Decodable, Identifiable {
    let name: String
    let title: String
    let about: String
    let when: [When]
    let tools: [String]?
    let prompt: String?
    let on: Bool
    let ran: String?
    let problem: String?
    var id: String { name }

    // One thing that sets it off: a schedule, at, or what it is on, as
    // plugins/README.md says.
    struct When: Decodable {
        let at: String?
        let on: String?
        let state: String?
        let words: [String]?
        let name: String?
        let lat: Double?
        let lon: Double?
        let metres: Double?
    }

    var lastRan: Date? { ran.flatMap(goTime.date(from:)) }
}

// Go writes a time as RFC 3339 with fractional seconds.
private let goTime: ISO8601DateFormatter = {
    let format = ISO8601DateFormatter()
    format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return format
}()
