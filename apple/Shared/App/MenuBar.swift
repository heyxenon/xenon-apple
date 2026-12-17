#if os(macOS)
    import SwiftUI

    // MenuBarLabel is xenon's icon in the menu bar. It stays for as long as xenon
    // runs, window or no window, so it's where the panel and the shortcut start:
    // opening the window takes the openWindow action, which only a view can get.
    struct MenuBarLabel: View {
        let device: Device
        @Environment(\.openWindow) private var openWindow

        var body: some View {
            Image("MenuBarIcon")
                .accessibilityLabel(Words.App.name)
                .task {
                    AskPanel.setUp(device: device) {
                        openWindow(id: "xenon")
                        NSApp.activate()
                    }
                    GlobalShortcut.listen { AskPanel.show(typing: true) }
                    WatchPanel.shared.setUp(device: device)
                }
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
                Text(Words.Control.controlledBy(device.shownName(of: device.state.controlledBy)))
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
#endif
