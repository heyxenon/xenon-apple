import Foundation

// An entry of the "plugins" call and event: a program xenon wrote to run on
// this device. Code uses only its tools; a plugin that thinks has a prompt
// instead. problem is why its last run failed.
struct Plugin: Decodable, Identifiable, Equatable {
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
    struct When: Decodable, Equatable {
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

// The "plugins.everywhere" call: Pause all, and each device's plugins, this
// device first; an away device lists none.
struct Everywhere: Decodable {
    var paused: Bool
    let devices: [DevicePlugins]
}

struct DevicePlugins: Decodable, Identifiable {
    let device: String
    let online: Bool
    let plugins: [Plugin]
    let problem: String?
    var id: String { device }
}

// One run of a plugin, from "plugin.runs": outcome is ran, late, skipped,
// failed or refused, and why says why it wasn't on time or didn't run.
struct Ran: Decodable {
    let at: String
    let outcome: String
    let tools: [String]?
    let why: String?

    var when: Date? { goTime.date(from: at) }
}

// Go writes a time as RFC 3339 with fractional seconds.
private let goTime: ISO8601DateFormatter = {
    let format = ISO8601DateFormatter()
    format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return format
}()
