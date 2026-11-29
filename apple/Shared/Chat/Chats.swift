import Foundation
import Observation
import Xenon

// The shapes follow shared/libxenon/chats/README.md, keeping only the fields
// the screens show.

struct Chat: Decodable, Identifiable {
    let id: String
    let title: String
    var turn: Turn? // its last turn, which may still be running
}

// One stored step of a chat: what the person said, or what xenon wrote,
// thought or called.
struct Entry: Decodable, Identifiable {
    let id: String
    let author: String // "user" or "xenon"
    let parts: [Part]
    let stopped: Bool? // true on what a reply had written when it was stopped

    // What it says, without its thoughts.
    var text: String {
        parts.filter { $0.thought != true }.compactMap(\.text).joined()
    }
}

// A piece of an entry or a step: text, a thought, or a tool call.
struct Part: Decodable {
    struct Call: Decodable {
        let name: String
    }

    let text: String?
    let thought: Bool?
    let functionCall: Call?
}

struct Queued: Decodable, Identifiable {
    let id: String
    let text: String
    let from: String // the device it was sent from
}

struct Turn: Decodable {
    enum State: String, Decodable {
        case running, done, stopped, failed, away
    }

    let chat: String
    let device: String
    let state: State
    let error: String?
}

// Chats keeps the list of chats and the chat on screen.
@Observable
final class Chats {
    private(set) var list: [Chat] = []
    private(set) var listed = false // the list was read, so empty means no chats
    private(set) var open = OpenChat(id: "", turn: nil, xenon: nil)
    // The chat whose turn ran here while a tool lacked access, which offers
    // Continue until it's sent.
    private(set) var continueIn: String?
    // Why the list couldn't be read or a chat couldn't be deleted.
    private(set) var failure: String?
    // Set on each start, since a restart makes a new one.
    @ObservationIgnored var xenon: BindXenon? {
        didSet { open.xenon = xenon }
    }
    // Together they tell which chat offers Continue.
    @ObservationIgnored var gate: Gate?
    @ObservationIgnored var thisDevice = ""
    // What people call a device, as Devices shows it.
    @ObservationIgnored var shownName: (String) -> String = { $0 }
    // Each chat's last message that failed to send, a new chat's under "",
    // resent with the same ID so no device answers it twice.
    @ObservationIgnored private var unsent: [String: Queued] = [:]
    // A chats event is newer than a list read under way.
    @ObservationIgnored private var listHeard = false

    @MainActor
    func loadList() async {
        guard let xenon else { return }
        do {
            let read: [Chat] = try await xenon.callInBackground("chats", [:])
            if !listHeard {
                list = read
            }
            listed = true
            failure = nil
        } catch {
            failure = Words.Chat.listFailed(error.said)
        }
    }

    // nil shows a new chat.
    @MainActor
    func show(_ id: String?) {
        let id = id ?? ""
        guard id != open.id else { return }
        let chat = OpenChat(id: id, turn: list.first { $0.id == id }?.turn, xenon: xenon)
        open = chat
        Task { await chat.load() }
    }

    // Starts the chat if it's new, and reports whether the text went.
    @MainActor
    @discardableResult
    func send(_ text: String) async -> Bool {
        let chat = open
        let key = chat.id
        var message = Queued(id: UUID().uuidString, text: text, from: thisDevice)
        if let earlier = unsent[key], earlier.text == text {
            message = earlier
        }
        let sent = await chat.send(message)
        unsent[key] = sent ? nil : message
        return sent
    }

    // The box empties at once and gets the text back if it didn't go.
    @MainActor
    func sendDraft() async {
        let chat = open
        let text = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, chat.sending == nil else { return }
        chat.draft = ""
        let sent = await send(text)
        if !sent {
            chat.draft = chat.draft.isEmpty ? text : text + "\n" + chat.draft
        }
    }

    // The chat on screen ran here while a tool lacked access, and its turn has ended.
    var offersContinue: Bool {
        continueIn == open.id && gate?.missing.isEmpty == false && !open.running
    }

    // The person has allowed what the tool lacked, so xenon tries again.
    @MainActor
    func continueTurn() async {
        continued()
        await send(Words.Chat.continueMessage)
    }

    // Puts Continue away, sent or not.
    func continued() {
        continueIn = nil
        gate?.continued()
    }

    // For the menu bar, which stops chats that aren't on screen.
    @MainActor
    func stop(_ id: String) async {
        failure = await run(xenon, "stop", ["chat": id], failed: Words.Chat.stopFailed)
    }

    // The new title reaches the list with the next chats event.
    @MainActor
    func rename(_ id: String, to title: String) async {
        failure = await run(xenon, "rename", ["chat": id, "title": title], failed: Words.Chat.renameFailed)
    }

    // Deletes it on every device.
    @MainActor
    func delete(_ id: String) async {
        failure = await run(xenon, "delete", ["chat": id], failed: Words.Chat.deleteFailed)
    }

    // Called on the main thread.
    func onEvent(_ topic: String, _ body: Data) {
        if topic == "chats" {
            if let chats = try? JSONDecoder().decode([Chat].self, from: body) {
                list = chats
                listed = true
                listHeard = true
                failure = nil
            }
            return
        }
        if topic == "turn", let turn = try? JSONDecoder().decode(Turn.self, from: body) {
            if let index = list.firstIndex(where: { $0.id == turn.chat }) {
                list[index].turn = turn
            }
            // This device runs one turn at a time, so a tool that lacked
            // access here belongs to the turn that just ended here.
            let ranHere = turn.device.isEmpty || turn.device == thisDevice
            if turn.state != .running, ranHere, gate?.missing.isEmpty == false {
                continueIn = turn.chat
            }
        }
        open.onEvent(topic, body)
    }
}

// The chat on screen: what it holds, the reply streaming in, and what waits
// for its next turn.
@Observable
final class OpenChat {
    private(set) var id: String // "" until the first message starts the chat
    private(set) var entries: [Entry] = []
    private(set) var turn: Turn?
    private(set) var runningSince: Date? // when this screen saw the running turn start
    private(set) var lastTook: Duration? // how long the last turn this screen saw took
    private(set) var queue: [Queued] = []
    // Messages the running turn took off the queue, shown until their entry
    // is stored so they don't vanish.
    private(set) var beingAnswered: [Queued] = []
    // What the model has thought and written so far, until xenon's entry
    // stores it.
    private(set) var thinking = ""
    private(set) var reply = ""
    var draft = ""
    private(set) var loading: Bool
    // The message on its way; send can take about 20 seconds when another
    // device runs the chat.
    private(set) var sending: Queued?
    private(set) var readFailure: String? // why the chat couldn't be read
    private(set) var failure: String? // why the last send, stop or unqueue failed
    @ObservationIgnored var xenon: BindXenon?
    // Events that came before a new chat's first send answered with its ID.
    @ObservationIgnored private var early: [(topic: String, body: Data)] = []
    // A queue event, or a whole history, is newer than what load reads.
    @ObservationIgnored private var queueHeard = false
    @ObservationIgnored private var wholeHeard = false

    var running: Bool { turn?.state == .running }

    // The last tool the running turn called, if any.
    var currentTool: String? {
        // Until the turn stores its messages, the last entries are the
        // previous turn's.
        guard running, beingAnswered.isEmpty else { return nil }
        for entry in entries.reversed() {
            if entry.author == "user" {
                return nil
            }
            if let call = entry.parts.last(where: { $0.functionCall != nil })?.functionCall {
                return call.name
            }
        }
        return nil
    }

    // Hidden once the message shows as queued or being answered.
    var sendingShown: Queued? {
        guard let sending else { return nil }
        let arrived = (queue + beingAnswered).contains { $0.id == sending.id }
        return arrived ? nil : sending
    }

    init(id: String, turn: Turn?, xenon: BindXenon?) {
        self.id = id
        self.turn = turn
        self.xenon = xenon
        loading = !id.isEmpty // load clears it when done
        runningSince = turn?.state == .running ? .now : nil
    }

    @MainActor
    func load() async {
        defer { loading = false }
        guard let xenon, !id.isEmpty else { return }
        do {
            let stored: [Entry] = try await xenon.callInBackground("history", ["chat": id])
            let waiting: [Queued] = try await xenon.callInBackground("queue", ["chat": id])
            // Keep what came as events while these were read.
            if !wholeHeard {
                let read = Set(stored.map(\.id))
                entries = stored + entries.filter { !read.contains($0.id) }
            }
            if !queueHeard {
                queue = waiting
            }
        } catch {
            readFailure = error.said
        }
    }

    // Starts the chat if it's new, and reports whether the message went.
    @MainActor
    func send(_ message: Queued) async -> Bool {
        guard let xenon, sending == nil else { return false }
        sending = message
        failure = nil
        defer {
            sending = nil
            early = []
        }
        do {
            let sent: Sent = try await xenon.callInBackground("send", ["chat": id, "text": message.text, "message": message.id])
            id = sent.chat
            for event in early {
                onEvent(event.topic, event.body)
            }
            return true
        } catch {
            failure = Words.Chat.sendFailed(error.said)
            return false
        }
    }

    // The queue stays.
    @MainActor
    func stop() async {
        failure = await run(xenon, "stop", ["chat": id], failed: Words.Chat.stopFailed)
    }

    // Fails once the message's turn has started.
    @MainActor
    func unqueue(_ message: Queued) async {
        failure = await run(xenon, "unqueue", ["chat": id, "message": message.id], failed: Words.Chat.unqueueFailed)
    }

    // Events about other chats are ignored.
    func onEvent(_ topic: String, _ body: Data) {
        let decoder = JSONDecoder()
        guard let chat = try? decoder.decode(About.self, from: body).chat else { return }
        guard chat == id else {
            if id.isEmpty && sending != nil {
                early.append((topic, body))
            }
            return
        }
        switch topic {
        case "turn":
            if let turn = try? decoder.decode(Turn.self, from: body) {
                onTurn(turn)
            }
        case "history":
            if let news = try? decoder.decode(HistoryNews.self, from: body) {
                onHistory(news.entries, whole: news.whole ?? false)
            }
        case "step":
            if let news = try? decoder.decode(StepNews.self, from: body) {
                onStep(news.parts)
            }
        case "queue":
            if let news = try? decoder.decode(QueueNews.self, from: body) {
                queue = news.queue
                queueHeard = true
            }
        default:
            break
        }
    }

    private func onTurn(_ new: Turn) {
        if new.state == .running && !running {
            // The turn takes every waiting message.
            beingAnswered = queue
            runningSince = .now
        }
        if new.state != .running {
            if let runningSince {
                lastTook = .seconds(Date.now.timeIntervalSince(runningSince))
            }
            runningSince = nil
            beingAnswered = []
            thinking = ""
            reply = ""
        }
        turn = new
    }

    private func onHistory(_ added: [Entry], whole: Bool) {
        if whole {
            entries = added
            wholeHeard = true
        } else {
            let known = Set(entries.map(\.id))
            entries += added.filter { !known.contains($0.id) }
        }
        if added.contains(where: { $0.author == "user" }) {
            beingAnswered = []
        }
        if added.contains(where: { $0.author == "xenon" }) {
            thinking = ""
            reply = ""
        }
    }

    // Thoughts add to the thinking, and text to the reply.
    private func onStep(_ parts: [Part]) {
        for part in parts {
            if part.thought == true {
                thinking += part.text ?? ""
            } else {
                reply += part.text ?? ""
            }
        }
    }

    // The bodies of send's answer and of the events.
    private struct Sent: Decodable {
        let chat: String
    }

    private struct About: Decodable {
        let chat: String
    }

    private struct HistoryNews: Decodable {
        let entries: [Entry]
        let whole: Bool?
    }

    private struct StepNews: Decodable {
        let parts: [Part]
    }

    private struct QueueNews: Decodable {
        let queue: [Queued]
    }
}

// Runs a call that answers {}, and says why it failed, or nil when it didn't.
@MainActor
private func run(_ xenon: BindXenon?, _ name: String, _ args: [String: String], failed: (String) -> String) async -> String? {
    do {
        try await xenon?.runInBackground(name, args)
        return nil
    } catch {
        return failed(error.said)
    }
}
