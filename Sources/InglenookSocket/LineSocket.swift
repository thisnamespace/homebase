import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A Unix domain socket that carries one JSON message per line, the shape MCP's stdio transport uses.
/// It never touches the network: the socket is a file, readable only by the user who owns it.
public enum LineSocketError: Error, Equatable {
    case pathTooLong
    case system(String, Int32)
}

public enum LineSocket {
    #if canImport(Glibc)
    static let streamType = Int32(SOCK_STREAM.rawValue)
    #else
    static let streamType = SOCK_STREAM
    #endif

    static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { throw LineSocketError.pathTooLong }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
        }
        return address
    }

    static func newSocket() throws -> Int32 {
        let fd = socket(AF_UNIX, streamType, 0)
        guard fd >= 0 else { throw LineSocketError.system("socket", errno) }
        #if canImport(Darwin)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        return fd
    }

    /// Connects to a listening socket. Throws if nothing is listening, for example when the app is closed.
    public static func connect(path: String) throws -> Int32 {
        var address = try address(path)
        let fd = try newSocket()
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                #if canImport(Darwin)
                Darwin.connect(fd, generic, socklen_t(MemoryLayout<sockaddr_un>.size))
                #else
                Glibc.connect(fd, generic, socklen_t(MemoryLayout<sockaddr_un>.size))
                #endif
            }
        }
        guard result == 0 else {
            let code = errno
            close(fd)
            throw LineSocketError.system("connect", code)
        }
        return fd
    }

    /// Writes one line, adding the newline. Returns false if the other side has gone.
    @discardableResult
    public static func writeLine(_ fd: Int32, _ line: String) -> Bool {
        let bytes = Array((line + "\n").utf8)
        var offset = 0
        while offset < bytes.count {
            let written = bytes[offset...].withUnsafeBytes { buffer -> Int in
                #if canImport(Glibc)
                send(fd, buffer.baseAddress, buffer.count, Int32(MSG_NOSIGNAL))
                #else
                send(fd, buffer.baseAddress, buffer.count, 0)
                #endif
            }
            if written < 0 && errno == EINTR { continue }
            if written <= 0 { return false }
            offset += written
        }
        return true
    }

    public static func closeWriting(_ fd: Int32) {
        shutdown(fd, Int32(SHUT_WR))
    }
}

/// Reads newline-separated lines from a file descriptor: a socket or standard input.
public final class LineReader {
    private let fd: Int32
    private var buffer: [UInt8] = []
    /// Lines longer than this are dropped, so a runaway client can't fill memory.
    public static let maxLineBytes = 1_048_576

    public init(fd: Int32) {
        self.fd = fd
    }

    /// The next line without its newline, or nil at end of input.
    public func next() -> String? {
        var chunk = [UInt8](repeating: 0, count: 8192)
        while true {
            if let newline = buffer.firstIndex(of: 10) {
                let line = buffer[..<newline]
                buffer.removeSubrange(...newline)
                return String(decoding: line, as: UTF8.self)
            }
            if buffer.count > LineReader.maxLineBytes { buffer.removeAll() }
            let count = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if count < 0 && errno == EINTR { continue }
            if count <= 0 {
                guard !buffer.isEmpty else { return nil }
                let rest = buffer
                buffer.removeAll()
                return String(decoding: rest, as: UTF8.self)
            }
            buffer.append(contentsOf: chunk[0..<count])
        }
    }
}

/// Listens on a socket file and answers each line with `handler`. One thread per connection;
/// lines on a connection are handled in order.
public final class LineSocketServer: @unchecked Sendable {
    public typealias Handler = @Sendable (String) async -> String?

    public let path: String
    private let handler: Handler
    private let lock = NSLock()
    private var listener: Int32 = -1
    private var running = false
    /// Connections being served. One AI app holds one, so a handful is plenty; any more are
    /// closed straight away, so a runaway client can't tie up a thread each.
    public static let maxConnections = 8
    private var connections = 0

    public init(path: String, handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    deinit { stop() }

    public var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return running
    }

    public func start() throws {
        lock.lock(); defer { lock.unlock() }
        guard !running else { return }
        var address = try LineSocket.address(path)
        unlink(path)
        let fd = try LineSocket.newSocket()
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            close(fd)
            throw LineSocketError.system("bind", code)
        }
        // Only the owner may connect.
        chmod(path, 0o600)
        guard listen(fd, 4) == 0 else {
            let code = errno
            close(fd)
            unlink(path)
            throw LineSocketError.system("listen", code)
        }
        listener = fd
        running = true
        Thread.detachNewThread { [self] in acceptLoop(fd) }
    }

    public func stop() {
        lock.lock(); defer { lock.unlock() }
        guard running else { return }
        running = false
        shutdown(listener, Int32(SHUT_RDWR))
        close(listener)
        listener = -1
        unlink(path)
    }

    private func acceptLoop(_ fd: Int32) {
        while isRunning {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return
            }
            #if canImport(Darwin)
            // The socket file is owner-only already. Ask the kernel as well, so a connection
            // from another user is closed even if the file's permissions were ever loosened.
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else {
                close(client)
                continue
            }
            var one: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            #endif
            lock.lock()
            let full = connections >= Self.maxConnections
            if !full { connections += 1 }
            lock.unlock()
            if full {
                close(client)
                continue
            }
            Thread.detachNewThread { [self] in
                serve(client)
                lock.lock()
                connections -= 1
                lock.unlock()
            }
        }
    }

    private func serve(_ client: Int32) {
        defer { close(client) }
        let reader = LineReader(fd: client)
        let handler = self.handler
        while isRunning, let line = reader.next() {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let reply = ReplyBox()
            Task {
                reply.value = await handler(line)
                reply.done.signal()
            }
            reply.done.wait()
            if let text = reply.value, !LineSocket.writeLine(client, text) { return }
        }
    }
}

/// Carries a reply from the handler's task back to the connection thread, which waits on a semaphore.
private final class ReplyBox: @unchecked Sendable {
    var value: String?
    let done = DispatchSemaphore(value: 0)
}
