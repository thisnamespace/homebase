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

/// What the brain sends back. Cloud brains are asked for JSON; Apple's models fill the same shape
/// through guided generation, so their output can't be malformed.
public struct BrainReply: Codable, Sendable, Equatable {
    public var reply: String
    public var actions: [ProposedAction]
    public var skills: [SkillDraft]
    public var memories: [String]
    /// Ids of the context items the reply talks about. Inglenook shows those items under the
    /// answer from its own data; see `mentioned(in:)`.
    public var mentions: [String]

    public init(reply: String, actions: [ProposedAction] = [], skills: [SkillDraft] = [], memories: [String] = [],
                mentions: [String] = []) {
        self.reply = reply
        self.actions = actions
        self.skills = skills
        self.memories = memories
        self.mentions = mentions
    }

    enum CodingKeys: String, CodingKey { case reply, actions, skills, memories, mentions }

    /// Lenient: one malformed action, skill or id is dropped rather than losing the whole reply.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reply = try c.decodeIfPresent(String.self, forKey: .reply) ?? ""
        actions = (try? c.decodeIfPresent([Lossy<ProposedAction>].self, forKey: .actions))??.compactMap(\.value) ?? []
        skills = (try? c.decodeIfPresent([Lossy<SkillDraft>].self, forKey: .skills))??.compactMap(\.value) ?? []
        memories = (try? c.decodeIfPresent([Lossy<String>].self, forKey: .memories))??.compactMap(\.value) ?? []
        mentions = (try? c.decodeIfPresent([Lossy<String>].self, forKey: .mentions))??.compactMap(\.value) ?? []
    }

    /// Shown in place of an answer that came back as JSON Inglenook couldn't read, so raw JSON never
    /// reaches the thread.
    public static let unreadable = "Inglenook couldn't read that answer. Try asking again."

    /// Reads the reply out of the brain's text. Models sometimes wrap the JSON in a code fence, add a
    /// sentence first, leave a trailing comma or send more than one object. If the JSON can't be
    /// read, the "reply" text is still pulled out of it; if there is no JSON at all, the whole text
    /// becomes the reply. Text that looks like JSON is never shown as it is.
    public static func parse(_ text: String) -> BrainReply {
        var candidates = JSONScan.objects(in: text)
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end {
            candidates.append(String(text[start...end]))
        }
        for candidate in candidates {
            if let reply = decode(candidate) ?? decode(JSONScan.removingTrailingCommas(candidate)) {
                return reply
            }
        }
        if let salvaged = JSONScan.stringValue(forKey: "reply", in: text) {
            return BrainReply(reply: salvaged.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if JSONScan.looksLikeJSON(trimmed) { return BrainReply(reply: unreadable) }
        return BrainReply(reply: trimmed)
    }

    private static func decode(_ json: String) -> BrainReply? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(BrainReply.self, from: data)
    }

    /// The items this reply talks about, in the order it named them, from what the brain was shown.
    /// An id that isn't in `shown` is dropped, so a made-up id can never put a row in the thread.
    /// Models sometimes copy the source with the id, as in "calendar E1" or "[calendar E1]".
    public func mentioned(in shown: [ContextItem], limit: Int = 6) -> [ContextItem] {
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var result: [ContextItem] = []
        for raw in mentions {
            let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[] ").union(.whitespacesAndNewlines))
            let id = byID[cleaned] != nil ? cleaned : String(cleaned.split(separator: " ").last ?? "")
            guard let item = byID[id], seen.insert(id).inserted else { continue }
            result.append(item)
            if result.count == limit { break }
        }
        return result
    }
}

/// Decodes one element of an array, or nil if that element is malformed.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Small, forgiving readers for the JSON that models write.
enum JSONScan {
    /// Each top-level `{...}` in the text, in order, matching braces outside strings.
    static func objects(in text: String) -> [String] {
        var result: [String] = []
        var depth = 0, inString = false, escaped = false
        var start: String.Index?
        for index in text.indices {
            let char = text[index]
            if inString {
                if escaped { escaped = false } else if char == "\\" { escaped = true } else if char == "\"" { inString = false }
                continue
            }
            switch char {
            case "\"": inString = true
            case "{":
                if depth == 0 { start = index }
                depth += 1
            case "}" where depth > 0:
                depth -= 1
                if depth == 0, let begin = start { result.append(String(text[begin...index])) }
            default: break
            }
        }
        return result
    }

    /// Drops a comma that comes just before a closing brace or bracket, outside strings.
    static func removingTrailingCommas(_ json: String) -> String {
        var out = ""
        var inString = false, escaped = false
        var pendingComma: String?
        for char in json {
            if inString {
                out.append(char)
                if escaped { escaped = false } else if char == "\\" { escaped = true } else if char == "\"" { inString = false }
                continue
            }
            if char == "," {
                if let held = pendingComma { out += held }
                pendingComma = ","
                continue
            }
            if pendingComma != nil {
                if char.isWhitespace {
                    pendingComma?.append(char)
                    continue
                }
                if char != "}" && char != "]" { out += pendingComma! }
                pendingComma = nil
            }
            if char == "\"" { inString = true }
            out.append(char)
        }
        if let held = pendingComma { out += held }
        return out
    }

    /// The string after `"key":`, even when the JSON around it is broken or cut off.
    static func stringValue(forKey key: String, in text: String) -> String? {
        guard let keyRange = text.range(of: "\"\(key)\"") else { return nil }
        var index = keyRange.upperBound
        while index < text.endIndex, text[index].isWhitespace || text[index] == ":" { index = text.index(after: index) }
        guard index < text.endIndex, text[index] == "\"" else { return nil }
        index = text.index(after: index)
        var raw = "", escaped = false
        while index < text.endIndex {
            let char = text[index]
            if escaped {
                raw.append(char)
                escaped = false
            } else if char == "\\" {
                raw.append(char)
                escaped = true
            } else if char == "\"" {
                break
            } else {
                raw.append(char)
            }
            index = text.index(after: index)
        }
        if let data = "\"\(raw)\"".data(using: .utf8), let value = try? JSONDecoder().decode(String.self, from: data) {
            return value
        }
        return raw.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
    }

    static func looksLikeJSON(_ text: String) -> Bool {
        text.hasPrefix("{") || text.hasPrefix("[") || text.hasPrefix("```") || text.contains("\"reply\"")
    }
}

public enum PromptBuilder {
    /// The brain's standing instructions. It is only told about actions the user's grants allow.
    /// - Parameter guided: Apple's models fill `BrainReply`'s shape through guided generation, so
    ///   they are told what to put in each part rather than to write JSON.
    public static func system(policy: AccessPolicy, people: [String], now: Date, timeZone: TimeZone,
                              guided: Bool = false) -> String {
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

        \(guided ? guidedFormat : jsonFormat)
        """
    }

    /// The reply itself, for every brain: words for the family, with the items it is about named by id
    /// so Inglenook can show them beneath it.
    private static let replyRules = """
        Write the reply as a few plain sentences that read well aloud: no JSON, lists, tables or markdown.
        Don't repeat every detail of an event or reminder; name it, and put its id in mentions so Inglenook
        shows it beneath your reply. Mention at most six items, using the ids in square brackets in the context.
        """

    private static let jsonFormat = replyRules + """

        Reply with one JSON object and nothing else:
        {"reply": "text for the family",
         "mentions": ["ids of the context items the reply is about"],
         "actions": [{"tool": "an action id from the list above", "arguments": {"name": "value"}}],
         "skills": [{"name": "...", "instruction": "...", "tools": ["action ids from the list above"], "schedule": {"kind": "weekly", "weekday": 1, "hour": 18, "minute": 0}}],
         "memories": ["..."]}
        Leave out any list you don't need. Schedule kinds: "manual", "daily" (hour, minute), "weekly" (weekday 1 = Sunday, hour, minute).
        """

    private static let guidedFormat = replyRules + """

        Leave actions, skills and memories empty unless the family asked for a change or said something worth
        remembering. Schedule kinds: "manual", "daily" (hour, minute), "weekly" (weekday 1 = Sunday, hour, minute).
        """

    /// The question plus the context lines this brain may see.
    /// - Parameter history: for Apple's models, which take one prompt: earlier turns are
    ///   written out before the question. Cloud brains get them as separate messages instead.
    public static func user(question: String, context: [ContextItem], history: [ConversationTurn] = []) -> String {
        let lines = lines(context)
        let block = lines.isEmpty ? "(no context shared)" : lines.joined(separator: "\n")
        var prompt = "Context:\n\(block)\n\n"
        if !history.isEmpty {
            // Plain words: Apple's models answer through guided generation, so JSON here would only
            // teach them to put JSON inside the reply.
            let said = history.map { ($0.role == .user ? "Family: " : "Inglenook: ") + $0.text }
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
