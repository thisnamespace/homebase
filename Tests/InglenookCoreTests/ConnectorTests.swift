import Foundation
import Testing
@testable import InglenookCore
import InglenookSocket

/// A stand-in for the Mac app: fixed data, and a record of what it was asked to do.
actor FakeSource: ConnectorSource {
    var snapshotToServe: ConnectorSnapshot?
    var queued: [ProposedAction] = []
    var recorded: [(String, [ConnectorID])] = []

    init(_ snapshot: ConnectorSnapshot?) { snapshotToServe = snapshot }

    func snapshot(days: Int) async -> ConnectorSnapshot? { snapshotToServe }
    func queue(_ action: ProposedAction) async -> String {
        queued.append(action)
        return "Queued"
    }
    func record(tool: String, sources: [ConnectorID]) async { recorded.append((tool, sources)) }
}

@Suite("Connector for AI apps on the Mac")
struct ConnectorTests {
    static let swim = FamilyEvent(id: "e1", title: "Swimming", start: Date(timeIntervalSince1970: 1_800_000_000),
                                  end: Date(timeIntervalSince1970: 1_800_003_600), calendarID: "c1",
                                  location: "Leisure centre", person: "Ella")

    func snapshot(calendar: CloudVisibility, enabled: Bool = true, calendarAccess: AccessLevel = .read) -> ConnectorSnapshot {
        var policy = AccessPolicy()
        policy.set(Grant(access: calendarAccess, cloudVisibility: calendar), for: .calendar)
        return ConnectorSnapshot(enabled: enabled, policy: policy, events: [Self.swim])
    }

    func call(_ handler: MCPHandler, _ tool: String, _ arguments: String = "{}") async throws -> (text: String, isError: Bool) {
        let line = #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments)}}"#
        let reply = try #require(await handler.handle(line))
        let json = try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
        let result = try #require(json["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? false)
    }

    @Test func initializeAgreesOnASupportedVersion() async throws {
        let handler = MCPHandler(source: nil)
        let reply = try #require(await handler.handle(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#))
        #expect(reply.contains(#""protocolVersion":"2025-03-26""#))
        #expect(reply.contains(#""name":"inglenook""#))
    }

    @Test func notificationsGetNoReply() async {
        let handler = MCPHandler(source: nil)
        #expect(await handler.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    }

    @Test func unknownMethodsAndBadJSONAreErrors() async throws {
        let handler = MCPHandler(source: nil)
        let unknown = try #require(await handler.handle(#"{"jsonrpc":"2.0","id":2,"method":"resources/list"}"#))
        #expect(unknown.contains("-32601"))
        let broken = try #require(await handler.handle("not json"))
        #expect(broken.contains("-32700"))
    }

    @Test func listsFiveTools() async throws {
        let reply = try #require(await MCPHandler(source: nil).handle(#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#))
        for name in ["inglenook_upcoming", "inglenook_clashes", "inglenook_reminders", "inglenook_memory", "inglenook_propose_action"] {
            #expect(reply.contains(name))
        }
    }

    @Test func lockedOrClosedAppSaysSo() async throws {
        let closed = try await call(MCPHandler(source: nil), "inglenook_upcoming")
        #expect(closed.isError)
        #expect(closed.text == MCPHandler.lockedMessage)
        let locked = try await call(MCPHandler(source: FakeSource(nil)), "inglenook_upcoming")
        #expect(locked.text == MCPHandler.lockedMessage)
    }

    @Test func switchedOffConnectorShowsNothing() async throws {
        let source = FakeSource(snapshot(calendar: .full, enabled: false))
        let result = try await call(MCPHandler(source: source), "inglenook_upcoming")
        #expect(result.text == MCPHandler.lockedMessage)
        #expect(await source.recorded.isEmpty)
    }

    @Test func aiAppsSeeOnlyTheCloudVisibility() async throws {
        let hidden = try await call(MCPHandler(source: FakeSource(snapshot(calendar: .none))), "inglenook_upcoming")
        #expect(!hidden.text.contains("Swimming"))
        #expect(hidden.text.contains("hasn't shared Calendars"))

        let summary = try await call(MCPHandler(source: FakeSource(snapshot(calendar: .summary))), "inglenook_upcoming")
        #expect(summary.text.contains("Swimming"))
        #expect(!summary.text.contains("Leisure centre"))
        #expect(!summary.text.contains("Ella"))

        let full = try await call(MCPHandler(source: FakeSource(snapshot(calendar: .full))), "inglenook_upcoming")
        #expect(full.text.contains("Leisure centre"))
    }

    @Test func everyReadIsRecordedForTheSentLog() async throws {
        let source = FakeSource(snapshot(calendar: .summary))
        _ = try await call(MCPHandler(source: source), "inglenook_upcoming")
        let recorded = await source.recorded
        #expect(recorded.count == 1)
        #expect(recorded.first?.0 == "inglenook_upcoming")
        #expect(recorded.first?.1 == [.calendar])
    }

    @Test func proposalsAreQueuedNeverRun() async throws {
        let source = FakeSource(snapshot(calendar: .full, calendarAccess: .readWrite))
        let result = try await call(MCPHandler(source: source), "inglenook_propose_action",
                                    #"{"tool":"calendar.create","arguments":{"title":"Dentist","start":"2026-12-09T09:00"}}"#)
        #expect(!result.isError)
        let queued = await source.queued
        #expect(queued.map(\.tool) == ["calendar.create"])
        #expect(queued.first?.arguments["title"] == "Dentist")
    }

    @Test func proposalsAboveTheGrantAreRefused() async throws {
        let source = FakeSource(snapshot(calendar: .full, calendarAccess: .read))
        let result = try await call(MCPHandler(source: source), "inglenook_propose_action",
                                    #"{"tool":"calendar.create","arguments":{"title":"Dentist"}}"#)
        #expect(result.isError)
        #expect(await source.queued.isEmpty)
    }
}

@Suite("Local socket")
struct SocketTests {
    @Test func carriesLinesBothWays() async throws {
        let path = "/tmp/hb-test-\(UInt32.random(in: 0...UInt32.max)).sock"
        let server = LineSocketServer(path: path) { line in "echo:" + line }
        try server.start()
        defer { server.stop() }

        let fd = try LineSocket.connect(path: path)
        defer { close(fd) }
        #expect(LineSocket.writeLine(fd, #"{"a":1}"#))
        #expect(LineSocket.writeLine(fd, "second"))
        let reader = LineReader(fd: fd)
        #expect(reader.next() == #"echo:{"a":1}"#)
        #expect(reader.next() == "echo:second")
    }

    @Test func socketFileIsOwnerOnly() throws {
        let path = "/tmp/hb-test-\(UInt32.random(in: 0...UInt32.max)).sock"
        let server = LineSocketServer(path: path) { _ in nil }
        try server.start()
        defer { server.stop() }
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
        #expect(permissions == 0o600)
    }

    @Test func connectingWithNothingListeningFails() {
        #expect(throws: LineSocketError.self) {
            try LineSocket.connect(path: "/tmp/hb-nothing-here.sock")
        }
    }

    @Test func pathsTooLongForASocketAreRefused() {
        let long = "/tmp/" + String(repeating: "x", count: 200)
        #expect(throws: LineSocketError.pathTooLong) {
            try LineSocket.connect(path: long)
        }
    }
}
