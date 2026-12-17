#if os(macOS)
    import SwiftUI

    // The panel's content: a card when xenon needs something, the answer once a
    // turn ends, and one row to ask, follow and stop.
    struct AskPanelView: View {
        let device: Device
        private let state = AskPanelState.shared

        private var chat: OpenChat { device.chats.open }

        var body: some View {
            VStack(alignment: .leading, spacing: Look.Space.m) {
                card
                if let answer {
                    PanelAnswer(text: answer, steps: steps)
                }
                PanelRow(device: device, chat: chat)
                if !state.hint.isEmpty {
                    Text(state.hint)
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                }
            }
            .padding(Look.Space.m)
            .frame(width: Look.Size.panelWidth)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Look.Radius.panel, style: .continuous))
            .font(.look(.body))
            .tint(Look.strong)
            .gesture(WindowDragGesture())
        }

        // At most one card: what a tool lacked, or what's wrong with who answers.
        @ViewBuilder private var card: some View {
            if let need = device.gate.card {
                NeedCardView(card: need, answer: device.answerNeed)
            } else if let status = device.status {
                PanelCard(text: device.needsModel ? Words.Panel.chooseWhere : status.said, action: Words.Model.chooseWho) {
                    device.requestedPage = .model
                    AskPanel.openInChat()
                }
            }
        }

        // The reply the last turn ended with, once it has ended; while talking,
        // xenon says it.
        private var answer: String? {
            guard !chat.running, !device.voice.talking, chat.turn?.state == .done, let entry = chat.entries.last, entry.author == "xenon"
            else { return nil }
            return entry.text.isEmpty ? nil : entry.text
        }

        // The tool calls of the last turn, counted since the person last spoke.
        private var steps: Int {
            chat.entries.reversed()
                .prefix { $0.author == "xenon" }
                .flatMap(\.parts)
                .filter { $0.functionCall != nil }
                .count
        }
    }

    // A card above the row with one sentence and one button.
    private struct PanelCard: View {
        let text: String
        let action: String
        let act: () -> Void

        var body: some View {
            HStack(spacing: Look.Space.m) {
                Text(text)
                    .font(.look(.headline))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action, action: act)
                    .buttonStyle(.primary)
            }
        }
    }

    // The answer, cut to six lines, with the way into the chat.
    private struct PanelAnswer: View {
        let text: String
        let steps: Int

        var body: some View {
            VStack(alignment: .leading, spacing: Look.Space.s) {
                Text(replyText(text))
                    .lineLimit(6)
                    .textSelection(.enabled)
                HStack {
                    if steps > 0 {
                        Button(Words.Panel.steps(steps), action: AskPanel.openInChat)
                            .buttonStyle(.plain)
                            .foregroundStyle(Look.quiet)
                    }
                    Spacer()
                    Button(Words.Panel.openInChat, action: AskPanel.openInChat)
                        .buttonStyle(.link)
                }
                .font(.look(.caption))
            }
        }
    }

    // The mic, the orb, the line or the field, how long the turn has run, and
    // Stop or Close.
    private struct PanelRow: View {
        let device: Device
        @Bindable var chat: OpenChat
        @FocusState private var focused: Bool
        private let state = AskPanelState.shared

        var body: some View {
            HStack(spacing: Look.Space.m) {
                MicButton(voice: device.voice)
                    .disabled(device.needsModel && !device.voice.talking)  // nothing would answer, but talking can always stop
                if talking {
                    VoiceOrb(voice: device.voice, working: chat.running)
                } else {
                    Orb(mood: mood)
                }
                if state.typing {
                    TextField(Words.Chat.askLabel, text: $chat.draft, prompt: Text(Words.Chat.ask))
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(send)
                        .onAppear { focused = true }
                } else {
                    line
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { state.typing = true }
                }
                meta
                if chat.running {
                    Button {
                        Task { await chat.stop() }
                    } label: {
                        Label(Words.Chat.stopShortcut, image: "stop")
                    }
                    .buttonStyle(.round)
                    .accessibilityLabel(Words.Chat.stopShortcut)
                } else {
                    Button(action: AskPanel.close) {
                        Label(Words.Common.close, image: "close")
                    }
                    .buttonStyle(.round)
                    .accessibilityLabel(Words.Common.close)
                }
            }
        }

        // Most urgent first: what xenon needs, what it's doing, why hearing stopped, Done, a problem, or the prompt.
        @ViewBuilder private var line: some View {
            if device.gate.card != nil {
                Text(Words.Panel.needsSetting)
            } else if talking {
                VoiceLine(voice: device.voice, chat: chat)
            } else if chat.running {
                Text(chat.currentTool.map(toolName) ?? Words.Chat.working)
            } else if let why = device.voice.line {
                Text(why)
                    .foregroundStyle(Look.quiet)
            } else if chat.turn?.state == .done {
                Text(Words.Common.done)
            } else if let problem = chat.failure ?? chat.turn?.error.map(Word.say) {
                Text(problem)
                    .foregroundStyle(Look.fail)
            } else {
                Text(device.needsModel ? Words.Model.chooseWho : Words.Chat.ask)
                    .foregroundStyle(Look.quiet)
            }
        }

        // Talking, unless xenon needs the person first.
        private var talking: Bool {
            device.voice.talking && device.gate.card == nil
        }

        @ViewBuilder private var meta: some View {
            if talking {
                EmptyView()
            } else if let since = chat.runningSince, chat.running, !state.typing {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text(Words.Panel.escToStop(Duration.seconds(context.date.timeIntervalSince(since)).formatted(.units(width: .narrow))))
                }
                .font(.look(.caption))
                .foregroundStyle(Look.quiet)
                .monospacedDigit()
            } else if let took = chat.lastTook, !chat.running, !state.typing {
                Text(took.formatted(.units(width: .narrow)))
                    .font(.look(.caption))
                    .foregroundStyle(Look.quiet)
                    .monospacedDigit()
            }
        }

        private var mood: Orb.Mood {
            if device.gate.card != nil {
                return .asking
            }
            return chat.running ? .working : .idle
        }

        private func send() {
            guard !device.needsModel else { return }
            Task { await device.chats.sendDraft() }
            state.typing = false
        }
    }
#endif
