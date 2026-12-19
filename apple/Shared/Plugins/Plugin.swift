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
    let code: String?
    let prompt: String?
    let on: Bool
    let ran: String?
    let problem: String?
    let next: String?  // when its next schedule comes, while it is on
    let review: String?  // stands for what the review before On shows; Go turns it on only if unchanged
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

    var lastRan: Date? { ran.flatMap(goDate) }
    var nextRun: Date? { next.flatMap(goDate) }
}

extension Plugin.When {
    // Each trigger says its own state, so two screen triggers differ.
    var said: String {
        switch (on, state) {
        case ("run", _): Words.Plugins.onRun
        case ("reply", _): Words.Plugins.onReply
        case ("notice", _): Words.Plugins.onNotice
        case ("notice_removed", _): Words.Plugins.onNoticeRemoved
        case ("power", "plugged"): Words.Plugins.onPowerPlugged
        case ("power", "unplugged"): Words.Plugins.onPowerUnplugged
        case ("power", "low"): Words.Plugins.onPowerLow
        case ("power", _): Words.Plugins.onPowerOkay
        case ("screen", "locked"): Words.Plugins.onScreenLocked
        case ("screen", _): Words.Plugins.onScreenUnlocked
        case ("place", "enter"): Words.Plugins.onPlaceEnter
        case ("place", _): Words.Plugins.onPlaceExit
        case ("bluetooth", "connected"): Words.Plugins.onBluetoothConnected
        case ("bluetooth", _): Words.Plugins.onBluetoothGone
        case ("focus", "on"): Words.Plugins.onFocusOn
        case ("focus", _): Words.Plugins.onFocusOff
        case ("signal", _): Words.Plugins.onSignal
        case ("presence", "came"): Words.Plugins.onPresenceCame
        case ("presence", _): Words.Plugins.onPresenceWent
        case ("motion", _): Words.Plugins.onMotion
        default: Words.Plugins.onTime  // a schedule has no on
        }
    }

    var icon: String {
        if at != nil { return "clock" }
        switch on {
        case "notice", "notice_removed": return "notifications"
        case "screen": return "lock"
        case "power": return "battery"
        case "place": return "pin"
        case "presence": return "devices"
        default: return "plugins"
        }
    }
}

extension Plugin {
    // What the person must look at, in the order a row says it.
    enum Fix {
        case permission(Access)
        case failed
    }

    // Only a place needs a permission here, and it needs Always.
    func fix(here: Bool) -> Fix? {
        if here, when.contains(where: { $0.on == "place" }), !Access.locationAlways.granted {
            return .permission(.locationAlways)
        }
        return problem == nil ? nil : .failed
    }

    var icon: String { when.first?.icon ?? "plugins" }

    var triggers: String { when.map(\.said).joined(separator: " · ") }
}

extension Date {
    var short: String { formatted(date: .numeric, time: .shortened) }
}

// The "plugins.everywhere" call: Pause all, and each device's plugins, this
// device first; a device that is away is not listed.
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

    var when: Date? { goDate(at) }
}

// Go writes a time as RFC 3339, with fractional seconds unless they are zero.
private let goTime = (
    fractional: ISO8601DateFormatter([.withInternetDateTime, .withFractionalSeconds]),
    whole: ISO8601DateFormatter([.withInternetDateTime])
)

extension ISO8601DateFormatter {
    fileprivate convenience init(_ options: ISO8601DateFormatter.Options) {
        self.init()
        formatOptions = options
    }
}

private func goDate(_ text: String) -> Date? {
    goTime.fractional.date(from: text) ?? goTime.whole.date(from: text)
}
