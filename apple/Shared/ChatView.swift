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
            .background(Look.canvas)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Look.Space.s) {
                    if offersContinue {
                        ContinueCard(missing: gate.missing, proceed: proceed)
                    }
                    if let failure = chat.failure {
                        Label(failure, image: "error")
                            .font(.look(.callout))
                            .foregroundStyle(Look.fail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Composer(chat: chat, needsModel: needsModel) {
                        Task { await chats.sendDraft() }
                    }
                }
                .frame(maxWidth: 760)
                .padding(Look.Space.m)
                .frame(maxWidth: .infinity)
                .background(Look.canvas)
            }
    }

    @ViewBuilder private var content: some View {
        if chat.loading && chat.entries.isEmpty {
            ProgressView()
        } else if let failure = chat.readFailure {
            ContentUnavailableView {
                Label(Words.Chat.openFailed, image: "error")
            } description: {
                Text(failure)
            }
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
        Task { await chats.send(Words.Chat.continueMessage) }
    }
}

private struct EmptyChat: View {
    let needsModel: Bool
    let chooseModel: () -> Void

    var body: some View {
        VStack(spacing: Look.Space.l) {
            Mark(size: 72, draws: true)
            if needsModel {
                Text(Words.Model.nothingAnswers)
                    .font(.look(.title2))
                Button(Words.Model.chooseWho, action: chooseModel)
                    .buttonStyle(.primary)
            } else {
                Text(Words.Chat.empty)
                    .font(.look(.title2))
            }
        }
        .multilineTextAlignment(.center)
        .padding(Look.Space.xl)
    }
}

// Shown after a tool lacked a permission, until the person allows it and
// continues.
private struct ContinueCard: View {
    let missing: [Access]
    let proceed: () -> Void

    var body: some View {
        HStack(spacing: Look.Space.m) {
            Label {
                VStack(alignment: .leading, spacing: Look.Space.xs) {
                    Text(missing.first?.needs ?? Words.Access.needs)
                        .font(.look(.headline))
                    Text(Words.Chat.continueText)
                        .foregroundStyle(Look.quiet)
                }
            } icon: {
                Image("lock")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(Words.Common.continue, action: proceed)
                .buttonStyle(.primary)
        }
        .padding(Look.Space.m)
        .background(Look.container, in: RoundedRectangle(cornerRadius: Look.Radius.card, style: .continuous))
    }
}

// The message box, with Stop beside Send while a turn runs.
private struct Composer: View {
    @Bindable var chat: OpenChat
    let needsModel: Bool // nothing answers, so nothing can be sent
    let send: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: Look.Space.s) {
            TextField(Words.Chat.askLabel, text: $chat.draft, prompt: Text(needsModel ? Words.Model.chooseWho : Words.Chat.ask), axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...6)
                .focused($focused)
                .onSubmit {
                    if !needsModel {
                        send()
                    }
                }
                #if os(macOS)
                // ⌥⇧Space focuses the box, and a window it opens starts
                // focused.
                .onGlobalKeyboardShortcut(.xenon, type: .keyUp) { focused = true }
                .defaultFocus($focused, true)
                #endif
                .padding(.vertical, Look.Space.xs)
            if chat.running {
                Button {
                    Task { await chat.stop() }
                } label: {
                    Label(Words.Common.stop, image: "stop")
                }
                .buttonStyle(.round)
                .keyboardShortcut(.cancelAction)
            }
            if chat.sending != nil {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Words.Chat.sending)
            } else {
                Button(action: send) {
                    Label(Words.Chat.send, image: "send")
                }
                .buttonStyle(.round)
                .disabled(blank || needsModel)
            }
        }
        .padding(.leading, Look.Space.l)
        .padding(.trailing, Look.Space.s)
        .padding(.vertical, Look.Space.s)
        .background(Look.container, in: RoundedRectangle(cornerRadius: Look.Radius.bubble, style: .continuous))
    }

    private var blank: Bool {
        chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
