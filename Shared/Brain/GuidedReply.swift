#if canImport(FoundationModels)
import FoundationModels
import InglenookCore

/// `BrainReply`'s shape for Apple's models. Guided generation constrains what the model writes to
/// this type, so the answer can't come back as broken JSON. Every action still goes through
/// `ActionValidator` and every skill waits for approval, as with any brain.
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Inglenook's answer to the family")
struct GuidedReply {
    @Guide(description: "The answer in a few brief, plain sentences of British English that read well aloud. No JSON, lists or markdown.")
    var reply: String

    @Guide(description: "Ids of the events, reminders or facts the reply talks about, copied from the square brackets in the context, without the source.",
           .maximumCount(6))
    var mentions: [String]

    @Guide(description: "Changes the family asked for, using only the actions listed in the instructions. Empty when they only asked a question.",
           .maximumCount(5))
    var actions: [GuidedAction]

    @Guide(description: "Routines to propose. Usually empty.", .maximumCount(2))
    var skills: [GuidedSkill]

    @Guide(description: "Lasting facts the family told you about themselves, such as who drives on Tuesdays. Never an event, reminder or anything already in the context. Usually empty.",
           .maximumCount(3))
    var memories: [String]

    /// A low temperature: tried on the on-device model, it kept to the actions asked for and stopped
    /// proposing events and memories nobody asked for.
    static let options = GenerationOptions(temperature: 0.2)

    var brainReply: BrainReply {
        BrainReply(reply: reply,
                   actions: actions.map(\.proposed),
                   skills: skills.map(\.draft),
                   memories: memories,
                   mentions: mentions)
    }
}

/// One proposed change. Each argument any action takes has its own field, so the model can only
/// fill real argument names. The list is `GuidedActionFields.names` in InglenookCore, which a test
/// keeps in step with `ToolDescriptor`: add a field here when a tool gains an argument.
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GuidedAction {
    @Guide(description: "An action id from the list in the instructions", .anyOf(ToolDescriptor.all.map(\.id)))
    var tool: String
    @Guide(description: "Fill only the arguments this action lists in the instructions; leave the rest empty.")
    var title: String?
    @Guide(description: "ISO 8601 date and time in the family's time zone, such as 2026-12-12T20:00:00")
    var start: String?
    @Guide(description: "ISO 8601 date and time in the family's time zone, such as 2026-12-12T20:00:00")
    var end: String?
    var person: String?
    var eventID: String?
    var eventIDs: String?
    var calendarIDs: String?
    @Guide(description: "ISO 8601 date and time in the family's time zone, such as 2026-12-12T20:00:00")
    var due: String?
    var list: String?
    var reminderID: String?
    var reminderIDs: String?
    var listIDs: String?
    var text: String?
    var query: String?
    var photoIDs: String?
    var to: String?
    var subject: String?
    var body: String?
    var name: String?

    var proposed: ProposedAction {
        let values: [(String, String?)] = [
            ("title", title), ("start", start), ("end", end), ("person", person), ("eventID", eventID),
            ("eventIDs", eventIDs), ("calendarIDs", calendarIDs), ("due", due), ("list", list), ("reminderID", reminderID),
            ("reminderIDs", reminderIDs), ("listIDs", listIDs), ("text", text), ("query", query), ("photoIDs", photoIDs),
            ("to", to), ("subject", subject), ("body", body), ("name", name)
        ]
        var arguments: [String: String] = [:]
        for (name, value) in values {
            if let value, !value.trimmingCharacters(in: .whitespaces).isEmpty { arguments[name] = value }
        }
        return ProposedAction(tool: tool, arguments: arguments)
    }
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GuidedSkill {
    var name: String
    var instruction: String
    @Guide(description: "Action ids from the list in the instructions")
    var tools: [String]
    @Guide(.anyOf(["manual", "daily", "weekly"]))
    var schedule: String
    @Guide(description: "1 is Sunday, 7 is Saturday. Only for weekly.")
    var weekday: Int?
    var hour: Int?
    var minute: Int?

    var draft: SkillDraft {
        let kind = SkillSchedule.Kind(rawValue: schedule) ?? .manual
        return SkillDraft(name: name, instruction: instruction, tools: tools,
                          schedule: SkillSchedule(kind: kind, weekday: weekday, hour: hour, minute: minute))
    }
}
#endif
