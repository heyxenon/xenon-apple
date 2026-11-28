import Foundation

// This Mac's screen on the other devices: capturing while Go asks for
// frames, and ending a watch or a control from here.
extension Device {
    // Ends every watch of this screen.
    func stopShowing() {
        call("stopShowing", [String: String]())
    }

    // Ends every watch of this screen because it couldn't be captured, and
    // each watcher hears why.
    func stopShowing(why: String) {
        call("stopShowing", ["why": why])
    }

    // Ends the control of this device by the one pressing on it now.
    func stopControl() {
        call("stopControl", [String: String]())
    }

    // Go's "encode": capture and encode while anyone watches, at the bitrate
    // and size that suit them all.
    func encode(_ asked: Encode) {
        encoding = asked.on
        guard asked.on, let bitrate = asked.bitrate else {
            sharing?.stop()
            sharing = nil
            return
        }
        let longest = Sharing.longest(fitting: asked.size)
        if let sharing, sharing.longest == longest {
            sharing.retune(bitrate)
            return
        }
        Task { @MainActor [self] in
            do {
                let started = try await Sharing(longest: longest, bitrate: bitrate, sent: { [xenon] in xenon?.shareFrame($0, micros: $1) },
                                                stopped: { self.stopShowing() })
                guard encoding else { return started.stop() } // the watchers left while it started
                sharing?.stop()
                sharing = started
            } catch {
                stopShowing(why: error.localizedDescription) // the watchers would wait for a picture that isn't coming
                said = error.localizedDescription
            }
        }
    }
}

// Go's "encode".
struct Encode: Decodable {
    let on: Bool
    let bitrate: Int? // bits a second, while on
    let size: Int? // the long side of the largest picture a watcher shows, when one said
}
