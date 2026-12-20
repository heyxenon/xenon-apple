import Foundation

// BroadcastLink is the line between the iPhone app and its broadcast
// extension: a Unix socket in their App Group. The extension sends each
// encoded frame after the time it was encoded, 8 bytes big-endian in
// microseconds; the app says what Go asks for. Each message is its length,
// 4 bytes big-endian, then itself.
final class BroadcastLink {
    static let group = "group.dev.xenon.ios"

    // What the app asks of the extension.
    struct Ask: Codable {
        var bitrate: Int?  // encode at this, while Go asks for frames
        var size: Int?  // the long side of the largest picture a watcher shows
        var keyFrame = false
        var stop: String?  // end the broadcast, with why for iOS to show
    }

    private let socket: Int32

    private init(_ socket: Int32) {
        self.socket = socket
        var on: Int32 = 1  // a write after the other end left fails rather than killing the process
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    // listening is the app's end, waiting for the extension.
    static func listening() throws -> BroadcastLink {
        unlink(try path())
        return try opened { socket, address, size in
            bind(socket, address, size) == 0 && listen(socket, 1) == 0
        }
    }

    // connected is the extension's end; it fails when xenon isn't running.
    static func connected() throws -> BroadcastLink {
        try opened { socket, address, size in connect(socket, address, size) == 0 }
    }

    // accept waits for the next extension, on the app's end.
    func accept() -> BroadcastLink? {
        let accepted = Darwin.accept(socket, nil, nil)
        return accepted >= 0 ? BroadcastLink(accepted) : nil
    }

    // send says whether message went: false once the other end left.
    @discardableResult
    func send(_ message: Data) -> Bool {
        withUnsafeBytes(of: UInt32(message.count).bigEndian) { write($0) } && message.withUnsafeBytes { write($0) }
    }

    // receive is the next message, or nil once the other end left.
    func receive() -> Data? {
        guard let length = read(4) else { return nil }
        return read(Int(length.reduce(0) { $0 << 8 | UInt32($1) }))
    }

    // close ends the link, and wakes a receive waiting on it.
    func close() {
        shutdown(socket, SHUT_RDWR)
        Darwin.close(socket)
    }

    // An unsigned build, such as one for the Simulator, has no App Group.
    private static func path() throws -> String {
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw POSIXError(.ENOENT)
        }
        return folder.appendingPathComponent("screen").path
    }

    private static func opened(_ use: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Bool) throws -> BroadcastLink {
        let file = try path()
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: file.utf8.prefix($0.count - 1)) }
        let used = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard socket >= 0, used else {
            let failed = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            Darwin.close(socket)
            throw failed
        }
        return BroadcastLink(socket)
    }

    private func write(_ bytes: UnsafeRawBufferPointer) -> Bool {
        var done = 0
        while done < bytes.count {
            let wrote = Darwin.write(socket, bytes.baseAddress! + done, bytes.count - done)
            if wrote <= 0 { return false }
            done += wrote
        }
        return true
    }

    private func read(_ count: Int) -> Data? {
        var data = Data(count: count)
        var done = 0
        while done < count {
            let got = data.withUnsafeMutableBytes { Darwin.read(socket, $0.baseAddress! + done, count - done) }
            if got <= 0 { return nil }
            done += got
        }
        return data
    }
}
