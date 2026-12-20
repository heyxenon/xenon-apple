import SwiftUI

// What the window shows beside the sidebar; nil is a new chat.
enum Page: Hashable {
    case devices, model, permissions, plugins, general
    case chat(String)
}

// The chats, updated last first, with the settings pages pinned at the
// bottom.
struct Sidebar: View {
    let device: Device
    @Binding var page: Page?
    let newChat: () -> Void
    let open: (Page) -> Void
    @State private var deleting: Chat?
    @State private var confirming = false
    @State private var renaming: Chat?
    @State private var title = ""
    #if os(iOS)
        @State private var askingTitle = false
    #endif

    var body: some View {
        List(selection: $page) {
            Section(Words.Chat.list) {
                ForEach(device.chats.list) { chat in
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
                        Button(Words.Chat.rename) { startRenaming(chat) }
                        Button(Words.Common.delete, role: .destructive) { confirmDelete(chat) }
                    }
                    .swipeActions {
                        Button(Words.Common.delete, role: .destructive) { confirmDelete(chat) }
                        Button(Words.Chat.rename) { startRenaming(chat) }
                    }
                }
                if let failure = device.chats.failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
                } else if device.chats.listed && device.chats.list.isEmpty {
                    Text(Words.Chat.none)
                        .foregroundStyle(Look.quiet)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarFoot(page: page, open: open)
        }
        .navigationTitle(Words.App.name)
        .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        .toolbar {
            ToolbarItem {
                Button(action: newChat) {
                    Label(Words.Chat.new, image: "add")
                }
                // The icon-only toolbar button has no name of its own.
                .accessibilityLabel(Words.Chat.new)
            }
        }
        .confirmationDialog(Words.Chat.deleteAsk, isPresented: $confirming, presenting: deleting) { chat in
            Button(Words.Common.delete, role: .destructive) { delete(chat) }
        } message: { _ in
            Text(Words.Chat.deleteEverywhere)
        }
        #if os(iOS)
            .alert(Words.Chat.renameAsk, isPresented: $askingTitle, presenting: renaming) { chat in
                TextField(Words.Chat.renameField, text: $title)
                Button(Words.Chat.rename) { rename(chat) }
                Button(Words.Common.cancel, role: .cancel) { renaming = nil }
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
        Task { await device.chats.rename(chat.id, to: wanted) }
    }

    private func confirmDelete(_ chat: Chat) {
        deleting = chat
        confirming = true
    }

    private func delete(_ chat: Chat) {
        if page == .chat(chat.id) {
            newChat()
        }
        Task { await device.chats.delete(chat.id) }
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
            TextField(Words.Chat.renameField, text: $title)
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
            Text(chat.title.isEmpty ? Words.Chat.new : chat.title)
            Spacer(minLength: Look.Space.s)
            if chat.turn?.state == .running {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Words.Chat.answering)
            }
        }
        .lineLimit(1)
        // List cells otherwise reach VoiceOver without a name.
        .accessibilityElement(children: .combine)
    }
}
