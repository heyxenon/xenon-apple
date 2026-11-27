import SwiftUI

// xenon's window: signing in, then the chats and devices; the remote opens in
// its own window on the Mac and as a sheet on iPhone.
struct MainView: View {
    let device: Device
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        Group {
            if let error = device.error {
                JoinFailed(error: error, tryAgain: device.restart)
            } else if let link = device.link {
                SignIn(link: link)
            } else if device.name != nil {
                Joined(device: device)
            } else {
                ProgressView("Joining your network…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.canvas)
            }
        }
        .tint(.accent)
        #if os(macOS)
        .onChange(of: device.remote) { if $1 != nil { openWindow(id: "remote") } }
        #else
        .sheet(isPresented: Binding(get: { device.remote != nil }, set: { _ in device.close() })) {
            Remote(device: device)
        }
        #endif
    }
}

// Signing in happens in the browser, so once it's open the screen says it
// waits for it.
private struct SignIn: View {
    let link: URL
    @State private var opened = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: Space.l) {
            Mark(size: 72, draws: true)
                .padding(.bottom, Space.s)
            #if os(macOS)
            Text("Ask for what you want done. xenon does it on your Mac, the way you would.")
                .font(.title2)
            #else
            Text("Ask for what you want done. xenon does it on your iPhone, the way you would.")
                .font(.title2)
            #endif
            Text("Sign in on each of your devices to join them together, and ask xenon from any of them.")
                .foregroundStyle(.secondary)
            Button("Sign in") {
                openURL(link)
                opened = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.top, Space.s)
            if opened {
                HStack(spacing: Space.s) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Waiting for the browser…")
                }
                .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.canvas)
    }
}

private struct JoinFailed: View {
    let error: String
    let tryAgain: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't join your network", systemImage: "wifi.exclamationmark")
        } description: {
            Text(error)
        } actions: {
            Button("Try again", action: tryAgain)
                .buttonStyle(.borderedProminent)
        }
        .background(Color.canvas)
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
            Sidebar(chats: device.chats, page: $page, newChat: newChat)
        } detail: {
            switch page {
            case .devices:
                DevicesPage(device: device)
            case .model:
                ModelPicker(models: device.models, provider: device.provider, model: device.model, keySaved: !device.needsModel, onPicked: device.use)
            case .permissions:
                PermissionsPage()
            case .chat, nil:
                // One case for both, so a new chat stays the same view once
                // its first message gives it an ID.
                ChatView(chats: device.chats, gate: device.gate, needsModel: device.needsModel) { page = .model }
                    .navigationTitle(chatTitle)
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        // The sidebar's New chat is a screen away on iPhone.
                        Button("New chat", systemImage: "square.and.pencil", action: newChat)
                    }
                    #endif
            }
        }
        .onAppear {
            if device.needsModel {
                page = .model
            }
        }
        .task { await device.chats.loadList() }
        .focusedSceneValue(\.newChat, newChat)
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
        return title.isEmpty ? Text("New chat") : Text(title)
    }

    private func newChat() {
        device.chats.show(nil)
        page = nil
        column = .detail
    }
}
