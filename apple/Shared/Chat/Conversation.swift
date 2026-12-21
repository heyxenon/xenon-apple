import SwiftUI

// The chat oldest first, then the running turn and the messages still
// waiting, kept scrolled to its end.
struct Conversation: View {
    let chat: OpenChat
    let thisDevice: String  // to tell messages queued on other devices
    let shownName: (String) -> String

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Look.Space.m) {
                ForEach(rows(of: chat.entries)) { row in
                    switch row {
                    case .said(_, let text):
                        Said(text: text)
                    case .reply(_, let text):
                        Reply(text: text, chat: chat)
                    case .work(_, let items):
                        WorkRow(items: items)
                    case .stopped:
                        Label(Words.Chat.stopped, image: "stop")
                            .font(.look(.caption))
                            .foregroundStyle(Look.quiet)
                    }
                }
                ForEach(chat.beingAnswered) { message in
                    Said(text: message.text)
                }
                if chat.running {
                    Answering(chat: chat)
                } else if let turn = endedTurn {
                    TurnEnd(turn: turn, device: shownName(turn.device))
                }
                ForEach(chat.queue) { message in
                    WaitingMessage(text: message.text, status: waiting(message)) {
                        Task { await chat.unqueue(message) }
                    }
                }
                if let message = chat.sendingShown {
                    WaitingMessage(text: message.text, status: Text(Words.Chat.sending))
                }
            }
            .frame(maxWidth: 760)
            .padding(Look.Space.l)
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
        guard !entry.text.isEmpty else { return }
        AccessibilityNotification.Announcement(String(replyText(entry.text).characters)).post()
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
            return Text(Words.Chat.waiting)
        }
        return Text(Words.Chat.waitingFrom(shownName(message.from)))
    }
}

// One row of the stored entries.
private enum Row: Identifiable {
    case said(id: String, text: String)  // the person's message
    case reply(id: String, text: String)  // what xenon wrote
    case work(id: String, items: [WorkItem])  // xenon's thoughts and tool calls between replies
    case stopped(id: String)  // under a reply whose turn was stopped

    var id: String {
        switch self {
        case .said(let id, _), .reply(let id, _), .work(let id, _), .stopped(let id): id
        }
    }

    var isSaid: Bool {
        if case .said = self {
            return true
        }
        return false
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
                if item.isTool {
                    replyWasThought(&rows)
                }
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

// Text written before a tool call is the model at work, not its reply: it
// folds into the turn's steps.
private func replyWasThought(_ rows: inout [Row]) {
    let start = (rows.lastIndex(where: \.isSaid) ?? -1) + 1
    var items: [WorkItem] = []
    var wrote = false
    for row in rows[start...] {
        switch row {
        case .reply(_, let text):
            items.append(.thought(text))
            wrote = true
        case .work(_, let earlier):
            items += earlier
        case .said, .stopped:
            break
        }
    }
    if wrote {
        rows.replaceSubrange(start..., with: [.work(id: rows[start].id, items: items)])
    }
}

private struct Said: View {
    let text: String

    var body: some View {
        Text(text)
            .textSelection(.enabled)
            .foregroundStyle(Look.onBubble)
            .padding(.horizontal, Look.Space.l)
            .padding(.vertical, Look.Space.s)
            .background(Look.bubble, in: RoundedRectangle(cornerRadius: Look.Radius.bubble, style: .continuous))
            .padding(.leading, Look.Space.xxxl)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel(Words.Chat.you(text))
    }
}

private struct Reply: View {
    let text: String
    let chat: OpenChat
    @State private var reporting = false

    var body: some View {
        let shown = replyText(text)
        Text(shown)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Words.Chat.xenonSaid(String(shown.characters)))
            #if os(iOS) || STORE
                // The menu takes the place of the copy menu that selection shows.
                .contextMenu {
                    Button(Words.Common.copy) { copy(String(shown.characters)) }
                    Button(Words.Chat.report) { reporting = true }
                }
                .sheet(isPresented: $reporting) {
                    ReportSheet(answer: String(shown.characters), chat: chat)
                }
            #endif
    }
}

private func copy(_ text: String) {
    #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    #else
        UIPasteboard.general.string = text
    #endif
}

// Reporting an answer stays in the app and names the account sending it: the
// note goes with the answer when the person presses Send.
private struct ReportSheet: View {
    let answer: String
    let chat: OpenChat
    @State private var note = ""
    @State private var sending = false
    @State private var sent = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !chat.account.isEmpty {
                        Text(Words.Chat.reportFrom(chat.account))
                            .font(.look(.headline))
                    }
                    TextField(Words.Chat.reportNote, text: $note, axis: .vertical)
                        .lineLimit(3...8)
                } footer: {
                    Text(Words.Chat.reportAbout)
                }
                Section {
                    Text(answer)
                        .foregroundStyle(Look.quiet)
                        .lineLimit(6)
                }
                if sent {
                    Text(Words.Chat.reportSent)
                }
                if let failure {
                    Label(failure, image: "warning")
                        .foregroundStyle(Look.fail)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Words.Chat.report)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sent ? Words.Common.done : Words.Common.cancel) { dismiss() }
                }
                if !sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(Words.Chat.send, action: go)
                            .disabled(sending)
                    }
                }
            }
        }
    }

    private func go() {
        sending = true
        Task {
            do {
                try await chat.report(answer, note: note)
                sent = true
                failure = nil
            } catch {
                failure = Words.Chat.sendFailed(error.said)
            }
            sending = false
        }
    }
}

// Folds the work between two replies into one line.
private struct WorkRow: View {
    let items: [WorkItem]

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Look.Space.xs) {
                ForEach(items.indices, id: \.self) { index in
                    switch items[index] {
                    case .thought(let text):
                        Text(text).italic()
                    case .tool(let name):
                        Label(toolName(name), image: "tool")
                    }
                }
            }
            .padding(.top, Look.Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)  // the list sits under its line, not centred
        } label: {
            summary
        }
        .font(.look(.subheadline))
        .foregroundStyle(Look.quiet)
    }

    // The one line the work folds into.
    private var summary: Text {
        let tools = items.filter(\.isTool).count
        return Text(tools == 0 ? Words.Chat.thought : Words.Chat.tools(tools))
    }
}

// The running turn, with its thinking folded away.
private struct Answering: View {
    let chat: OpenChat

    var body: some View {
        VStack(alignment: .leading, spacing: Look.Space.m) {
            if !chat.thinking.isEmpty {
                WorkRow(items: [.thought(chat.thinking)])
            }
            if !chat.reply.isEmpty {
                Reply(text: chat.reply, chat: chat)
            }
            HStack(spacing: Look.Space.s) {
                ProgressView()
                    .controlSize(.small)
                if let tool = chat.currentTool {
                    Text(toolName(tool))
                } else {
                    Text(Words.Chat.working)
                }
                if let since = chat.runningSince {
                    Text(timerInterval: since...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                }
            }
            .font(.look(.subheadline))
            .foregroundStyle(Look.quiet)
        }
    }
}

// How the last turn ended, when it didn't simply answer.
private struct TurnEnd: View {
    let turn: Turn
    let device: String  // the device it ran on, as people call it

    var body: some View {
        Group {
            switch turn.state {
            case .failed:
                Label {
                    VStack(alignment: .leading, spacing: Look.Space.xs) {
                        Text(Words.Chat.couldntFinish)
                        if let error = turn.error {
                            Text(Word.say(error))
                                .font(.look(.caption))
                                .foregroundStyle(Look.quiet)
                                .textSelection(.enabled)
                        }
                    }
                } icon: {
                    Image("warning")
                        .foregroundStyle(Look.fail)
                }
            case .stopped:
                Label(Words.Chat.stopped, image: "stop")
                    .foregroundStyle(Look.quiet)
            case .away:
                Label(turn.device.isEmpty ? Words.Chat.awayUnknown : Words.Chat.away(device), image: "offline")
                    .foregroundStyle(Look.quiet)
            case .running, .done:
                EmptyView()
            }
        }
        .font(.look(.subheadline))
    }
}

// A message not yet answered, which can be taken back while it's queued.
private struct WaitingMessage: View {
    let text: String
    let status: Text
    var remove: (() -> Void)?

    var body: some View {
        VStack(alignment: .trailing, spacing: Look.Space.xs) {
            Text(text)
                .padding(.horizontal, Look.Space.l)
                .padding(.vertical, Look.Space.s)
                .background(Look.container, in: RoundedRectangle(cornerRadius: Look.Radius.bubble, style: .continuous))
            HStack(spacing: Look.Space.xs) {
                status
                if let remove {
                    Button(action: remove) {
                        Label(Words.Chat.unqueue(text), image: "close")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            .font(.look(.caption))
            .foregroundStyle(Look.quiet)
        }
        .padding(.leading, Look.Space.xxxl)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
