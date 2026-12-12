import Foundation
import Testing
@testable import InglenookCore

/// Ask never shows raw JSON, and the rows under an answer only ever come from what the brain was shown.
@Suite("Ask replies")
struct AskReplyTests {
    let shown = [
        ContextItem(id: "E1", source: .calendar, title: "Swimming", when: "Sat 13 Dec 09:00 to 10:00", detail: "Ella"),
        ContextItem(id: "E2", source: .calendar, title: "Party at the Hall", when: "Sat 13 Dec 09:30 to 11:30"),
        ContextItem(id: "R1", source: .reminders, title: "Buy a present"),
    ]

    // MARK: Reading the reply

    @Test func readsMentions() {
        let reply = BrainReply.parse(#"{"reply": "Saturday is busy.", "mentions": ["E1", "E2"]}"#)
        #expect(reply.reply == "Saturday is busy.")
        #expect(reply.mentions == ["E1", "E2"])
    }

    @Test func forgivesATrailingComma() {
        let reply = BrainReply.parse(#"{"reply": "Saturday is busy.", "mentions": ["E1",],}"#)
        #expect(reply.reply == "Saturday is busy.")
        #expect(reply.mentions == ["E1"])
    }

    @Test func aCommaInsideTheReplyIsKept() {
        let reply = BrainReply.parse(#"{"reply": "Swimming, then the party,}", "mentions": ["E1",]}"#)
        #expect(reply.reply == "Swimming, then the party,}")
    }

    @Test func takesTheFirstObjectThatReads() {
        let text = #"{"reply": "Swimming at nine."} {"reply": "And a party."}"#
        #expect(BrainReply.parse(text).reply == "Swimming at nine.")
    }

    @Test func dropsOneBadActionAndKeepsTheRest() {
        let text = #"{"reply": "Done.", "actions": [{"tool": "calendar.create", "arguments": {"title": "Swim"}}, {"tool": 7}]}"#
        let reply = BrainReply.parse(text)
        #expect(reply.reply == "Done.")
        #expect(reply.actions.map(\.tool) == ["calendar.create"])
    }

    @Test func pullsTheReplyOutOfBrokenJSON() {
        // Cut off part way, as a small model can be.
        let text = #"{"reply": "Ella swims at 9, then \"the party\".", "actions": [{"tool": "calendar.cre"#
        #expect(BrainReply.parse(text).reply == #"Ella swims at 9, then "the party"."#)
    }

    @Test func neverShowsJSONItCannotRead() {
        #expect(BrainReply.parse(#"{"answer": 3, "#).reply == BrainReply.unreadable)
        #expect(BrainReply.parse("```json\n{oops}\n```").reply == BrainReply.unreadable)
    }

    @Test func plainWordsStayTheReply() {
        #expect(BrainReply.parse("Nothing on Saturday.").reply == "Nothing on Saturday.")
    }

    // MARK: Rows under the answer

    @Test func showsOnlyItemsTheBrainWasShown() {
        let reply = BrainReply(reply: "", mentions: ["E2", "made-up", "R1"])
        #expect(reply.mentioned(in: shown).map(\.id) == ["E2", "R1"])
    }

    @Test func readsIdsWrittenWithTheirSource() {
        let reply = BrainReply(reply: "", mentions: ["[calendar E1]", "reminders R1", " E2 "])
        #expect(reply.mentioned(in: shown).map(\.id) == ["E1", "R1", "E2"])
    }

    @Test func showsEachItemOnceAndNoMoreThanTheLimit() {
        let reply = BrainReply(reply: "", mentions: ["E1", "E1", "E2", "R1"])
        #expect(reply.mentioned(in: shown, limit: 2).map(\.id) == ["E1", "E2"])
    }

    // MARK: Apple's models

    @Test func guidedActionsHaveAFieldForEveryArgument() {
        let used = Set(ToolDescriptor.all.flatMap { $0.arguments.keys })
        #expect(used == Set(GuidedActionFields.names))
    }

    @Test func dropsProposalsToAddWhatTheFamilyAlreadyHas() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let start = try #require(london.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9)))
        let swim = FamilyEvent(id: "E1", title: "Swimming", start: start, end: start.addingTimeInterval(3600),
                               isAllDay: false, calendarID: "C", calendarTitle: "Family")
        let actions = [
            ProposedAction(tool: "calendar.create", arguments: ["title": "swimming ", "start": "2026-12-13T09:00:00"]),
            ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2026-12-20T09:00:00"]),
            ProposedAction(tool: "reminders.create", arguments: ["title": "Buy a present"]),
            ProposedAction(tool: "reminders.create", arguments: ["title": "Wrap the present"]),
        ]
        let kept = RepeatedProposals.dropping(actions, events: [swim], reminderTitles: ["Buy a present"], calendar: london)
        #expect(kept.map { $0.arguments["title"] } == ["Swimming", "Wrap the present"])
        #expect(kept.first?.arguments["start"] == "2026-12-20T09:00:00")
    }

    // MARK: The prompt

    @Test func bothFormatsAskForMentionsAndPlainWords() {
        let utc = TimeZone(identifier: "UTC")!
        let json = PromptBuilder.system(policy: AccessPolicy(), people: [], now: Date(), timeZone: utc)
        let guided = PromptBuilder.system(policy: AccessPolicy(), people: [], now: Date(), timeZone: utc, guided: true)
        #expect(json.contains(#""mentions""#))
        #expect(json.contains("Reply with one JSON object"))
        #expect(!guided.contains("Reply with one JSON object"))
        #expect(guided.contains("no JSON"))
    }

    @Test func appleModelsSeeEarlierRepliesAsPlainWords() {
        let history = [ConversationTurn(role: .user, text: "Saturday?"), ConversationTurn(role: .assistant, text: "Swimming at nine.")]
        let prompt = PromptBuilder.user(question: "And Sunday?", context: [], history: history)
        #expect(prompt.contains("Inglenook: Swimming at nine.\n"))
        #expect(!prompt.contains(#"{"reply""#))
    }
}
