import Foundation

/// One thing the brain might be shown: an event, a reminder, a saved fact.
public struct ContextItem: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var source: ConnectorID
    public var title: String
    /// A readable time, such as "Tue 9 Dec 17:00 to 18:00".
    public var when: String?
    /// Notes, location, attendees, person tag. For a photo, its place and any text found in it.
    /// Dropped for `.summary`.
    public var detail: String?
    /// True when someone outside this device wrote it: an invitation, or an event in a calendar
    /// the family only subscribes to. A brain shown one has its actions wait for a tap, as with
    /// mail (rule 4). Never part of the prompt.
    public var fromOthers: Bool

    public init(id: String, source: ConnectorID, title: String, when: String? = nil, detail: String? = nil,
                fromOthers: Bool = false) {
        self.id = id
        self.source = source
        self.title = title
        self.when = when
        self.detail = detail
        self.fromOthers = fromOthers
    }

    enum CodingKeys: String, CodingKey { case id, source, title, when, detail, fromOthers }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        source = try c.decode(ConnectorID.self, forKey: .source)
        title = try c.decode(String.self, forKey: .title)
        when = try c.decodeIfPresent(String.self, forKey: .when)
        detail = try c.decodeIfPresent(String.self, forKey: .detail)
        fromOthers = try c.decodeIfPresent(Bool.self, forKey: .fromOthers) ?? false
    }
}

public enum ContextGate {
    /// Cuts the context down to what this brain may see.
    /// Sources Inglenook can't read are always dropped. A brain that leaves the device
    /// also gets each source cut to its cloud visibility.
    public static func filter(_ items: [ContextItem], policy: AccessPolicy, brain: BrainKind) -> [ContextItem] {
        filter(items, policy: policy, leavesDevice: brain.leavesDevice, yourKey: brain.usesYourKey)
    }

    /// The same cut for something that isn't one of Inglenook's brains, such as the Claude app.
    static func filter(_ items: [ContextItem], policy: AccessPolicy, leavesDevice: Bool, yourKey: Bool) -> [ContextItem] {
        items.compactMap { item in
            guard policy.grant(for: item.source).access >= .read else { return nil }
            guard leavesDevice else { return item }
            switch policy.cloudVisibility(for: item.source, yourKey: yourKey) {
            case .none:
                return nil
            case .summary:
                var cut = item
                cut.detail = nil
                return cut
            case .full:
                return item
            }
        }
    }

    public static func sources(of items: [ContextItem]) -> [ConnectorID] {
        Array(Set(items.map(\.source))).sorted { $0.rawValue < $1.rawValue }
    }
}

/// What the brain sends back. Asked for as JSON so any provider's model can fill it.
public struct BrainReply: Codable, Sendable, Equatable {
    public var reply: String
    public var actions: [ProposedAction]
    public var skills: [SkillDraft]
    public var memories: [String]

    public init(reply: String, actions: [ProposedAction] = [], skills: [SkillDraft] = [], memories: [String] = []) {
        self.reply = reply
        self.actions = actions
        self.skills = skills
        self.memories = memories
    }

    enum CodingKeys: String, CodingKey { case reply, actions, skills, memories }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reply = try c.decodeIfPresent(String.self, forKey: .reply) ?? ""
        actions = try c.decodeIfPresent([ProposedAction].self, forKey: .actions) ?? []
        skills = try c.decodeIfPresent([SkillDraft].self, forKey: .skills) ?? []
        memories = try c.decodeIfPresent([String].self, forKey: .memories) ?? []
    }

    /// Reads the first JSON object in the text. Models sometimes wrap it in a code fence or add a
    /// sentence first. If there is no JSON at all, the whole text becomes the reply.
    public static func parse(_ text: String) -> BrainReply {
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end {
            let json = String(text[start...end])
            if let data = json.data(using: .utf8), let reply = try? JSONDecoder().decode(BrainReply.self, from: data) {
                return reply
            }
        }
        return BrainReply(reply: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

public enum PromptBuilder {
    /// The brain's standing instructions. It is only told about actions the user's grants allow.
    public static func system(policy: AccessPolicy, people: [String], now: Date, timeZone: TimeZone) -> String {
        let tools = ToolDescriptor.all.filter { policy.allows($0.effect, on: $0.connector) }
        let toolLines = tools.isEmpty
            ? "You may not take any actions. Answer in words only."
            : tools.map { tool in
                let args = tool.arguments.keys.sorted().map { "\($0) (\(tool.arguments[$0]!))" }.joined(separator: ", ")
                return "- \(tool.id): \(tool.summary). Arguments: \(args)"
            }.joined(separator: "\n")
        // shortcuts.run opens only a Shortcut the family listed, so the brain is told the list and nothing else.
        let shortcutLine = tools.contains { $0.id == ShortcutLink.tool }
            ? "\nShortcuts you may name in shortcuts.run: " + (policy.allowedShortcuts.isEmpty ? "none yet" : policy.allowedShortcuts.joined(separator: ", "))
            : ""

        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        let family = people.isEmpty ? "not set yet" : people.joined(separator: ", ")

        return """
        You are Inglenook, a family assistant. You help one family keep on top of calendars, reminders and chores.
        Now: \(formatter.string(from: now)) (\(timeZone.identifier)). Family members: \(family).
        Use British English. Be brief. Only use facts from the context; if something is missing, say so.

        Actions you may propose. The family confirms them before anything changes:
        \(toolLines)\(shortcutLine)

        You may also propose a skill: a routine Inglenook runs on a schedule, such as checking next week for clashes
        every Sunday. A skill is an instruction to you plus the actions it may use. The family approves it first.
        You may propose short facts to remember, such as who drives on Tuesdays.

        Reply with one JSON object and nothing else:
        {"reply": "text for the family",
         "actions": [{"tool": "an action id from the list above", "arguments": {"name": "value"}}],
         "skills": [{"name": "...", "instruction": "...", "tools": ["action ids from the list above"], "schedule": {"kind": "weekly", "weekday": 1, "hour": 18, "minute": 0}}],
         "memories": ["..."]}
        Leave out any list you don't need. Schedule kinds: "manual", "daily" (hour, minute), "weekly" (weekday 1 = Sunday, hour, minute).
        """
    }

    /// The question plus the context lines this brain may see.
    /// - Parameter history: for Apple's on-device model, which takes one prompt: earlier turns are
    ///   written out before the question. Cloud brains get them as separate messages instead.
    public static func user(question: String, context: [ContextItem], history: [ConversationTurn] = []) -> String {
        let lines = lines(context)
        let block = lines.isEmpty ? "(no context shared)" : lines.joined(separator: "\n")
        var prompt = "Context:\n\(block)\n\n"
        if !history.isEmpty {
            let said = history.map { ($0.role == .user ? "Family: " : "Inglenook: ") + $0.promptText }
            prompt += "Earlier in this conversation:\n" + said.joined(separator: "\n") + "\n\n"
        }
        return prompt + "Question: \(question)"
    }

    /// One line per item: "[source id] title | when | detail". Line breaks inside a title or
    /// notes are flattened, so an event's notes can't pose as another item or as the question.
    public static func lines(_ items: [ContextItem]) -> [String] {
        items.map { item in
            var line = "[\(item.source.rawValue) \(oneLine(item.id))] \(oneLine(item.title))"
            if let when = item.when { line += " | \(oneLine(when))" }
            if let detail = item.detail, !detail.isEmpty { line += " | \(oneLine(detail))" }
            return line
        }
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}
