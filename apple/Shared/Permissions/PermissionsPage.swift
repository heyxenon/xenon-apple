import SwiftUI

#if os(macOS)
    import ServiceManagement
#else
    import CoreBluetooth
    import UserNotifications
#endif

// What xenon may use here; it is also the last step of first run.
struct PermissionsPage: View {
    let device: Device
    @State private var granted: Set<Access> = []
    @State private var asked: Set<Access> = []  // turned on in this run, for Reopen

    var body: some View {
        Form {
            Section {
                ForEach(Access.allCases, id: \.self) { access in
                    let reopens = access.needsRelaunch && asked.contains(access)
                    OnRow(
                        icon: access.icon, title: access.title, allowed: granted.contains(access),
                        then: reopens ? Words.Permissions.reopen : nil
                    ) {
                        if reopens {
                            reopen()
                        } else {
                            turnOn(access)
                        }
                    }
                }
                #if os(macOS)
                    OpenAtLoginRow()
                    #if STORE
                        ChosenFolders()
                    #endif
                #else
                    NotificationsRow()
                    BluetoothRow(device: device)
                #endif
            }
            #if !STORE  // the store build never sends usage counts
                Section {
                    ShareUsageRow(device: device)
                }
            #endif
        }
        .formStyle(.grouped)
        .readableWidth()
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
}

// Go keeps the choice, so every start of xenon here hears it.
private struct ShareUsageRow: View {
    private struct Answer: Decodable {
        let share: Bool
        let offered: Bool?  // false in a library that never sends counts
    }

    let device: Device
    private let offered: Bool
    @State private var on: Bool

    init(device: Device) {
        self.device = device
        let read = try? device.xenon?.call("usage", args: "{}")
        let answer = read.flatMap { try? JSONDecoder().decode(Answer.self, from: Data($0.utf8)) }
        offered = answer?.offered ?? true
        _on = State(initialValue: answer?.share ?? false)
    }

    var body: some View {
        if offered {
            toggle
        }
    }

    private var toggle: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading) {
                Text(Words.Permissions.shareUsage)
                Text(Words.Permissions.shareUsageAbout)
                    .font(.caption)
                    .foregroundStyle(Look.quiet)
            }
        }
        .onChange(of: on) { device.call("usage.share", ["on": on]) }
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
            OnRow(
                icon: "settings", title: Words.Devices.openAtLogin, allowed: status == .enabled,
                then: status == .requiresApproval ? Words.Common.openSettings : nil, turnsOff: true
            ) {
                if status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                } else if status == .enabled {
                    try? SMAppService.mainApp.unregister()
                    status = SMAppService.mainApp.status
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
            OnRow(
                icon: "notifications", title: Words.Permissions.notifications,
                allowed: [.authorized, .provisional, .ephemeral].contains(status), then: status == .denied ? Words.Common.openSettings : nil
            ) {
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

    // Bluetooth lets the network's keyboards ring xenon and learn which pairing is this iPhone's.
    private struct BluetoothRow: View {
        let device: Device
        @State private var status = CBCentralManager.authorization

        var body: some View {
            if device.peers.contains(where: \.state.doorbell) {
                row
            }
        }

        private var row: some View {
            let denied = [.denied, .restricted].contains(status)
            return OnRow(
                icon: "keyboard", title: Words.Permissions.bluetooth,
                allowed: status == .allowedAlways, then: denied ? Words.Common.openSettings : nil
            ) {
                if denied {
                    UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                } else {
                    device.doorbell.start()  // asks the first time
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: appBecameActive)) { _ in
                status = CBCentralManager.authorization
            }
        }
    }
#endif
