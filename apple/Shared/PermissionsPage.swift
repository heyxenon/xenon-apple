import SwiftUI
#if os(macOS)
import ServiceManagement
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
                    PermissionRow(icon: access.icon, title: access.title, about: access.lets) {
                        accessState(access)
                    }
                }
                #if os(macOS)
                OpenAtLoginRow()
                #endif
            } footer: {
                Text(Words.Permissions.also)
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

    @ViewBuilder private func accessState(_ access: Access) -> some View {
        if granted.contains(access) {
            Label(Words.Common.on, image: "check")
                .foregroundStyle(Look.quiet)
        } else if access.needsRelaunch && asked.contains(access) {
            Button(Words.Permissions.reopen, action: reopen)
        } else {
            Button(Words.Common.turnOn) {
                asked.insert(access)
                Task {
                    await access.ask()
                    refresh()
                }
            }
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

// A permission's icon, title and what it's for, which stay whatever its state.
private struct PermissionRow<Trailing: View>: View {
    let icon: String
    let title: String
    let about: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        LabeledContent {
            trailing()
        } label: {
            Label {
                Text(title)
                Text(about)
            } icon: {
                Image(icon)
            }
        }
    }
}

#if os(macOS)
private let appBecameActive = NSApplication.didBecomeActiveNotification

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
        PermissionRow(icon: "settings", title: Words.Devices.openAtLogin, about: Words.Devices.openAtLoginMac) {
            switch status {
            case .enabled:
                Label(Words.Common.on, image: "check")
                    .foregroundStyle(Look.quiet)
            case .requiresApproval:
                Button(Words.Common.openSettings) {
                    SMAppService.openSystemSettingsLoginItems()
                }
            default:
                Button(Words.Common.turnOn, action: turnOn)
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
private let appBecameActive = UIApplication.didBecomeActiveNotification

// No iPhone permission needs xenon to start again.
private func reopen() {}
#endif
