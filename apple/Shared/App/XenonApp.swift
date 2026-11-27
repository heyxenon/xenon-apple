import SwiftUI
#if os(macOS)
import AppKit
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
        Window(Words.App.name, id: "xenon") {
            MainView(device: device)
        }
        .defaultSize(width: 900, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {
                NewChatCommand()
            }
        }
        MenuBarExtra {
            MenuBarItems(device: device)
        } label: {
            MenuBarLabel(device: device)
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
    static var reopening = false // set when xenon quits to start again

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
        if Delegate.reopening || NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: kAEQuitReason) != nil {
            return .terminateNow
        }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = Words.App.quitAsk
        alert.informativeText = Words.App.quitMacUnreachable
        alert.addButton(withTitle: Words.Common.quit)
        alert.addButton(withTitle: Words.Common.cancel)
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}

// The menu bar menu, there even while the window is closed.
struct MenuBarItems: View {
    let device: Device
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let error = device.error {
            Text(Words.Join.failed(error))
        } else if let name = device.name {
            Text(Words.Devices.onNetworkAs(name))
        } else {
            Text(Words.Join.joiningShort)
        }
        if !device.state.controlledBy.isEmpty {
            Text(Words.Control.controlledBy(device.state.controlledBy))
            Button(Words.Common.stop, action: device.stopControl)
        }
        if !device.watchers.isEmpty {
            Text(Words.Share.showingMac(device.watchers.formatted()))
            Button(Words.Share.stopShowing, action: device.stopShowing)
        }
        Divider()
        Button {
            AskPanel.show(typing: true)
        } label: {
            Label(Words.Chat.askLabel, image: "send")
        }
        Button {
            openWindow(id: "xenon")
            NSApp.activate()
        } label: {
            Label(Words.App.open, image: "window")
        }
        .keyboardShortcut("0")
        ForEach(device.chats.list.filter { $0.turn?.state == .running }) { chat in
            Button {
                Task { await device.chats.stop(chat.id) }
            } label: {
                Label {
                    stopTitle(chat)
                } icon: {
                    Image("stop")
                }
            }
        }
        Divider()
        Button {
            NSApp.terminate(nil)
        } label: {
            Label(Words.App.quit, image: "quit")
        }
        .keyboardShortcut("q")
    }

    private func stopTitle(_ chat: Chat) -> Text {
        Text(chat.title.isEmpty ? Words.Common.stop : Words.Chat.stopTitle(chat.title))
    }
}

// File › New Chat, enabled while the window shows the chats.
private struct NewChatCommand: View {
    @FocusedValue(\.newChat) private var newChat

    var body: some View {
        Button(Words.Chat.new) { newChat?() }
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
