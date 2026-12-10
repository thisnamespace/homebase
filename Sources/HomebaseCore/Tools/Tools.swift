import Foundation

public enum ToolEffect: String, Codable, Sendable {
    case read
    case write
}

/// A built-in action the brain may ask for. The brain never runs anything itself:
/// it names a tool, and Homebase checks the user's grant before doing it.
public struct ToolDescriptor: Sendable, Hashable, Identifiable {
    public let id: String
    public let connector: ConnectorID
    public let effect: ToolEffect
    public let summary: String
    /// Argument names and what they hold, shown to the brain in its instructions.
    public let arguments: [String: String]
    /// Always waits for the user's Confirm tap, even with "Ask before every change" off,
    /// and whichever brain or AI app proposed it. For deletes that are hard to undo.
    public let alwaysConfirm: Bool

    init(id: String, connector: ConnectorID, effect: ToolEffect, summary: String,
         arguments: [String: String], alwaysConfirm: Bool = false) {
        self.id = id
        self.connector = connector
        self.effect = effect
        self.summary = summary
        self.arguments = arguments
        self.alwaysConfirm = alwaysConfirm
    }

    public static let all: [ToolDescriptor] = [
        ToolDescriptor(id: "calendar.create", connector: .calendar, effect: .write,
                       summary: "Add an event",
                       arguments: ["title": "text", "start": "ISO 8601 date and time", "end": "ISO 8601 date and time",
                                   "person": "optional family member's name"]),
        ToolDescriptor(id: "calendar.delete", connector: .calendar, effect: .write,
                       summary: "Delete an event", arguments: ["eventID": "id from the context"]),
        ToolDescriptor(id: "reminders.create", connector: .reminders, effect: .write,
                       summary: "Add a reminder",
                       arguments: ["title": "text", "due": "optional ISO 8601 date and time", "list": "optional list name"]),
        ToolDescriptor(id: "reminders.complete", connector: .reminders, effect: .write,
                       summary: "Tick off a reminder", arguments: ["reminderID": "id from the context"]),
        ToolDescriptor(id: "memory.save", connector: .memory, effect: .write,
                       summary: "Remember a fact or preference", arguments: ["text": "one sentence"]),
        // Answers with photo ids, dates and labels only: never pixels, places or text found in a photo.
        ToolDescriptor(id: "photos.find", connector: .photos, effect: .read,
                       summary: "Find photos by date, type or label",
                       arguments: ["query": "words such as \"screenshots last week\" or \"dog\""]),
        // iOS shows its own alert as well, and the photos go to Recently Deleted.
        ToolDescriptor(id: "photos.delete", connector: .photos, effect: .write,
                       summary: "Move photos to Recently Deleted",
                       arguments: ["photoIDs": "comma-separated photo ids from photos.find"],
                       alwaysConfirm: true)
    ]

    public static func descriptor(_ id: String) -> ToolDescriptor? {
        all.first { $0.id == id }
    }
}

/// An action the brain asked for, before it has been checked.
public struct ProposedAction: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var tool: String
    public var arguments: [String: String]
    /// True when the action came from an email, or from a brain that was shown one.
    /// Such actions always wait for the user, whatever the grant says.
    public var fromMail: Bool

    public init(id: UUID = UUID(), tool: String, arguments: [String: String], fromMail: Bool = false) {
        self.id = id
        self.tool = tool
        self.arguments = arguments
        self.fromMail = fromMail
    }

    enum CodingKeys: String, CodingKey { case tool, arguments, fromMail }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID()
        tool = try container.decode(String.self, forKey: .tool)
        arguments = try container.decodeIfPresent([String: String].self, forKey: .arguments) ?? [:]
        // A brain can only set this, never clear it: `MailRule.actions` marks the reply after it is parsed.
        fromMail = try container.decodeIfPresent(Bool.self, forKey: .fromMail) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tool, forKey: .tool)
        try container.encode(arguments, forKey: .arguments)
        if fromMail { try container.encode(true, forKey: .fromMail) }
    }
}

public enum ActionDecision: Sendable, Equatable {
    case run
    case needsConfirmation
    case denied(String)
}

public enum ActionValidator {
    /// Decides what happens to an action the brain proposed. Unknown tools and anything
    /// above the user's grant are refused, whatever the brain says.
    public static func decide(_ action: ProposedAction, policy: AccessPolicy) -> ActionDecision {
        guard let tool = ToolDescriptor.descriptor(action.tool) else {
            return .denied("Unknown action \(action.tool)")
        }
        guard policy.allows(tool.effect, on: tool.connector) else {
            let name = ConnectorManifest.manifest(for: tool.connector).name
            return .denied("\(name) is not set to allow this")
        }
        // Anything that came from an email waits for a tap, from every brain and the Mac connector.
        if action.fromMail { return .needsConfirmation }
        if tool.alwaysConfirm || (tool.effect == .write && policy.grant(for: tool.connector).confirmWrites) {
            return .needsConfirmation
        }
        return .run
    }
}
