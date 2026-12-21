#if os(macOS)
    import AppKit
    import CoreLocation

    // Access is something a tool or plugin can't run without. On the Mac it's a
    // switch in System Settings.
    enum Access: CaseIterable {
        case accessibility, screenRecording, locationAlways

        #if STORE
            // The store build never clicks, types or reads the screen on this Mac, so it never asks for those.
            static let allCases: [Access] = [.locationAlways]
        #endif

        // The model reads this in a tool's error, so it stays in English.
        var what: String {
            switch self {
            case .accessibility: "Accessibility"
            case .screenRecording: "Screen Recording"
            case .locationAlways: "your location all the time"
            }
        }

        var needs: String { Words.Access.needs }

        var title: String {
            switch self {
            case .accessibility: Words.Permissions.clickAndType
            case .screenRecording: Words.Permissions.screenRecording
            case .locationAlways: Words.Permissions.locationAlways
            }
        }

        var icon: String {
            switch self {
            case .accessibility: "control"
            case .screenRecording: "screen"
            case .locationAlways: "permissions"
            }
        }

        // macOS applies Screen Recording only once xenon starts again.
        var needsRelaunch: Bool { self == .screenRecording }

        var granted: Bool {
            switch self {
            case .accessibility: AXIsProcessTrusted()
            case .screenRecording: CGPreflightScreenCaptureAccess()
            case .locationAlways: locations.authorizationStatus == .authorizedAlways
            }
        }

        // ask lists xenon in the setting's pane by prompting the first time, then
        // opens the pane; location asks in a dialog the first time instead.
        @MainActor
        func ask() async {
            let pane: String
            switch self {
            case .accessibility:
                AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                pane = "Privacy_Accessibility"
            case .screenRecording where !askedScreenRecording:
                // macOS lists an app in the pane only after it has asked, and its prompt offers the pane itself.
                askedScreenRecording = true
                CGRequestScreenCaptureAccess()
                return
            case .screenRecording:
                pane = "Privacy_ScreenCapture"
            case .locationAlways where locations.authorizationStatus == .notDetermined:
                locations.requestAlwaysAuthorization()
                return
            case .locationAlways:
                pane = "Privacy_LocationServices"
            }
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
        }
    }

    private var askedScreenRecording: Bool {
        get { UserDefaults.standard.bool(forKey: "askedScreenRecording") }
        set { UserDefaults.standard.set(newValue, forKey: "askedScreenRecording") }
    }
#else
    import Contacts
    import CoreLocation
    import EventKit
    import UIKit

    // Access is something a tool or plugin can't run without. On iPhone it's a
    // permission, asked for in the system dialog.
    enum Access: CaseIterable {
        case calendar, reminders, contacts, location, locationAlways

        // The model reads this in a tool's error, so it stays in English.
        var what: String {
            switch self {
            case .calendar: "your calendar"
            case .reminders: "your reminders"
            case .contacts: "your contacts"
            case .location: "your location"
            case .locationAlways: "your location all the time"
            }
        }

        var needs: String {
            switch self {
            case .calendar: Words.Access.needsCalendar
            case .reminders: Words.Access.needsReminders
            case .contacts: Words.Access.needsContacts
            case .location, .locationAlways: Words.Access.needsLocation
            }
        }

        var title: String {
            switch self {
            case .calendar: Words.Permissions.calendar
            case .reminders: Words.Permissions.reminders
            case .contacts: Words.Permissions.contacts
            case .location: Words.Permissions.location
            case .locationAlways: Words.Permissions.locationAlways
            }
        }

        var icon: String { "permissions" }

        var needsRelaunch: Bool { false }

        var granted: Bool {
            switch self {
            case .calendar: EKEventStore.authorizationStatus(for: .event) == .fullAccess
            case .reminders: EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
            case .contacts: CNContactStore.authorizationStatus(for: .contacts) == .authorized
            case .location: [.authorizedWhenInUse, .authorizedAlways].contains(locations.authorizationStatus)
            case .locationAlways: locations.authorizationStatus == .authorizedAlways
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
            #if STORE
                // The App Store wants While Using asked first, and Always only when a place trigger needs it.
                case .locationAlways where locations.authorizationStatus == .notDetermined:
                    locations.requestWhenInUseAuthorization()
                case .locationAlways where locations.authorizationStatus == .authorizedWhenInUse && !askedAlways:
                    askedAlways = true
                    locations.requestAlwaysAuthorization()
            #else
                case .locationAlways where locations.authorizationStatus == .notDetermined:
                    locations.requestAlwaysAuthorization()
            #endif
            default:
                await UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            }
        }
    }

    #if STORE
        // iOS offers the change to Always only once, so after that Settings is the way.
        private var askedAlways: Bool {
            get { UserDefaults.standard.bool(forKey: "askedLocationAlways") }
            set { UserDefaults.standard.set(newValue, forKey: "askedLocationAlways") }
        }
    #endif
#endif
