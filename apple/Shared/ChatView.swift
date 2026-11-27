import SwiftUI
#if os(macOS)
import KeyboardShortcuts
#endif

// The chat on screen, or why it's empty, above the message box.
struct ChatView: View {
    let chats: Chats
    let gate: Gate
    let needsModel: Bool
    let chooseModel: () -> Void

    private var chat: OpenChat { chats.open }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.canvas)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Space.s) {
                    if offersContinue {
                        ContinueCard(missing: gate.missing, proceed: proceed)
                    }
                    if let failure = chat.failure {
                        Label(failure, systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(Color.fail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Composer(chat: chat) {
                        Task { await chats.sendDraft() }
                    }
                }
                .frame(maxWidth: 760)
                .padding(Space.m)
                .frame(maxWidth: .infinity)
                .background(Color.canvas)
            }
    }

    @ViewBuilder private var content: some View {
        if chat.loading && chat.entries.isEmpty {
            ProgressView()
        } else if let failure = chat.readFailure {
            ContentUnavailableView("Couldn't open this chat", systemImage: "exclamationmark.bubble", description: Text(failure))
        } else if isEmpty {
            EmptyChat(needsModel: needsModel, chooseModel: chooseModel)
        } else {
            // One view per chat, so scroll position and turn state don't
            // carry over.
            Conversation(chat: chat, thisDevice: chats.thisDevice)
                .id(ObjectIdentifier(chat))
        }
    }

    private var isEmpty: Bool {
        chat.entries.isEmpty && chat.beingAnswered.isEmpty && chat.queue.isEmpty && chat.sending == nil && chat.turn == nil
    }

    // This chat's turn ran here while a tool lacked access, and has ended.
    private var offersContinue: Bool {
        chats.continueIn == chat.id && !gate.missing.isEmpty && !chat.running
    }

    // The person has allowed what the tool lacked, so xenon tries again.
    private func proceed() {
        chats.continued()
        Task { await chats.send("Continue.") }
    }
}

private struct EmptyChat: View {
    let needsModel: Bool
    let chooseModel: () -> Void

    var body: some View {
        VStack(spacing: Space.l) {
            Mark(size: 72)
            Text("What should xenon do?")
                .font(.title2)
            if needsModel {
                Text("First, choose the model xenon thinks with.")
                    .foregroundStyle(.secondary)
                Button("Choose a model", action: chooseModel)
                    .buttonStyle(.borderedProminent)
            }
        }
        .multilineTextAlignment(.center)
        .padding(Space.xl)
    }
}

// Shown after a tool lacked a permission, until the person allows it and
// continues.
private struct ContinueCard: View {
    let missing: [Access]
    let proceed: () -> Void

    var body: some View {
        HStack(spacing: Space.m) {
            Label("xenon needs \(what). Allow it, then continue.", systemImage: "lock")
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Continue", action: proceed)
                .buttonStyle(.borderedProminent)
        }
        .padding(Space.m)
        .background(Color.container, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    // As in "Accessibility and Screen Recording".
    private var what: String {
        missing.map(\.what).formatted(.list(type: .and))
    }
}

// The message box, with Stop beside Send while a turn runs.
private struct Composer: View {
    @Bindable var chat: OpenChat
    let send: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.s) {
            TextField("Ask xenon…", text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .focused($focused)
                .onSubmit(send)
                #if os(macOS)
                // ⌥⇧Space focuses the box, and a window it opens starts
                // focused.
                .onGlobalKeyboardShortcut(.xenon, type: .keyUp) { focused = true }
                .defaultFocus($focused, true)
                #endif
                .padding(.vertical, Space.xs)
            Group {
                if chat.running {
                    Button("Stop", systemImage: "stop.circle.fill") {
                        Task { await chat.stop() }
                    }
                    .keyboardShortcut(.cancelAction)
                }
                if chat.sending != nil {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Sending")
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill", action: send)
                        .disabled(blank)
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
        }
        .padding(.leading, Space.l)
        .padding(.trailing, Space.s)
        .padding(.vertical, Space.s)
        .background(Color.container, in: RoundedRectangle(cornerRadius: Radius.bubble, style: .continuous))
    }

    private var blank: Bool {
        chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
