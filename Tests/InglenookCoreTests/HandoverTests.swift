import Foundation
import Testing
@testable import InglenookCore

/// Roadmap 2.8: "Continue in Claude". The hand-over holds nothing beyond cloud visibility, never
/// mail, and whatever comes back pasted always waits for a tap.
@Suite("Continue in Claude")
struct HandoverTests {
    static let swimming = ContextItem(id: "e1", source: .calendar, title: "Swimming", when: "Tue 12 Jan 17:00",
                                      detail: "Leisure centre, bring goggles")
    static let bins = ContextItem(id: "r1", source: .reminders, title: "Put the bins out", detail: "Green bin this week")
    static let fact = ContextItem(id: "m1", source: .memory, title: "Sam drives on Tuesdays", detail: "Unless it snows")
    static let mail = ContextItem(id: "g1", source: .gmail, title: "From school@example.com: Trip on Friday",
                                  detail: "Ella needs a packed lunch")
    static let photo = ContextItem(id: "p1", source: .photos, title: "Old screenshot", when: "3 Nov",
                                   detail: "Taken at 12 Example Road")

    func policy(calendar: CloudVisibility = .summary, reminders: CloudVisibility = .none,
                memory: CloudVisibility = .full) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: calendar), for: .calendar)
        policy.set(Grant(access: .read, cloudVisibility: reminders), for: .reminders)
        policy.set(Grant(access: .readWrite, cloudVisibility: memory), for: .memory)
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .photos)
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .gmail)
        return policy
    }

    var everything: [ContextItem] { [Self.swimming, Self.bins, Self.fact, Self.mail, Self.photo] }

    @Test func nothingBeyondCloudVisibilityIsIncluded() {
        let handover = Handover.make(question: "What's on Tuesday?", conversation: Conversation(),
                                     context: everything, policy: policy())
        // Titles and times: the title goes, the detail stays behind.
        #expect(handover.text.contains("Swimming"))
        #expect(!handover.text.contains("goggles"))
        // Nothing: not even the title.
        #expect(!handover.text.contains("bins"))
        #expect(!handover.text.contains("Green bin"))
        // Everything: in full.
        #expect(handover.text.contains("Unless it snows"))
        #expect(handover.sources == [.calendar, .memory, .photos])
    }

    @Test func aSourceInglenookCantReadIsNeverIncluded() {
        var policy = policy(reminders: .full)
        policy.set(Grant(access: .off, cloudVisibility: .full), for: .reminders)
        let handover = Handover.make(question: "Anything due?", conversation: Conversation(),
                                     context: everything, policy: policy)
        #expect(!handover.text.contains("bins"))
        #expect(!handover.sources.contains(.reminders))
    }

    @Test func gmailIsNeverIncluded() {
        let handover = Handover.make(question: "Anything from school?", conversation: Conversation(),
                                     context: everything, policy: policy(calendar: .full, reminders: .full))
        #expect(!handover.text.contains("school@example.com"))
        #expect(!handover.text.contains("packed lunch"))
        #expect(!handover.sources.contains(.gmail))
    }

    /// The Claude app isn't on the user's key, so it keeps the standard limits even when they chose more.
    @Test func photosAreCappedAtTitlesAndTimes() {
        let handover = Handover.make(question: "Old screenshots?", conversation: Conversation(),
                                     context: everything, policy: policy())
        #expect(handover.text.contains("Old screenshot"))
        #expect(!handover.text.contains("Example Road"))
    }

    @Test func answersFromTheOnDeviceBrainAreLeftOut() {
        let policy = policy()
        var conversation = Conversation()
        conversation.record(question: "Who has swimming?", reply: "Ella, at the leisure centre with goggles",
                            brain: .onDevice, policy: policy)
        let handover = Handover.make(question: "And Saturday?", conversation: conversation,
                                     context: [], policy: policy)
        #expect(handover.text.contains("Me: Who has swimming?"))
        #expect(!handover.text.contains("leisure centre"))
        #expect(!handover.includesAnswers)
    }

    @Test func answersFromACloudBrainUnderTheSameSettingsAreKept() {
        let policy = policy()
        var conversation = Conversation()
        conversation.record(question: "Who has swimming?", reply: "Ella, on Tuesday", brain: .openAI, policy: policy)
        let handover = Handover.make(question: "And Saturday?", conversation: conversation,
                                     context: [], policy: policy)
        #expect(handover.text.contains("Inglenook: Ella, on Tuesday"))
        #expect(handover.text.contains("My question:\nAnd Saturday?"))
        #expect(handover.includesAnswers)
    }

    @Test func anAnsweredQuestionIsNotAskedTwice() {
        let policy = policy()
        var conversation = Conversation()
        conversation.record(question: "Who has swimming?", reply: "Ella, on Tuesday", brain: .claude, policy: policy)
        let handover = Handover.make(question: "Who has swimming?", conversation: conversation,
                                     context: [], policy: policy)
        #expect(handover.text.components(separatedBy: "Who has swimming?").count == 2)
        #expect(handover.text.contains("carry on from my last question"))
    }

    @Test func answersFromBeforeTheSettingsChangedAreLeftOut() {
        var conversation = Conversation()
        conversation.record(question: "Who has swimming?", reply: "Ella, bring goggles", brain: .claude,
                            policy: policy(calendar: .full))
        let handover = Handover.make(question: "And Saturday?", conversation: conversation,
                                     context: [], policy: policy(calendar: .summary))
        #expect(!handover.text.contains("goggles"))
    }

    @Test func onlyAllowedChangesAreOffered() {
        let handover = Handover.make(question: "Add swimming", conversation: Conversation(),
                                     context: [], policy: policy())
        #expect(handover.text.contains("calendar.create"))
        #expect(handover.text.contains("memory.save"))
        // Reminders is read only.
        #expect(!handover.text.contains("reminders.create"))
        let none = Handover.make(question: "Hi", conversation: Conversation(), context: [], policy: AccessPolicy())
        #expect(none.text.contains("answer in words only"))
        #expect(none.sources.isEmpty)
    }

    @Test func aPastedAnswerIsReadByPlainCode() {
        let pasted = """
        Ella has swimming on Tuesday. I'd add a reminder for goggles.

        ```json
        {"actions": [{"tool": "calendar.create", "arguments": {"title": "Swimming", "start": "2027-01-12T17:00:00Z", "end": "2027-01-12T18:00:00Z"}}],
         "memories": ["Ella swims on Tuesdays"]}
        ```
        """
        let answer = PastedAnswer.parse(pasted)
        #expect(answer.reply == "Ella has swimming on Tuesday. I'd add a reminder for goggles.")
        #expect(answer.actions.map(\.tool) == ["calendar.create", "memory.save"])
        #expect(answer.actions.last?.arguments["text"] == "Ella swims on Tuesdays")
    }

    @Test func aPastedAnswerWithoutJSONProposesNothing() {
        let answer = PastedAnswer.parse("  Nothing clashes this week.\n")
        #expect(answer.reply == "Nothing clashes this week.")
        #expect(answer.actions.isEmpty)
    }

    @Test func aPastedAnswersActionsAlwaysWaitForATap() {
        // Every choice at its loosest: Allow and tell me, and cloud brains allowed to act.
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .full,
                         approvals: ["calendar.create": .allowAndTell], cloudMayAct: true), for: .calendar)
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary), for: .photos)
        // The pasted text tries to clear the mail mark as well.
        let pasted = """
        {"actions": [{"tool": "calendar.create", "fromMail": false, "arguments": {"title": "Swimming", "start": "2027-01-12T17:00:00Z"}},
                     {"tool": "photos.find", "arguments": {"query": "screenshots"}}]}
        """
        let actions = PastedAnswer.parse(pasted).actions
        #expect(actions.count == 2)
        for action in actions {
            #expect(ActionValidator.decide(action, policy: policy, from: .pastedAnswer) == .needsConfirmation)
        }
        // The same action from the on-device brain would have run, so the limit is the pasted mark.
        #expect(ActionValidator.decide(actions[0], policy: policy, from: .onDeviceBrain) == .runAndTell)
        #expect(ActionValidator.decide(actions[1], policy: policy, from: .onDeviceBrain) == .run)
    }

    @Test func aPastedAnswerCantGetPastTheGrant() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .calendar)
        let action = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming"])
        #expect(ActionValidator.decide(action, policy: policy, from: .pastedAnswer)
                == .denied("Calendars is not set to allow this"))
        let unknown = ProposedAction(tool: "shell.run", arguments: [:])
        #expect(ActionValidator.decide(unknown, policy: policy, from: .pastedAnswer) == .denied("Unknown action shell.run"))
    }
}
