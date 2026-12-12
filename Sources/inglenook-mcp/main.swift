// inglenook-mcp: the command Claude Desktop (or any MCP client) launches to use Inglenook.
//
// It passes MCP messages between the client's standard input and output and the Inglenook Mac
// app's socket. It holds no data and makes no network connections. If the app isn't open and
// unlocked, it answers by itself with a message saying so.
//
// Usage: inglenook-mcp [--socket PATH]
// Default socket: ~/Library/Containers/com.thisnamespace.inglenook.mac/Data/hb.sock

import Foundation
import InglenookCore
import InglenookSocket
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

signal(SIGPIPE, SIG_IGN)

let arguments = CommandLine.arguments
let socketPath: String = {
    if let index = arguments.firstIndex(of: "--socket"), index + 1 < arguments.count { return arguments[index + 1] }
    if let fromEnvironment = ProcessInfo.processInfo.environment["INGLENOOK_SOCKET"] { return fromEnvironment }
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return home + "/Library/Containers/com.thisnamespace.inglenook.mac/Data/hb.sock"
}()

func writeOut(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

if let socket = try? LineSocket.connect(path: socketPath) {
    // Client to Inglenook on a background thread; Inglenook to client on this one.
    Thread.detachNewThread {
        let input = LineReader(fd: STDIN_FILENO)
        while let line = input.next() {
            if !LineSocket.writeLine(socket, line) { break }
        }
        LineSocket.closeWriting(socket)
    }
    let replies = LineReader(fd: socket)
    while let line = replies.next() {
        writeOut(line)
    }
    exit(0)
} else {
    // Inglenook isn't listening: answer so the client shows a clear message rather than a failure.
    let handler = MCPHandler(source: nil)
    let input = LineReader(fd: STDIN_FILENO)
    while let line = input.next() {
        if let reply = await handler.handle(line) { writeOut(reply) }
    }
    exit(0)
}
