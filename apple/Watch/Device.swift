import Foundation
import Valet
import WatchKit

// Runs the watch's core and keeps what the screens show.
@Observable
final class Device: Host, @unchecked Sendable {
    struct Peer: Decodable, Identifiable {
        let name: String
        let online: Bool
        let state: State
        var id: String { name }

        // A device's own label is known only once it told it.
        var shownName: String {
            state.label.isEmpty ? name : state.label
        }

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case online = "Online"
            case state = "State"
        }
    }

    // The parts of a device's state the watch reads.
    struct State: Decodable {
        var label = ""
        var kind = ""
        var platform = ""
        var model = ""  // the model it answers with, or "" when it can't answer
    }

    private struct Code: Decodable {
        let code: String
    }

    var error: String?
    var code: String?  // to type on a device in the network, which adds this watch
    var removed = false  // the network stopped taking this watch's keys
    var name: String?
    var peers: [Peer] = []
    let chat = Chat()
    let talk = Talk()

    // The device that answers, kept for the next launch.
    var thinkOn = UserDefaults.standard.string(forKey: "thinkOn") ?? "" {
        didSet { UserDefaults.standard.set(thinkOn, forKey: "thinkOn") }
    }

    @ObservationIgnored private var watch: Watch?

    init() {
        start()
        #if HEARS_FILES
            talk.hearFiles { [unowned self] in thinkOn }
        #endif
    }

    // Joins on a thread of its own, as joining waits for the code to be typed.
    func start() {
        error = nil
        let watch = Watch(settings: Settings(hostname: hostname, label: WKInterfaceDevice.current().name), host: self)
        self.watch = watch
        chat.watch = watch
        talk.watch = watch
        Thread {
            do {
                try watch.start()
            } catch {
                DispatchQueue.main.async { self.error = said(error) }
            }
        }.start()
    }

    // A join cut short by a suspension finishes with the keys it kept; links may be stale.
    func woke() {
        if name == nil, error != nil { return start() }
        watch?.woke()
    }

    // The device thought on, while it's online.
    var answerer: Peer? {
        peers.first { $0.name == thinkOn }
    }

    func event(topic: String, body: String) {
        // What the device talked to says keeps its order with its speech, so it goes straight to the sound.
        switch topic {
        case "speak":
            let said = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["text"] as? String
            return talk.sound.say(said ?? "")
        case "hush":
            return talk.sound.hush()
        default:
            break
        }
        let body = Data(body.utf8)
        DispatchQueue.main.async { [self] in
            switch topic {
            case "code":
                code = (try? JSONDecoder().decode(Code.self, from: body))?.code
            case "removed":
                removed = true
            case "up":
                name = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["Name"] as? String
                code = nil
                removed = false
            case "peers":
                peers = (try? JSONDecoder().decode([Peer].self, from: body)) ?? []
            case "turn", "step", "reply":
                chat.onEvent(topic, body)
            case "talk", "speaking", "hearing":
                talk.onEvent(topic, body)
            default:
                break
            }
        }
    }

    // The core's Host.Secret and Host.SetSecret, kept in the watch's keychain.
    func secret(name: String) throws -> String {
        do {
            return try keys.string(forKey: name)
        } catch KeychainError.itemNotFound {
            return ""
        }
    }

    // An empty secret forgets the one kept, as the core does to forget a key.
    func setSecret(name: String, secret: String) throws {
        guard !secret.isEmpty else {
            return try keys.removeObject(forKey: name)
        }
        try keys.setString(secret, forKey: name)
    }
}

// The core's Host.Speech and Host.Played: the voice of the device talked to.
extension Device {
    func speech(pcm: Data) {
        talk.sound.play(pcm)
    }

    func played() -> Int64 {
        talk.sound.played()
    }
}

// The core's Host.Fetch: watchOS lets apps network only through URLSession,
// so the relay's streams and the join service go through it.
extension Device {
    func fetch(method: String, url: String, body: Data) -> Fetched {
        guard let url = URL(string: url) else { return Fetched(status: 0, body: Data()) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body.isEmpty ? nil : body
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var fetched = Fetched(status: 0, body: Data())
        session.dataTask(with: request) { data, response, _ in
            fetched = Fetched(status: UInt16((response as? HTTPURLResponse)?.statusCode ?? 0), body: data ?? Data())
            done.signal()
        }.resume()
        done.wait()  // the core calls it off its async threads, and waits for the answer
        return fetched
    }
}

// What the core said went wrong, in the person's language.
func said(_ error: Error) -> String {
    if case WatchError.Failed(let why) = error {
        return Word.say(why)
    }
    return error.localizedDescription
}

private let hostname = "apple-watch"

// A relay's poll waits 25 seconds for bytes, so a request may take longer than that.
private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 40
    return URLSession(configuration: configuration)
}()

// The watch's identity on the network, in its keychain.
private let keys = Valet.valet(with: Identifier(nonEmpty: "xenon")!, accessibility: .afterFirstUnlock)
