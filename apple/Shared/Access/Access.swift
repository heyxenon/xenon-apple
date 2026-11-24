#if os(macOS)
import AppKit

// Access is something a tool can't run without. On the Mac it's a switch in
// System Settings.
enum Access {
    case accessibility, screenRecording

    // what names it for the person, as in "Xenon needs Accessibility".
    var what: String {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        }
    }

    var granted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .screenRecording: CGPreflightScreenCaptureAccess()
        }
    }

    // ask lists xenon in the setting's pane, prompting the first time, and
    // opens the pane.
    @MainActor
    func ask() async {
        let pane: String
        switch self {
        case .accessibility:
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            pane = "Privacy_Accessibility"
        case .screenRecording:
            CGRequestScreenCaptureAccess()
            pane = "Privacy_ScreenCapture"
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
#else
import Contacts
import CoreLocation
import EventKit
import UIKit

// Access is something a tool can't run without. On iPhone it's a permission,
// asked for in the system dialog.
enum Access {
    case calendar, reminders, contacts, location

    // what names it for the person, as in "Xenon needs your calendar".
    var what: String {
        switch self {
        case .calendar: "your calendar"
        case .reminders: "your reminders"
        case .contacts: "your contacts"
        case .location: "your location"
        }
    }

    var granted: Bool {
        switch self {
        case .calendar: EKEventStore.authorizationStatus(for: .event) == .fullAccess
        case .reminders: EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        case .contacts: CNContactStore.authorizationStatus(for: .contacts) == .authorized
        case .location: [.authorizedWhenInUse, .authorizedAlways].contains(locations.authorizationStatus)
        }
    }

    // ask shows the system dialog, or opens xenon's page in Settings once
    // iOS won't ask again.
    @MainActor
    func ask() async {
        switch self {
        case .calendar where EKEventStore.authorizationStatus(for: .event) == .notDetermined:
            _ = try? await EKEventStore().requestFullAccessToEvents()
        case .reminders where EKEventStore.authorizationStatus(for: .reminder) == .notDetermined:
            _ = try? await EKEventStore().requestFullAccessToReminders()
        case .contacts where CNContactStore.authorizationStatus(for: .contacts) == .notDetermined:
            _ = try? await CNContactStore().requestAccess(for: .contacts)
        case .location where locations.authorizationStatus == .notDetermined:
            locations.requestWhenInUseAuthorization()
        default:
            await UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        }
    }
}

// The manager has to outlive its dialog.
private let locations = CLLocationManager()
#endif
