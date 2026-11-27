import SwiftUI
#if os(macOS)
import AppKit
import ServiceManagement
#endif

@main
struct XenonApp: App {
    @State private var device = Device()
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    #endif

    #if os(macOS)
    // On the Mac, xenon keeps running in the menu bar after its window closes.
    var body: some Scene {
        // A Window, not a WindowGroup, so Open brings back the one window.
        Window("xenon", id: "xenon") {
            MainView(device: device)
                .task { askToOpenAtLogin() }
        }
        .defaultSize(width: 900, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {
                NewChatCommand()
            }
        }
        // It opens only from Control or Watch, not at launch or from the
        // Window menu.
        Window("Remote", id: "remote") {
            Remote(device: device)
        }
        .restorationBehavior(.disabled)
        .commandsRemoved()
        MenuBarExtra {
            MenuBarItems(device: device)
        } label: {
            MenuBarLabel()
        }
    }
    #else
    var body: some Scene {
        WindowGroup {
            MainView(device: device)
                .onOpenURL(perform: RunShortcut.returned)
        }
    }
    #endif
}

#if os(macOS)
// The other devices reach this Mac only while xenon runs, so it outlives its
// window, starts hidden at login and asks before quitting.
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launch = NSAppleEventManager.shared().currentAppleEvent
        if launch?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            NSApp.windows.forEach { $0.close() }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Logging out or shutting down quits without asking.
        if NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: kAEQuitReason) != nil {
            return .terminateNow
        }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(localized: "Quit xenon?")
        alert.informativeText = String(localized: "Your other devices can't reach this Mac until you open xenon again.")
        alert.addButton(withTitle: String(localized: "Quit"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}

// Asks once, so this Mac stays reachable once it restarts.
@MainActor
private func askToOpenAtLogin() {
    guard !UserDefaults.standard.bool(forKey: "askedToOpenAtLogin") else { return }
    UserDefaults.standard.set(true, forKey: "askedToOpenAtLogin")
    NSApp.activate()
    let alert = NSAlert()
    alert.messageText = String(localized: "Open xenon when you log in?")
    alert.informativeText = String(localized: "So your other devices can reach this Mac.")
    alert.addButton(withTitle: String(localized: "Open at Login"))
    alert.addButton(withTitle: String(localized: "Not Now"))
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    do {
        try SMAppService.mainApp.register()
    } catch {
        NSAlert(error: error).runModal()
    }
}

// The menu bar menu, there even while the window is closed.
struct MenuBarItems: View {
    let device: Device
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let error = device.error {
            Text("Couldn't join: \(error)")
        } else if let name = device.name {
            Text("On the network as \(name)")
        } else {
            Text("Joining…")
        }
        Divider()
        Button("Open xenon", systemImage: "macwindow") {
            openWindow(id: "xenon")
            NSApp.activate()
        }
        .keyboardShortcut("0")
        ForEach(device.chats.list.filter { $0.turn?.state == .running }) { chat in
            Button {
                Task { await device.chats.stop(chat.id) }
            } label: {
                Label {
                    stopTitle(chat)
                } icon: {
                    Image(systemName: "stop.fill")
                }
            }
        }
        Divider()
        Button("Quit xenon", systemImage: "power") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func stopTitle(_ chat: Chat) -> Text {
        chat.title.isEmpty ? Text("Stop") : Text("Stop “\(chat.title)”")
    }
}

// File › New Chat, enabled while the window shows the chats.
private struct NewChatCommand: View {
    @FocusedValue(\.newChat) private var newChat

    var body: some View {
        Button("New Chat") { newChat?() }
            .keyboardShortcut("n")
            .disabled(newChat == nil)
    }
}
#endif

// Hands the window's New chat to the File menu.
struct NewChatKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var newChat: (() -> Void)? {
        get { self[NewChatKey.self] }
        set { self[NewChatKey.self] = newValue }
    }
}
