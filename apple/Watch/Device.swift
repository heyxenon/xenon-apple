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
        var model = "" // the model it answers with, or "" when it can't answer
    }

    private struct Code: Decodable {
        let code: String
    }

    var error: String?
    var code: String? // to type on a device in the network, which adds this watch
    var removed = false // the network stopped taking this watch's keys
    var name: String?
    var peers: [Peer] = []
    let chat = Chat()

    // The device that answers, kept for the next launch.
    var thinkOn = UserDefaults.standard.string(forKey: "thinkOn") ?? "" {
        didSet { UserDefaults.standard.set(thinkOn, forKey: "thinkOn") }
    }

    @ObservationIgnored private var watch: Watch?

    init() {
        start()
    }

    // Joins on a thread of its own, as joining waits for the code to be typed.
    func start() {
        error = nil
        let watch = Watch(settings: Settings(hostname: hostname, label: WKInterfaceDevice.current().name, thinkOn: thinkOn), host: self)
        self.watch = watch
        chat.watch = watch
        Thread {
            do {
                try watch.start()
            } catch {
                DispatchQueue.main.async { self.error = said(error) }
            }
        }.start()
    }

    // The device thought on, while it's online.
    var answerer: Peer? {
        peers.first { $0.name == thinkOn }
    }

    func event(topic: String, body: String) {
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
            default:
                break
            }
        }
    }

    // The core's Host.Secret and Host.SetSecret, kept in the watch's keychain.
    func secret(name: String) -> String {
        (try? keys.string(forKey: name)) ?? ""
    }

    // An empty secret forgets the one kept, as the core does to forget a key.
    func setSecret(name: String, secret: String) {
        if secret.isEmpty {
            try? keys.removeObject(forKey: name)
        } else {
            try? keys.setString(secret, forKey: name)
        }
    }
}

// What the core said went wrong, in the person's language.
func said(_ error: Error) -> String {
    if case let WatchError.Failed(why) = error {
        return Word.say(why)
    }
    return error.localizedDescription
}

private let hostname = "apple-watch"

// The watch's identity on the network, in its keychain.
private let keys = Valet.valet(with: Identifier(nonEmpty: "xenon")!, accessibility: .afterFirstUnlock)
