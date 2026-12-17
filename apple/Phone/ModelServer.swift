import Foundation
import llama

// ModelServer runs llama.cpp's server inside the app for Go's local model, as
// iOS lets an app start no other program.
enum ModelServer {
    private static let stack = 8 << 20  // the server needs more than a thread's usual 512 KB

    // serve runs the server with Go's flags on a thread of its own, then
    // tells ended why it returned: "" when it stopped as asked, else "crashed".
    static func serve(_ flags: [String], ended: @escaping @Sendable (String) -> Void) {
        let thread = Thread {
            var argv = (["llama-server"] + flags).map { strdup($0) }
            let code = llama_server_c(Int32(argv.count), &argv)
            for arg in argv { free(arg) }
            // The server answers Ctrl-C itself while it runs; nothing does once it returned.
            signal(SIGTERM, SIG_DFL)
            signal(SIGINT, SIG_DFL)
            ended(code == 0 ? "" : "crashed")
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
