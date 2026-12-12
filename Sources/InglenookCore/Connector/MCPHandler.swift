import Foundation

/// What the Mac app hands the connector for one request. Built fresh each time from EventKit and
/// the unlocked vault; never written to disk.
public struct ConnectorSnapshot: Sendable {
    public var enabled: Bool
    public var policy: AccessPolicy
    public var events: [FamilyEvent]
    public var reminders: [ContextItem]
    public var memory: [MemoryItem]

    public init(enabled: Bool, policy: AccessPolicy, events: [FamilyEvent] = [], reminders: [ContextItem] = [], memory: [MemoryItem] = []) {
        self.enabled = enabled
        self.policy = policy
        self.events = events
        self.reminders = reminders
        self.memory = memory
    }
}

/// The Mac app's side of the connector.
public protocol ConnectorSource: Sendable {
    /// Nil when Inglenook is locked or not running.
    func snapshot(days: Int) async -> ConnectorSnapshot?
    /// Queues an action for the user to confirm in Inglenook. Returns what to tell the AI app.
    func queue(_ action: ProposedAction) async -> String
    /// Adds a line to the Sent log: which sources an AI app was shown.
    func record(tool: String, sources: [ConnectorID]) async
}

/// Answers Model Context Protocol requests (JSON-RPC 2.0, one message per line) so AI apps on
/// the Mac can use Inglenook as a connector. An AI app is treated exactly like a cloud brain:
/// it sees each source only at its cloud visibility, and every action it proposes waits for
/// the user in Inglenook, whatever the source's approval choices (rule 8).
public struct MCPHandler: Sendable {
    public static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    public static let lockedMessage = "Inglenook isn't available. Open Inglenook on this Mac, unlock it, and switch on \"Let AI apps on this Mac use Inglenook\" in Settings."

    let source: ConnectorSource?
    let version: String

    public init(source: ConnectorSource?, version: String = "0.1.0") {
        self.source = source
        self.version = version
    }

    /// Handles one line. Returns the reply line, or nil for notifications.
    public func handle(_ line: String) async -> String? {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return Self.encode(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let method = message["method"] as? String else {
            return nil // A response from the client; Inglenook never sends requests, so ignore it.
        }
        let id = message["id"]
        if id == nil { return nil } // Notifications, such as notifications/initialized, need no reply.
        let params = message["params"] as? [String: Any] ?? [:]

        let result: [String: Any]
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? ""
            result = [
                "protocolVersion": Self.supportedVersions.contains(asked) ? asked : Self.supportedVersions[0],
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "inglenook", "version": version],
                "instructions": "Inglenook holds one family's calendars, reminders and saved facts, on their own devices. Read with the inglenook_ tools. To change anything, use inglenook_propose_action: the family confirms it in Inglenook."
            ]
        case "ping":
            result = [:]
        case "tools/list":
            result = ["tools": Self.tools]
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let (text, isError) = await call(name, arguments: arguments)
            result = ["content": [["type": "text", "text": text]], "isError": isError]
        default:
            return Self.encode(["jsonrpc": "2.0", "id": id!, "error": ["code": -32601, "message": "Method not found: \(method)"]])
        }
        return Self.encode(["jsonrpc": "2.0", "id": id!, "result": result])
    }

    // MARK: Tools

    // Computed, not stored: [String: Any] isn't Sendable, so a stored static would break strict concurrency.
    static var tools: [[String: Any]] {
        [
        tool("inglenook_upcoming", "The family's events for the next few days, from every calendar on the device.",
             ["days": ["type": "integer", "minimum": 1, "maximum": 14, "description": "How many days ahead, 1 to 14. Default 7."]]),
        tool("inglenook_clashes", "Events that overlap for the same family member.",
             ["days": ["type": "integer", "minimum": 1, "maximum": 14, "description": "How many days ahead, 1 to 14. Default 7."]]),
        tool("inglenook_reminders", "Open reminders, shared lists included.", [:]),
        tool("inglenook_memory", "Facts and preferences the family has saved, such as who drives on Tuesdays.", [:]),
        tool("inglenook_propose_action",
             "Propose a change. Nothing happens until the family confirms it in Inglenook. Actions: " +
             ToolDescriptor.all.map { "\($0.id) (\($0.arguments.keys.sorted().joined(separator: ", ")))" }.joined(separator: "; "),
             ["tool": ["type": "string", "enum": ToolDescriptor.all.map(\.id)],
              "arguments": ["type": "object", "additionalProperties": ["type": "string"]]],
             required: ["tool", "arguments"])
        ]
    }

    static func tool(_ name: String, _ description: String, _ properties: [String: Any], required: [String] = []) -> [String: Any] {
        var schema: [String: Any] = ["type": "object", "properties": properties]
        if !required.isEmpty { schema["required"] = required }
        return ["name": name, "description": description, "inputSchema": schema]
    }

    func call(_ name: String, arguments: [String: Any]) async -> (String, Bool) {
        guard let source, let snapshot = await source.snapshot(days: Self.days(arguments)), snapshot.enabled else {
            return (Self.lockedMessage, true)
        }
        let policy = snapshot.policy
        // An AI app is not a brain on the user's key, so each source is cut to `maxCloudVisibility`
        // (rule 8), never `ownKeyMaxCloudVisibility`.

        switch name {
        case "inglenook_upcoming":
            let items = ContextGate.filter(snapshot.events.map { $0.contextItem() }, policy: policy, leavesDevice: true, yourKey: false)
            await source.record(tool: name, sources: ContextGate.sources(of: items))
            return (Self.lines(items, empty: Self.hiddenOrEmpty(.calendar, policy, "No events in that period.")), false)

        case "inglenook_clashes":
            let visibility = Self.visibility(.calendar, policy)
            guard visibility != .none else { return (Self.hidden(.calendar), false) }
            let clashes = ClashDetector.clashes(in: snapshot.events)
            await source.record(tool: name, sources: [.calendar])
            if clashes.isEmpty { return ("No clashes in that period.", false) }
            let text = clashes.map { clash -> String in
                let a = clash.first.contextItem(), b = clash.second.contextItem()
                let who = visibility == .full ? "\(clash.person): " : ""
                return "\(who)\(a.title) (\(a.when ?? "")) overlaps \(b.title) (\(b.when ?? ""))"
            }.joined(separator: "\n")
            return (text, false)

        case "inglenook_reminders":
            let items = ContextGate.filter(snapshot.reminders, policy: policy, leavesDevice: true, yourKey: false)
            await source.record(tool: name, sources: ContextGate.sources(of: items))
            return (Self.lines(items, empty: Self.hiddenOrEmpty(.reminders, policy, "No open reminders.")), false)

        case "inglenook_memory":
            let items = ContextGate.filter(snapshot.memory.map(\.contextItem), policy: policy, leavesDevice: true, yourKey: false)
            await source.record(tool: name, sources: ContextGate.sources(of: items))
            return (Self.lines(items, empty: Self.hiddenOrEmpty(.memory, policy, "Nothing saved yet.")), false)

        case "inglenook_propose_action":
            let raw = arguments["arguments"] as? [String: Any] ?? [:]
            var strings: [String: String] = [:]
            for (key, value) in raw { strings[key] = "\(value)" }
            let action = ProposedAction(tool: arguments["tool"] as? String ?? "", arguments: strings)
            if case .denied(let reason) = ActionValidator.decide(action, policy: policy, from: .macApp) {
                return ("Not allowed: \(reason).", true)
            }
            return (await source.queue(action), false)

        default:
            return ("Unknown tool: \(name)", true)
        }
    }

    static func days(_ arguments: [String: Any]) -> Int {
        let asked = (arguments["days"] as? Int) ?? (arguments["days"] as? Double).map { Int($0) } ?? 7
        return min(max(asked, 1), 14)
    }

    /// AI apps on the Mac aren't on the user's key, so they get the standard limits (rule 8).
    static func visibility(_ id: ConnectorID, _ policy: AccessPolicy) -> CloudVisibility {
        policy.cloudVisibility(for: id, yourKey: false)
    }

    static func hidden(_ id: ConnectorID) -> String {
        "The family hasn't shared \(ConnectorManifest.manifest(for: id).name) with AI apps. They can change this in Inglenook, Settings, Connections."
    }

    static func hiddenOrEmpty(_ id: ConnectorID, _ policy: AccessPolicy, _ empty: String) -> String {
        visibility(id, policy) == .none ? hidden(id) : empty
    }

    static func lines(_ items: [ContextItem], empty: String) -> String {
        items.isEmpty ? empty : PromptBuilder.lines(items).joined(separator: "\n")
    }

    static func encode(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
