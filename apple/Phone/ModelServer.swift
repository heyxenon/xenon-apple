import Foundation
import llama

// ModelServer runs llama.cpp's server inside the app, as iOS lets an app
// start no other process: Go asks for it with "serve_model", stops it with
// "stop_model_server", and hears "model_ended" when it returns.
enum ModelServer {
    private static let stack = 8 << 20 // the server needs more than a thread's usual stack

    // serve runs the server with Go's flags, then tells ended why it stopped,
    // or "" when it stopped as asked.
    static func serve(_ flags: [String], ended: @escaping @Sendable (String) -> Void) {
        let thread = Thread {
            var argv = (["llama-server"] + flags).map { strdup($0) }
            let code = llama_server_c(Int32(argv.count), &argv)
            argv.forEach { free($0) }
            // The server answers Ctrl-C itself; the app shouldn't from now on.
            signal(SIGTERM, SIG_DFL)
            signal(SIGINT, SIG_DFL)
            ended(code == 0 ? "" : "llama-server ended with code \(code)")
        }
        thread.stackSize = stack
        thread.name = "llama-server"
        thread.start()
    }

    // stop ends the server listening on port.
    static func stop(port: Int) {
        llama_server_terminate_port_c(Int32(port))
    }
}
