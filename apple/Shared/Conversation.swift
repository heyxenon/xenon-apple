import SwiftUI

// The chat oldest first, then the running turn and the messages still
// waiting, kept scrolled to its end.
struct Conversation: View {
    let chat: OpenChat
    let thisDevice: String // to tell messages queued on other devices

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                ForEach(rows(of: chat.entries)) { row in
                    switch row {
                    case .said(_, let text):
                        Said(text: text)
                    case .reply(_, let text):
                        Reply(text: text)
                    case .work(_, let items):
                        WorkRow(items: items)
                    case .stopped:
                        Label("Stopped.", systemImage: "stop.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(chat.beingAnswered) { message in
                    Said(text: message.text)
                }
                if chat.running {
                    Answering(chat: chat)
                } else if let turn = endedTurn {
                    TurnEnd(turn: turn)
                }
                ForEach(chat.queue) { message in
                    WaitingMessage(text: message.text, status: waiting(message)) {
                        Task { await chat.unqueue(message) }
                    }
                }
                if let message = chat.sendingShown {
                    WaitingMessage(text: message.text, status: Text("Sending…"))
                }
            }
            .frame(maxWidth: 760)
            .padding(Space.l)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: chat.running) { _, running in
            if !running {
                announceReply()
            }
        }
    }

    // Reads the finished reply to VoiceOver.
    private func announceReply() {
        guard let entry = chat.entries.last, entry.author == "xenon" else { return }
        let text = entry.parts.filter { $0.thought != true }.compactMap(\.text).joined()
        guard !text.isEmpty else { return }
        AccessibilityNotification.Announcement(String(replyText(text).characters)).post()
    }

    // A stopped reply already says the turn stopped.
    private var endedTurn: Turn? {
        guard let turn = chat.turn else { return nil }
        if turn.state == .stopped && chat.entries.last?.stopped == true {
            return nil
        }
        return turn
    }

    // Names the device a message came from when it isn't this one.
    private func waiting(_ message: Queued) -> Text {
        if message.from.isEmpty || message.from == thisDevice {
            return Text("Waiting")
        }
        return Text("Waiting · from \(message.from)")
    }
}

// One row of the stored entries.
private enum Row: Identifiable {
    case said(id: String, text: String) // the person's message
    case reply(id: String, text: String) // what xenon wrote
    case work(id: String, items: [WorkItem]) // xenon's thoughts and tool calls between replies
    case stopped(id: String) // under a reply whose turn was stopped

    var id: String {
        switch self {
        case .said(let id, _), .reply(let id, _), .work(let id, _), .stopped(let id): id
        }
    }
}

// A thought of xenon's, or a tool it called.
private enum WorkItem {
    case thought(String)
    case tool(String)

    var isTool: Bool {
        if case .tool = self {
            return true
        }
        return false
    }

    init?(_ part: Part) {
        if let call = part.functionCall {
            self = .tool(call.name)
        } else if part.thought == true, let text = part.text, !text.isEmpty {
            self = .thought(text)
        } else {
            return nil
        }
    }
}

// Gathers the thoughts and tool calls between replies into one row.
private func rows(of entries: [Entry]) -> [Row] {
    var rows: [Row] = []
    for entry in entries {
        for (index, part) in entry.parts.enumerated() {
            let id = "\(entry.id)-\(index)"
            if let item = WorkItem(part) {
                if case .work(let first, let earlier) = rows.last {
                    rows[rows.count - 1] = .work(id: first, items: earlier + [item])
                } else {
                    rows.append(.work(id: id, items: [item]))
                }
            } else if let text = part.text, !text.isEmpty {
                rows.append(entry.author == "user" ? .said(id: id, text: text) : .reply(id: id, text: text))
            }
        }
        if entry.stopped == true {
            rows.append(.stopped(id: "\(entry.id)-stopped"))
        }
    }
    return rows
}

private struct Said: View {
    let text: String

    var body: some View {
        Text(text)
            .textSelection(.enabled)
            .foregroundStyle(Color.onBubble)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
            .background(Color.bubble, in: RoundedRectangle(cornerRadius: Radius.bubble, style: .continuous))
            .padding(.leading, Space.xxxl)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel(Text("You: \(text)"))
    }
}

private struct Reply: View {
    let text: String

    var body: some View {
        let shown = replyText(text)
        Text(shown)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Text("xenon: \(String(shown.characters))"))
    }
}

// Folds the work between two replies into one line.
private struct WorkRow: View {
    let items: [WorkItem]

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(items.indices, id: \.self) { index in
                    switch items[index] {
                    case .thought(let text):
                        Text(text).italic()
                    case .tool(let name):
                        Label(toolName(name), systemImage: "wrench.and.screwdriver")
                    }
                }
            }
            .padding(.top, Space.xs)
        } label: {
            summary
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    // The one line the work folds into.
    private var summary: Text {
        let tools = items.filter(\.isTool).count
        return tools == 0 ? Text("Thought it through") : Text("Used \(tools) tools")
    }
}

// open_app reads "Open app".
private func toolName(_ name: String) -> String {
    let words = name.replacingOccurrences(of: "_", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst()
}

// The running turn, with its thinking folded away.
private struct Answering: View {
    let chat: OpenChat

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if !chat.thinking.isEmpty {
                WorkRow(items: [.thought(chat.thinking)])
            }
            if !chat.reply.isEmpty {
                Reply(text: chat.reply)
            }
            HStack(spacing: Space.s) {
                ProgressView()
                    .controlSize(.small)
                if let tool = chat.currentTool {
                    Text(toolName(tool))
                } else {
                    Text("Working on it")
                }
                if let since = chat.runningSince {
                    Text(timerInterval: since...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }
}

// How the last turn ended, when it didn't simply answer.
private struct TurnEnd: View {
    let turn: Turn

    var body: some View {
        Group {
            switch turn.state {
            case .failed:
                Label {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("xenon couldn't finish that.")
                        if let error = turn.error {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.fail)
                }
            case .stopped:
                Label("Stopped.", systemImage: "stop.circle")
                    .foregroundStyle(.secondary)
            case .away:
                Group {
                    if turn.device.isEmpty {
                        Label("A device went offline while answering.", systemImage: "wifi.slash")
                    } else {
                        Label("\(turn.device) went offline while answering.", systemImage: "wifi.slash")
                    }
                }
                .foregroundStyle(.secondary)
            case .running, .done:
                EmptyView()
            }
        }
        .font(.subheadline)
    }
}

// A message not yet answered, which can be taken back while it's queued.
private struct WaitingMessage: View {
    let text: String
    let status: Text
    var remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .trailing, spacing: Space.xs) {
            Text(text)
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .background(Color.container, in: RoundedRectangle(cornerRadius: Radius.bubble, style: .continuous))
            HStack(spacing: Space.xs) {
                status
                if let remove {
                    Button("Don't send “\(text)”", systemImage: "xmark.circle.fill", action: remove)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.leading, Space.xxxl)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
