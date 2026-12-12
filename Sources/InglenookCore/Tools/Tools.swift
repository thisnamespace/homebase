import Foundation

public enum ToolEffect: String, Codable, Sendable {
    case read
    case write
}

/// A built-in action the brain may ask for. The brain never runs anything itself:
/// it names a tool, and Inglenook checks the user's grant before doing it.
public struct ToolDescriptor: Sendable, Hashable, Identifiable {
    public let id: String
    public let connector: ConnectorID
    public let effect: ToolEffect
    public let summary: String
    /// Argument names and what they hold, shown to the brain in its instructions.
    public let arguments: [String: String]
    /// Always waits for the user's Confirm tap, whatever their approval choice, and whichever
    /// brain or AI app proposed it. Rule 4: deletes, and anything that leaves the house.
    public let alwaysConfirm: Bool

    /// Where the action goes when it leaves the device ("Messages", "Mail", "Shortcuts"), for the
    /// "Leaves this device" badge. Nil for an action that stays on the device.
    public var leavesDeviceTo: String? {
        effect == .write ? ConnectorManifest.manifest(for: connector).leavesDeviceThrough : nil
    }

    /// True when the user may choose "Allow and tell me" for this action.
    public var mayRunWithoutAsking: Bool { effect == .write && !alwaysConfirm }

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
                       summary: "Delete an event", arguments: ["eventID": "id from the context"],
                       alwaysConfirm: true),
        // Tidy (roadmap 3.6). Never in a read-only, subscribed or birthday calendar, never a repeating event.
        ToolDescriptor(id: "calendar.deleteMany", connector: .calendar, effect: .write,
                       summary: "Delete several events",
                       arguments: ["eventIDs": "comma-separated ids from the context"],
                       alwaysConfirm: true),
        // Only calendars with nothing in them 12 months either side of today.
        ToolDescriptor(id: "calendar.deleteCalendars", connector: .calendar, effect: .write,
                       summary: "Delete unused calendars",
                       arguments: ["calendarIDs": "comma-separated calendar ids"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "reminders.create",connector: .reminders, effect: .write,
                       summary: "Add a reminder",
                       arguments: ["title": "text", "due": "optional ISO 8601 date and time", "list": "optional list name"]),
        ToolDescriptor(id: "reminders.complete", connector: .reminders, effect: .write,
                       summary: "Tick off a reminder", arguments: ["reminderID": "id from the context"]),
        ToolDescriptor(id: "reminders.deleteMany", connector: .reminders, effect: .write,
                       summary: "Delete several reminders",
                       arguments: ["reminderIDs": "comma-separated ids from the context"],
                       alwaysConfirm: true),
        // Only lists with no reminders in them, open or ticked off.
        ToolDescriptor(id: "reminders.deleteLists", connector: .reminders, effect: .write,
                       summary: "Delete empty reminder lists",
                       arguments: ["listIDs": "comma-separated list ids"],
                       alwaysConfirm: true),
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
                       alwaysConfirm: true),
        // Anything that leaves the house always waits for a tap (rule 4). Each only fills in iOS's own
        // sheet or opens Shortcuts: the message, email or invite goes when the user taps Send there.
        ToolDescriptor(id: "messages.draft", connector: .messages, effect: .write,
                       summary: "Write a message for you to send",
                       arguments: ["to": "family member's name, or a phone number from the context; comma-separated for more than one",
                                   "body": "the message"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "mail.draft", connector: .mail, effect: .write,
                       summary: "Write an email for you to send",
                       arguments: ["to": "email address from the context; comma-separated for more than one",
                                   "subject": "text", "body": "the email"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "calendar.invite", connector: .invites, effect: .write,
                       summary: "Share an event as an invite",
                       arguments: ["eventID": "id from the context"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "shortcuts.run", connector: .shortcuts, effect: .write,
                       summary: "Run one of your Shortcuts",
                       arguments: ["name": "a Shortcut name from the list you were given"],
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
    /// True when the brain that proposed it was shown something another person wrote, such as an
    /// invitation. Such actions always wait for the user too. Set by `MailRule.actions` only: it
    /// is not read from a brain's reply, so a brain can't clear it.
    public var fromOthers = false

    public init(id: UUID = UUID(), tool: String, arguments: [String: String], fromMail: Bool = false) {
        self.id = id
        self.tool = tool
        self.arguments = arguments
        self.fromMail = fromMail
    }

    enum CodingKeys: String, CodingKey { case tool, arguments, fromMail }

    /// The action with only the arguments its tool declares. For anything a brain, a pasted
    /// answer or an AI app proposes: they are told those arguments and no others, so an extra
    /// one, such as notes on a new event, is dropped unread. An unknown tool is left as it is,
    /// and `ActionValidator` refuses it.
    public var keepingDeclaredArguments: ProposedAction {
        guard let descriptor = ToolDescriptor.descriptor(tool) else { return self }
        var copy = self
        copy.arguments = arguments.filter { descriptor.arguments[$0.key] != nil }
        return copy
    }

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

/// Who proposed an action. "Allow and tell me" depends on it.
public enum Proposer: Sendable, Equatable {
    /// Apple's model on this device.
    case onDeviceBrain
    /// Claude, ChatGPT, Gemini or Ollama, through the user's key or host.
    case cloudBrain
    /// A skill the user approved. Its writes always wait.
    case skill
    /// An AI app using Inglenook as a connector on the Mac. Always waits (rule 8).
    case macApp
    /// A "please add this" request from another family member's phone. Always waits, reads
    /// included: nothing from the family channel runs without the user's tap (rule 4).
    case family
    /// Plain code reading something you pasted, picked or dropped on the Capture sheet. The text
    /// is someone else's words (a school letter, a screenshot), so every action waits for your tap.
    case capture
    /// An answer the user pasted into Ask, such as Claude's from the Claude app. Always waits,
    /// reads included. Inglenook sets the proposer, so nothing in the pasted text can change it.
    case pastedAnswer
}

public enum ActionDecision: Sendable, Equatable {
    /// A read: runs, and the answer goes back to the brain.
    case run
    /// A write the user chose to allow: runs, then Inglenook says what it did and offers undo.
    case runAndTell
    case needsConfirmation
    case denied(String)
}

public enum ActionValidator {
    /// The most text one action's arguments may hold, names and values together.
    public static let maxArgumentCharacters = 20_000

    /// Decides what happens to an action the brain proposed. Unknown tools and anything
    /// above the user's grant are refused, whatever the brain says. Rule 4.
    public static func decide(_ action: ProposedAction, policy: AccessPolicy, from proposer: Proposer) -> ActionDecision {
        guard let tool = ToolDescriptor.descriptor(action.tool) else {
            return .denied("Unknown action \(String(action.tool.prefix(60)))")
        }
        // An email can run to pages; nothing a brain or an AI app proposes needs more than this.
        guard action.arguments.reduce(0, { $0 + $1.key.count + $1.value.count }) <= maxArgumentCharacters else {
            return .denied("That is too long for Inglenook to act on")
        }
        let name = ConnectorManifest.manifest(for: tool.connector).name
        guard policy.allows(tool.effect, on: tool.connector) else {
            return .denied("\(name) is not set to allow this")
        }
        let grant = policy.grant(for: tool.connector)
        if tool.effect == .write && grant.approval(for: tool.id) == .never {
            return .denied("\(name) is set to never allow this")
        }
        // Inglenook only opens a Shortcut the user named in Settings (rule 5: data, not code).
        if tool.id == ShortcutLink.tool && policy.allowedShortcut(named: action.arguments["name"] ?? "") == nil {
            return .denied("Shortcuts may only run the Shortcuts on your list in Settings")
        }
        // The fixed limits (rule 4). Anything from an email, a capture or another family member's
        // phone waits for a tap, reads included.
        if proposer == .capture && !policy.allows(.read, on: .capture) {
            return .denied("Capture is off")
        }
        // The same goes for a brain that was shown another person's words, such as an invitation.
        if action.fromMail || action.fromOthers || proposer == .capture || proposer == .family { return .needsConfirmation }
        // Anything from a pasted answer waits too, reads included: no grant or choice lifts it.
        if proposer == .pastedAnswer { return .needsConfirmation }
        guard tool.effect == .write else { return .run }
        // Deletes and anything that leaves the house, and anything from a skill or an AI app
        // on the Mac, wait for a tap whatever the choice says.
        if !tool.mayRunWithoutAsking { return .needsConfirmation }
        switch proposer {
        case .skill, .macApp, .family, .capture, .pastedAnswer: return .needsConfirmation
        case .cloudBrain where !grant.cloudMayAct: return .needsConfirmation
        case .onDeviceBrain, .cloudBrain: break
        }
        return grant.approval(for: tool.id) == .allowAndTell ? .runAndTell : .needsConfirmation
    }
}

/// Every argument name an action takes. Apple's models propose actions through a guided type with
/// one field per name (`GuidedAction` in the app), so a test keeps this list in step with the tools.
public enum GuidedActionFields {
    public static let names = ["title", "start", "end", "person", "eventID", "eventIDs", "calendarIDs", "due", "list", "reminderID", "reminderIDs", "listIDs", "text", "query", "photoIDs", "to", "subject", "body", "name"]
}

/// Small models sometimes propose adding what they were just shown. A proposal to add an event or
/// reminder the family already has is dropped before it reaches the family.
public enum RepeatedProposals {
    /// - Parameters:
    ///   - events: the events Inglenook has read. An event repeats one with the same title on the same day.
    ///   - reminderTitles: open reminders. A reminder repeats one with the same title.
    public static func dropping(_ actions: [ProposedAction], events: [FamilyEvent], reminderTitles: [String],
                                calendar: Calendar) -> [ProposedAction] {
        let reminders = Set(reminderTitles.map(normalised))
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let eventDays = Set(events.map { normalised($0.title) + "|" + dayFormatter.string(from: $0.start) })
        return actions.filter { action in
            let title = normalised(action.arguments["title"] ?? "")
            switch action.tool {
            case "calendar.create":
                guard let start = action.arguments["start"], start.count >= 10 else { return true }
                return !eventDays.contains(title + "|" + start.prefix(10))
            case "reminders.create":
                return !reminders.contains(title)
            default:
                return true
            }
        }
    }

    private static func normalised(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
