import SwiftUI

// The chat on screen, or why it's empty, above the message box.
struct ChatView: View {
    let chats: Chats
    let gate: Gate
    let answerNeed: @MainActor (_ allow: Bool) -> Void
    let status: String?  // that nothing answers, or that the device thought on is offline
    let needsModel: Bool
    let shownName: (String) -> String  // what people call a device, as Devices shows it
    let local: Source?  // the model on this device in use, while there is one
    let runModel: (_ start: Bool) -> Void
    let fallback: Source?  // this device's model, while the borrowed one in use can't answer
    let use: (Source) -> Void
    let voice: Voice
    let chooseModel: () -> Void

    private var chat: OpenChat { chats.open }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Look.canvas)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Look.Space.s) {
                    if let card = gate.card {
                        NeedCardView(card: card, answer: answerNeed)
                    }
                    if let local, !isEmpty {
                        StartStop(source: local, whileRunning: false, run: runModel)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if let fallback, !isEmpty {
                        Button(Words.Model.useHere) { use(fallback) }
                            .buttonStyle(.borderedProminent)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if let failure = chat.failure {
                        Label(failure, image: "error")
                            .font(.look(.callout))
                            .foregroundStyle(Look.fail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HearingLine(voice: voice)
                    Composer(chat: chat, needsModel: needsModel, voice: voice) {
                        Task { await chats.sendDraft() }
                    }
                    #if os(iOS) || STORE
                        Text(Words.Chat.fromAi)
                            .font(.look(.caption))
                            .foregroundStyle(Look.quiet)
                    #endif
                }
                .frame(maxWidth: 760)
                .padding(Look.Space.m)
                .frame(maxWidth: .infinity)
                .background(Look.canvas)
            }
            .onChange(of: chat.id) { voice.inChat() }  // a wake talks in the chat on screen
            .onChange(of: chat.running) { if !chat.running { voice.forgetTeachFirst() } }  // a turn answered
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
            EmptyChat(status: status, local: local, runModel: runModel, fallback: fallback, use: use, chooseModel: chooseModel)
        } else {
            // One view per chat, so scroll position and turn state don't
            // carry over.
            Conversation(chat: chat, thisDevice: chats.thisDevice, shownName: shownName)
                .id(ObjectIdentifier(chat))
        }
    }

    private var isEmpty: Bool {
        chat.entries.isEmpty && chat.beingAnswered.isEmpty && chat.queue.isEmpty && chat.sending == nil && chat.turn == nil
    }
}

private struct EmptyChat: View {
    let status: String?
    let local: Source?
    let runModel: (_ start: Bool) -> Void
    let fallback: Source?
    let use: (Source) -> Void
    let chooseModel: () -> Void

    var body: some View {
        VStack(spacing: Look.Space.l) {
            Mark(size: 72, draws: true)
            if let status, let local {
                Text(status)
                    .font(.look(.title2))
                StartStop(source: local, whileRunning: false, run: runModel)
            } else if let status, let fallback {
                Text(status)
                    .font(.look(.title2))
                Button(Words.Model.useHere) { use(fallback) }
                    .buttonStyle(.borderedProminent)
            } else if let status {
                Text(status)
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

// "Needs your OK": Go waits for the person to allow what a tool lacks, or say Not now.
struct NeedCardView: View {
    let card: NeedCard
    let answer: @MainActor (_ allow: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.m) {
            Label {
                VStack(alignment: .leading, spacing: Look.Space.xs) {
                    Text(Words.Access.needsOk)
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                    Text(card.access.asked)
                        .font(.look(.headline))
                }
            } icon: {
                Image("lock")
            }
            HStack(spacing: Look.Space.s) {
                Spacer()
                Button(Words.Common.notNow) { answer(false) }
                    .buttonStyle(.bordered)
                Button(Words.Common.allow) { answer(true) }
                    .buttonStyle(.primary)
            }
        }
        .padding(Look.Space.m)
        .background(Look.container, in: RoundedRectangle(cornerRadius: Look.Radius.card, style: .continuous))
    }
}

// The message box, with Stop beside Send while a turn runs, and the mic in
// Send's place while there's nothing to send. While talking it shows the orb
// and the voice line instead, until the person taps it to type.
private struct Composer: View {
    @Bindable var chat: OpenChat
    let needsModel: Bool  // nothing answers, so nothing can be sent
    let voice: Voice
    let send: () -> Void
    @FocusState private var focused: Bool
    @State private var writing = false  // typing while talking

    var body: some View {
        HStack(alignment: .bottom, spacing: Look.Space.s) {
            if voice.talking && blank && !writing {
                talkLine
            } else {
                field
            }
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
            } else if blank && !needsModel {
                MicButton(voice: voice)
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
        .onChange(of: focused) { _, now in
            if !now && blank {
                writing = false
            }
        }
    }

    private var field: some View {
        TextField(
            Words.Chat.askLabel, text: $chat.draft, prompt: Text(needsModel ? Words.Model.chooseWho : Words.Chat.ask), axis: .vertical
        )
        .textFieldStyle(.plain)
        .lineLimit(1...6)
        .focused($focused)
        .onSubmit {
            if !needsModel {
                send()
            }
        }
        #if os(macOS)
            // A window opened from the panel's Open in chat starts in the box.
            .defaultFocus($focused, true)
        #endif
        .padding(.vertical, Look.Space.xs)
    }

    private var talkLine: some View {
        HStack(spacing: Look.Space.s) {
            VoiceOrb(voice: voice, working: chat.running)
            VoiceLine(voice: voice, chat: chat)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Look.Space.xs)
        .contentShape(Rectangle())
        .onTapGesture(perform: write)
        .accessibilityAction(named: Words.Voice.type, write)
    }

    // write swaps the line for the box, then types in it once it shows.
    private func write() {
        writing = true
        Task { @MainActor in focused = true }
    }

    private var blank: Bool {
        chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
