import Foundation

/// When a skill runs. Kept as a flat struct so any brain can write it as JSON.
public struct SkillSchedule: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case manual, daily, weekly }

    public var kind: Kind
    /// 1 = Sunday to 7 = Saturday, as in Foundation's Calendar.
    public var weekday: Int?
    public var hour: Int?
    public var minute: Int?

    public init(kind: Kind, weekday: Int? = nil, hour: Int? = nil, minute: Int? = nil) {
        self.kind = kind
        self.weekday = weekday
        self.hour = hour
        self.minute = minute
    }

    public static let manual = SkillSchedule(kind: .manual)

    public var isValid: Bool {
        switch kind {
        case .manual: return true
        case .daily: return (0...23).contains(hour ?? -1) && (0...59).contains(minute ?? 0)
        case .weekly: return (1...7).contains(weekday ?? 0) && (0...23).contains(hour ?? -1) && (0...59).contains(minute ?? 0)
        }
    }

    /// The most recent moment at or before `now` when this schedule should have fired.
    public func lastFire(before now: Date, calendar: Calendar) -> Date? {
        guard isValid, kind != .manual, let hour else { return nil }
        var parts = DateComponents()
        parts.hour = hour
        parts.minute = minute ?? 0
        if kind == .weekly { parts.weekday = weekday }
        return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime, direction: .backward)
    }
}

/// A skill as the brain proposes it, before it has an id or a status.
public struct SkillDraft: Codable, Sendable, Hashable {
    public var name: String
    public var instruction: String
    public var tools: [String]
    public var schedule: SkillSchedule

    public init(name: String, instruction: String, tools: [String] = [], schedule: SkillSchedule = .manual) {
        self.name = name
        self.instruction = instruction
        self.tools = tools
        self.schedule = schedule
    }

    enum CodingKeys: String, CodingKey { case name, instruction, tools, schedule }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        instruction = try c.decode(String.self, forKey: .instruction)
        tools = try c.decodeIfPresent([String].self, forKey: .tools) ?? []
        schedule = try c.decodeIfPresent(SkillSchedule.self, forKey: .schedule) ?? .manual
    }
}

/// A routine Inglenook has learnt. It is data, never code: an instruction to the brain,
/// the actions it may propose, and a schedule. Nothing runs until the user approves it.
public struct Skill: Codable, Sendable, Hashable, Identifiable {
    public enum Status: String, Codable, Sendable { case proposed, approved, paused }
    public enum Origin: String, Codable, Sendable { case user, brain }

    public var id: UUID
    public var draft: SkillDraft
    public var status: Status
    public var origin: Origin
    public var createdAt: Date
    public var lastRun: Date?

    public init(id: UUID = UUID(), draft: SkillDraft, status: Status = .proposed, origin: Origin, createdAt: Date = Date(), lastRun: Date? = nil) {
        self.id = id
        self.draft = draft
        self.status = status
        self.origin = origin
        self.createdAt = createdAt
        self.lastRun = lastRun
    }
}

public enum SkillBook {
    public static let maxSkills = 50

    /// Reasons a skill can't be approved under the current grants. Empty means it can.
    public static func problems(with draft: SkillDraft, policy: AccessPolicy) -> [String] {
        var problems: [String] = []
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("It has no name") }
        if draft.instruction.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("It has no instruction") }
        if !draft.schedule.isValid { problems.append("Its schedule is not a real time") }
        for id in draft.tools {
            guard let tool = ToolDescriptor.descriptor(id) else {
                problems.append("It uses an action Inglenook doesn't have: \(id)")
                continue
            }
            if !policy.allows(tool.effect, on: tool.connector) {
                let name = ConnectorManifest.manifest(for: tool.connector).name
                problems.append("It needs \(tool.effect == .write ? "write" : "read") access to \(name)")
            }
        }
        return problems
    }

    /// Adds brain drafts as proposals. Drafts with an existing name are skipped.
    public static func propose(_ drafts: [SkillDraft], into skills: inout [Skill], now: Date = Date()) {
        for draft in drafts {
            guard skills.count < maxSkills else { return }
            let name = draft.name.lowercased()
            if skills.contains(where: { $0.draft.name.lowercased() == name }) { continue }
            skills.append(Skill(draft: draft, status: .proposed, origin: .brain, createdAt: now))
        }
    }

    /// Approved skills whose time has come since they last ran.
    public static func due(_ skills: [Skill], now: Date, calendar: Calendar) -> [Skill] {
        skills.filter { skill in
            guard skill.status == .approved,
                  let fire = skill.draft.schedule.lastFire(before: now, calendar: calendar) else { return false }
            guard let lastRun = skill.lastRun else { return fire >= skill.createdAt }
            return lastRun < fire
        }
    }
}

/// A fact Inglenook keeps, such as "Dad drives on Tuesdays". Listed in Settings, What Inglenook
/// knows, with where it came from, to edit or delete (rule 6).
public struct MemoryItem: Codable, Sendable, Hashable, Identifiable {
    public enum Origin: String, Codable, Sendable { case user, brain }

    /// The action a brain proposes to remember a fact.
    public static let saveTool = "memory.save"

    public var id: UUID
    public var text: String
    public var origin: Origin
    public var createdAt: Date
    /// Where a learned fact came from. Nil for facts you added, and for facts saved before this was kept.
    public var source: LearningSource?
    /// The brain or app that proposed it, such as "Claude (Anthropic)".
    public var learnedBy: String?
    /// True once you've changed a learned fact's words.
    public var edited: Bool

    public init(id: UUID = UUID(), text: String, origin: Origin, createdAt: Date = Date(),
                source: LearningSource? = nil, learnedBy: String? = nil, edited: Bool = false) {
        self.id = id
        self.text = text
        self.origin = origin
        self.createdAt = createdAt
        self.source = source
        self.learnedBy = learnedBy
        self.edited = edited
    }

    enum CodingKeys: String, CodingKey { case id, text, origin, createdAt, source, learnedBy, edited }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        origin = try c.decode(Origin.self, forKey: .origin)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        source = try? c.decodeIfPresent(LearningSource.self, forKey: .source)
        learnedBy = try c.decodeIfPresent(String.self, forKey: .learnedBy)
        edited = try c.decodeIfPresent(Bool.self, forKey: .edited) ?? false
    }

    /// Where it came from, as Settings shows it: "Learned from a question in Ask, by Claude (Anthropic)".
    public var provenance: String {
        switch origin {
        case .user:
            return "Added by you"
        case .brain:
            var line = "Learned"
            if let source { line += " from \(source.phrase)" }
            if let learnedBy, !learnedBy.isEmpty { line += ", by \(learnedBy)" }
            return edited ? line + ". Edited by you" : line
        }
    }

    public var contextItem: ContextItem {
        ContextItem(id: id.uuidString, source: .memory, title: text)
    }
}
