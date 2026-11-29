import Foundation

// This Mac's screen on the other devices: capturing while Go asks for frames.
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

    // Go's "encode": capture and encode while anyone watches, at the bitrate
    // and size that suit them all.
    func encode(_ asked: Encode) {
        encoding = asked.on
        guard asked.on, let bitrate = asked.bitrate else { return stopSharing() }
        let longest = Encoder.longest(fitting: asked.size)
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

    // Go's "keyframe".
    func keyFrame() {
        sharing?.keyFrame()
    }

    func stopSharing() {
        sharing?.stop()
        sharing = nil
    }
}
