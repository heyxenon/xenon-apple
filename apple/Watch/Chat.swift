import Foundation

// The watch's chat with the device that answers: one question shown at a
// time, each answered with what came before.
@Observable
final class Chat {
    var asked = ""  // the question being answered, or answered last
    var reply = ""  // as it is written, then whole
    var answering = false
    var failure: String?
    @ObservationIgnored var watch: Watch?
    @ObservationIgnored private var id = UUID().uuidString
    @ObservationIgnored private var message = ""  // sent again as it is after an error, so it isn't answered twice

    func send(_ text: String, to device: String) {
        message = UUID().uuidString
        asked = text
        deliver(to: device)
    }

    func tryAgain(to device: String) {
        deliver(to: device)
    }

    func new() {
        id = UUID().uuidString
        asked = ""
        reply = ""
        failure = nil
        answering = false
    }

    // Sending reaches another device, so it runs off the main thread.
    private func deliver(to device: String) {
        reply = ""
        failure = nil
        answering = true
        let (chat, message, text) = (id, message, asked)
        Task.detached { [watch] in
            do {
                try watch?.send(device: device, chat: chat, message: message, text: text)
            } catch {
                await MainActor.run { [weak self] in
                    self?.failure = said(error)
                    self?.answering = false
                }
            }
        }
    }

    func onEvent(_ topic: String, _ body: Data) {
        guard let event = try? JSONDecoder().decode(Event.self, from: body), event.chat == id else { return }
        switch topic {
        case "step":
            if event.replyWasThought == true {
                reply = ""
            }
            reply += (event.parts ?? []).filter { $0.thought != true }.map(\.text).joined()
        case "reply":
            reply = event.text ?? reply
            answering = false
        case "turn" where event.state == "failed":
            failure = Word.say(event.error ?? "")
            answering = false
        default:
            break
        }
    }

    private struct Event: Decodable {
        let chat: String
        let state: String?  // a turn's
        let error: String?  // a failed turn's
        let parts: [Part]?  // a step's
        let replyWasThought: Bool?  // a step's, when what came before it was a note beside a tool call
        let text: String?  // a reply's
    }

    private struct Part: Decodable {
        let text: String
        let thought: Bool?
    }
}
