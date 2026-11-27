import SwiftUI

// xenon's window: signing in, then the chats and devices; another device's
// screen opens in a floating panel on the Mac and full screen on iPhone.
struct MainView: View {
    let device: Device
    #if os(iOS)
    @State private var splashing = true // only at launch, since the view lives as long as the app
    #endif

    var body: some View {
        Group {
            if let error = device.error {
                JoinFailed(error: error, tryAgain: device.restart)
            } else if !device.welcomed {
                Onboarding(device: device)
            } else if device.name != nil && device.link == nil {
                Joined(device: device)
            } else {
                JoinScreen(device: device)
            }
        }
        .tint(Look.strong)
        .font(.look(.body))
        #if os(iOS)
        .environment(\.splashing, splashing)
        .overlayPreferenceValue(MarkSpot.self) { spot in
            if splashing {
                GeometryReader { proxy in
                    Splash(target: spot.map { proxy[$0] }) { splashing = false }
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { device.remote != nil || device.watchEnded != nil }, set: { _ in device.close() })) {
            WatchView(device: device)
        }
        #endif
    }
}

// Joining the network: Sign in while Go has a link for it, else joining.
// The sign-in page shows in a sheet, so once it's open the screen says it
// waits for it.
struct JoinScreen: View {
    let device: Device
    @State private var opened = false

    var body: some View {
        if let link = device.link {
            signIn(link)
        } else {
            ProgressView(Words.Join.joining)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Look.canvas)
        }
    }

    private func signIn(_ link: URL) -> some View {
        VStack(spacing: Look.Space.l) {
            Mark(size: 72, draws: true)
                .padding(.bottom, Look.Space.s)
            Text(about)
                .font(.look(.title2))
            Text(Words.Join.how)
                .foregroundStyle(Look.quiet)
            Button(Words.Join.signIn) {
                opened = true
                device.join(link) { opened = false }
            }
            .buttonStyle(.primary)
            .padding(.top, Look.Space.s)
            if opened {
                HStack(spacing: Look.Space.s) {
                    ProgressView()
                        .controlSize(.small)
                    Text(Words.Join.waiting)
                }
                .foregroundStyle(Look.quiet)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        .padding(Look.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Look.canvas)
    }

    private var about: String {
        #if os(macOS)
        return Words.Join.aboutMac
        #else
        return Words.Join.aboutIphone
        #endif
    }
}

private struct JoinFailed: View {
    let error: String
    let tryAgain: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(Words.Join.couldnt, image: "offline")
        } description: {
            Text(error)
        } actions: {
            Button(Words.Common.tryAgain, action: tryAgain)
                .buttonStyle(.primary)
        }
        .background(Look.canvas)
    }
}

// On iPhone the sidebar becomes a list the pages open from, and a new chat
// shows first.
private struct Joined: View {
    let device: Device
    @State private var page: Page?
    @State private var column = NavigationSplitViewColumn.detail

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            Sidebar(device: device, page: $page, newChat: newChat, open: open)
        } detail: {
            switch page {
            case .devices:
                DevicesPage(device: device)
            case .model:
                ModelPage(device: device)
            case .permissions:
                PermissionsPage()
            case .chat, nil:
                // One case for both, so a new chat stays the same view once
                // its first message gives it an ID.
                ChatView(chats: device.chats, gate: device.gate, status: device.status?.said, needsModel: device.needsModel) { page = .model }
                    .navigationTitle(chatTitle)
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        // The sidebar's New chat is a screen away on iPhone.
                        Button(action: newChat) {
                            Label(Words.Chat.new, image: "add")
                        }
                    }
                    #endif
            }
        }
        .task {
            await device.chats.loadList()
            await device.loadAccounts()
        }
        .focusedSceneValue(\.newChat, newChat)
        .onChange(of: device.requestedPage) { _, wanted in
            guard let wanted else { return }
            open(wanted)
            device.requestedPage = nil
        }
        .onChange(of: page, initial: true) {
            // No page keeps the chat on screen, since going back on iPhone
            // picks none; New chat clears it.
            if case .chat(let id) = page {
                device.chats.show(id)
            }
        }
        .onChange(of: device.chats.open.id) { _, id in
            // The new chat on screen got its ID from its first message.
            if !id.isEmpty && page == nil {
                page = .chat(id)
            }
        }
        .onChange(of: device.chats.list.map(\.id)) { before, now in
            // The chat on screen was deleted, maybe on another device.
            if case .chat(let id) = page, before.contains(id), !now.contains(id) {
                newChat()
            }
        }
    }

    private var chatTitle: Text {
        let open = device.chats.open
        let title = device.chats.list.first { $0.id == open.id }?.title ?? ""
        return Text(title.isEmpty ? Words.Chat.new : title)
    }

    // The foot's pages aren't rows of the list, so opening one also shows it on iPhone.
    private func open(_ shown: Page) {
        page = shown
        column = .detail
    }

    private func newChat() {
        device.chats.show(nil)
        page = nil
        column = .detail
    }
}
