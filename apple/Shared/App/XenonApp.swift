import AppIntents
import SwiftUI

#if os(macOS)
    import AppKit
#endif

@main
struct XenonApp: App {
    @State private var device: Device
    #if os(macOS)
        @NSApplicationDelegateAdaptor private var delegate: Delegate
        #if !STORE  // the App Store updates the store build
            @State private var updater = Updater()
        #endif
    #endif

    // The Shortcuts action Tell xenon reaches Go through the same device.
    init() {
        let device = Device()
        _device = State(initialValue: device)
        let held = HeldDevice(device)
        AppDependencyManager.shared.add(dependency: held)
    }

    #if os(macOS)
        // On the Mac, xenon keeps running in the menu bar after its window closes.
        var body: some Scene {
            // A Window, not a WindowGroup, so Open brings back the one window.
            Window(Words.App.name, id: "xenon") {
                MainView(device: device)
                    #if !STORE
                        .environment(updater)
                    #endif
                    #if HEARS_FILES
                        .onOpenURL(perform: device.voice.hearFile)
                    #endif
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
                    .onOpenURL { url in
                        RunShortcut.returned(url)
                        #if HEARS_FILES
                            device.voice.hearFile(url)
                        #endif
                    }
            }
        }
    #endif
}

#if os(macOS)
    // The other devices reach this Mac only while xenon runs, so it outlives its
    // window, starts hidden at login and asks before quitting.
    final class Delegate: NSObject, NSApplicationDelegate {
        static var reopening = false  // set when xenon quits to start again

        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
            false
        }

        func applicationDidFinishLaunching(_ notification: Notification) {
            let launch = NSAppleEventManager.shared().currentAppleEvent
            if launch?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
                for window in NSApp.windows { window.close() }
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
