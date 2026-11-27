import SwiftUI

// What the window shows beside the sidebar; nil is a new chat.
enum Page: Hashable {
    case devices, model, permissions
    case chat(String)
}

// The pages, then the chats, updated last first.
struct Sidebar: View {
    let chats: Chats
    @Binding var page: Page?
    let newChat: () -> Void
    @State private var deleting: Chat?
    @State private var confirming = false
    @State private var renaming: Chat?
    @State private var title = ""
    #if os(iOS)
    @State private var askingTitle = false
    #endif

    var body: some View {
        List(selection: $page) {
            NavigationLink(value: Page.devices) {
                Label("Devices", systemImage: "laptopcomputer.and.iphone")
            }
            NavigationLink(value: Page.model) {
                Label("Model", systemImage: "cpu")
            }
            NavigationLink(value: Page.permissions) {
                Label("Permissions", systemImage: "hand.raised")
            }
            Section("Chats") {
                ForEach(chats.list) { chat in
                    NavigationLink(value: Page.chat(chat.id)) {
                        #if os(macOS)
                        if renaming?.id == chat.id {
                            TitleField(title: $title, save: { rename(chat) }, cancel: { renaming = nil })
                        } else {
                            ChatRow(chat: chat)
                        }
                        #else
                        ChatRow(chat: chat)
                        #endif
                    }
                    .contextMenu {
                        Button("Rename") { startRenaming(chat) }
                        Button("Delete", role: .destructive) { confirmDelete(chat) }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { confirmDelete(chat) }
                        Button("Rename") { startRenaming(chat) }
                    }
                }
                if let failure = chats.failure {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.fail)
                } else if chats.listed && chats.list.isEmpty {
                    Text("No chats yet")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("xenon")
        .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        .toolbar {
            ToolbarItem {
                Button("New chat", systemImage: "square.and.pencil", action: newChat)
            }
        }
        .confirmationDialog("Delete this chat?", isPresented: $confirming, presenting: deleting) { chat in
            Button("Delete", role: .destructive) { delete(chat) }
        } message: { _ in
            Text("It goes from all your devices.")
        }
        #if os(iOS)
        .alert("Rename chat", isPresented: $askingTitle, presenting: renaming) { chat in
            TextField("Title", text: $title)
            Button("Rename") { rename(chat) }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        #endif
    }

    // On the Mac the title is edited in its row, and on iPhone in an alert.
    private func startRenaming(_ chat: Chat) {
        title = chat.title
        renaming = chat
        #if os(iOS)
        askingTitle = true
        #endif
    }

    private func rename(_ chat: Chat) {
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        guard !wanted.isEmpty, wanted != chat.title else { return }
        Task { await chats.rename(chat.id, to: wanted) }
    }

    private func confirmDelete(_ chat: Chat) {
        deleting = chat
        confirming = true
    }

    private func delete(_ chat: Chat) {
        if page == .chat(chat.id) {
            newChat()
        }
        Task { await chats.delete(chat.id) }
    }
}

#if os(macOS)
// Return saves the title, and Esc or clicking away keeps the old one.
private struct TitleField: View {
    @Binding var title: String
    let save: () -> Void
    let cancel: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Title", text: $title)
            .focused($focused)
            .onSubmit(save)
            .onExitCommand(perform: cancel)
            .onAppear { focused = true }
            .onChange(of: focused) { _, now in
                if !now {
                    cancel()
                }
            }
    }
}
#endif

// A chat's title, with a spinner while it answers.
private struct ChatRow: View {
    let chat: Chat

    var body: some View {
        HStack {
            if chat.title.isEmpty {
                Text("New chat")
            } else {
                Text(chat.title)
            }
            Spacer(minLength: Space.s)
            if chat.turn?.state == .running {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Answering")
            }
        }
        .lineLimit(1)
    }
}
