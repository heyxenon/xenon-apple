import SwiftUI
#if os(macOS)
import ServiceManagement
#else
import UserNotifications
#endif

// What xenon may use here; it is also the last step of first run, where
// Continue never waits for a permission.
struct PermissionsPage: View {
    var onboarding: (() -> Void)? // set during first run, called by Continue
    @State private var granted: Set<Access> = []
    @State private var asked: Set<Access> = [] // turned on in this run, for Reopen

    var body: some View {
        Form {
            if onboarding != nil {
                Section {
                    Text(onboardingTitle)
                        .font(.look(.title2))
                }
            }
            Section {
                ForEach(Access.allCases, id: \.self) { access in
                    let reopens = access.needsRelaunch && asked.contains(access)
                    OnRow(icon: access.icon, title: access.title, allowed: granted.contains(access),
                                  then: reopens ? Words.Permissions.reopen : nil) {
                        if reopens {
                            reopen()
                        } else {
                            turnOn(access)
                        }
                    }
                }
                #if os(macOS)
                OpenAtLoginRow()
                #else
                NotificationsRow()
                #endif
            }
            if let onboarding {
                Section {
                    Button(Words.Common.continue, action: onboarding)
                        .buttonStyle(.primary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Words.Permissions.title)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: appBecameActive)) { _ in refresh() }
    }

    private func turnOn(_ access: Access) {
        asked.insert(access)
        Task {
            await access.ask()
            refresh()
        }
    }

    private func refresh() {
        granted = Set(Access.allCases.filter(\.granted))
    }

    private var onboardingTitle: String {
        #if os(macOS)
        return Words.Permissions.mayUseMac
        #else
        return Words.Permissions.mayUseIphone
        #endif
    }
}

// Something to turn on, such as a permission: its icon and name. One still
// off is tinted, and clicking it turns it on; one that's on has a small check,
// and clicking it turns it off only when turnsOff.
struct OnRow: View {
    let icon: String
    let title: String
    let allowed: Bool
    var then: String? // what a click does instead of turning it on, e.g. Reopen
    var turnsOff = false
    let action: () -> Void

    var body: some View {
        Button {
            if !allowed || turnsOff {
                action()
            }
        } label: {
            HStack(spacing: Look.Space.m) {
                Image(icon)
                    .foregroundStyle(allowed ? Look.quiet : Look.link)
                Text(title)
                Spacer(minLength: Look.Space.s)
                if allowed {
                    Image("check")
                        .foregroundStyle(Look.quiet)
                } else if let then {
                    Text(then)
                        .foregroundStyle(Look.link)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(allowed ? nil : Look.link.opacity(0.08))
    }
}

#if os(macOS)
let appBecameActive = NSApplication.didBecomeActiveNotification

// Screen Recording only takes effect once xenon starts again.
private func reopen() {
    Delegate.reopening = true
    let app = Bundle.main.bundleURL
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, _ in
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}

// Opening at login keeps this Mac reachable from the other devices.
private struct OpenAtLoginRow: View {
    @State private var status = SMAppService.mainApp.status

    var body: some View {
        OnRow(icon: "settings", title: Words.Devices.openAtLogin, allowed: status == .enabled,
                      then: status == .requiresApproval ? Words.Common.openSettings : nil) {
            if status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            } else {
                turnOn()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: appBecameActive)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    // A refused register leaves the status off, which the row shows.
    private func turnOn() {
        try? SMAppService.mainApp.register()
        status = SMAppService.mainApp.status
    }
}
#else
let appBecameActive = UIApplication.didBecomeActiveNotification

// No iPhone permission needs xenon to start again.
private func reopen() {}

// Notifications let xenon say it needs the person, or has finished, while it's behind.
private struct NotificationsRow: View {
    @State private var status = UNAuthorizationStatus.notDetermined

    var body: some View {
        OnRow(icon: "notifications", title: Words.Permissions.notifications,
                      allowed: [.authorized, .provisional, .ephemeral].contains(status), then: status == .denied ? Words.Common.openSettings : nil) {
            if status == .denied {
                UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            } else {
                Task {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                    await refresh()
                }
            }
        }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: appBecameActive)) { _ in
            Task { await refresh() }
        }
    }

    private func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}
#endif
