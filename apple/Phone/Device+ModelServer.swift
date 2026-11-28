import Foundation

// Go's local model on this iPhone: the app runs llama.cpp's server for it.
extension Device {
    // Go's "serve_model" {"args":[…]}: the server's flags, without its name.
    func serveModel(_ body: Data) {
        guard let asked = try? JSONDecoder().decode([String: [String]].self, from: body), let flags = asked["args"] else { return }
        ModelServer.serve(flags) { [xenon] why in
            let ended = String(decoding: try! JSONEncoder().encode(["why": why]), as: UTF8.self)
            _ = try? xenon?.call("model_ended", args: ended)
        }
    }

    // Go's "stop_model_server" {"port":N}.
    func stopModelServer(_ body: Data) {
        guard let asked = try? JSONDecoder().decode([String: Int].self, from: body), let port = asked["port"] else { return }
        ModelServer.stop(port: port)
    }
}
