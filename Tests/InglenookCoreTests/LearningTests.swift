import Foundation
import Testing
@testable import InglenookCore

/// Rule 6: learning from each source has its own switch (Off, Ask me, Learn and show me), starting
/// at Ask me, and every fact keeps where it came from.
@Suite("Learning")
struct LearningTests {
    static let fact = ProposedAction(tool: MemoryItem.saveTool, arguments: ["text": "Sam swims on Tuesdays"])

    static func policy(_ mode: LearningMode = .askMe, for source: LearningSource = .ask, cloudMayAct: Bool = false) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudMayAct: cloudMayAct), for: .memory)
        policy.learning.set(mode, for: source)
        return policy
    }

    @Test func everySourceStartsAtAskMe() {
        for source in LearningSource.allCases {
            #expect(LearningSettings.standard.mode(for: source) == .askMe)
            #expect(AccessPolicy().learning.mode(for: source) == .askMe)
        }
    }

    @Test func askMeWaitsForYourTap() {
        #expect(ActionValidator.decide(Self.fact, policy: Self.policy(.askMe), from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func offRefusesAndSaysWhy() {
        let decision = ActionValidator.decide(Self.fact, policy: Self.policy(.off), from: .onDeviceBrain)
        #expect(decision == .denied("Not remembered: learning from a question in Ask is off"))
    }

    @Test func learnAndShowSavesThenTellsForTheOnDeviceBrain() {
        #expect(ActionValidator.decide(Self.fact, policy: Self.policy(.learnAndShow), from: .onDeviceBrain) == .runAndTell)
    }

    @Test func cloudBrainsStillAskUnlessYouLetThem() {
        #expect(ActionValidator.decide(Self.fact, policy: Self.policy(.learnAndShow), from: .cloudBrain) == .needsConfirmation)
        #expect(ActionValidator.decide(Self.fact, policy: Self.policy(.learnAndShow, cloudMayAct: true), from: .cloudBrain) == .runAndTell)
    }

    @Test func memoryMustBeReadAndWrite() {
        var policy = Self.policy(.learnAndShow)
        policy.set(Grant(access: .read), for: .memory)
        guard case .denied = ActionValidator.decide(Self.fact, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Memory read only should refuse a new fact")
            return
        }
    }

    @Test(arguments: [LearningSource.skills, .email, .claudeApp, .macApps, .family, .capture])
    func onlyYourQuestionsMayLearnWithoutAsking(source: LearningSource) {
        var settings = LearningSettings()
        settings.set(.learnAndShow, for: source)
        #expect(settings.mode(for: source) == .askMe)
        #expect(source.modes == [.off, .askMe])
    }

    @Test func emailWinsOverWhoProposedIt() {
        #expect(LearningSource(proposer: .onDeviceBrain, fromMail: true) == .email)
        #expect(LearningSource(proposer: .cloudBrain, fromMail: false) == .ask)
        #expect(LearningSource(proposer: .pastedAnswer, fromMail: false) == .claudeApp)
        #expect(LearningSource(proposer: .macApp, fromMail: false) == .macApps)
    }

    @Test func aFactFromAnEmailFollowsTheEmailSwitch() {
        var fromMail = Self.fact
        fromMail.fromMail = true
        let off = Self.policy(.off, for: .email)
        guard case .denied = ActionValidator.decide(fromMail, policy: off, from: .onDeviceBrain) else {
            Issue.record("Email learning off should refuse")
            return
        }
        // Your questions in Ask still learn without asking; the email doesn't.
        var both = Self.policy(.learnAndShow, for: .ask)
        both.learning.set(.askMe, for: .email)
        #expect(ActionValidator.decide(fromMail, policy: both, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func skillsAndMacAppsWaitEvenIfTheirSwitchWereLooser() {
        let policy = Self.policy(.learnAndShow)
        #expect(ActionValidator.decide(Self.fact, policy: policy, from: .skill) == .needsConfirmation)
        #expect(ActionValidator.decide(Self.fact, policy: policy, from: .macApp) == .needsConfirmation)
    }

    @Test func otherActionsKeepTheirOwnApproval() {
        let event = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2027-01-05T17:00:00Z"])
        var policy = Self.policy(.off)
        policy.set(Grant(access: .readWrite), for: .calendar)
        #expect(ActionValidator.decide(event, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func theSwitchesSurviveTheVaultAndOlderFilesOpen() throws {
        var vault = Vault(policy: Self.policy(.learnAndShow))
        vault.policy.learning.set(.off, for: .email)
        let decoded = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(decoded.policy.learning == vault.policy.learning)

        let older = try JSONDecoder().decode(AccessPolicy.self, from: Data(#"{"grants":{}}"#.utf8))
        #expect(older.learning == .standard)
        // A choice a source can't have, or one this version doesn't know, reads as Ask me.
        let odd = try JSONDecoder().decode(LearningSettings.self, from: Data(#"{"email":"learnAndShow","ask":"later","nope":"off"}"#.utf8))
        #expect(odd.mode(for: .email) == .askMe)
        #expect(odd.mode(for: .ask) == .askMe)
    }

    @Test func aFactSaysWhereItCameFrom() throws {
        var learned = MemoryItem(text: "Sam swims on Tuesdays", origin: .brain, source: .ask, learnedBy: "Claude (Anthropic)")
        #expect(learned.provenance == "Learned from a question in Ask, by Claude (Anthropic)")
        learned.edited = true
        #expect(learned.provenance == "Learned from a question in Ask, by Claude (Anthropic). Edited by you")
        #expect(MemoryItem(text: "x", origin: .user).provenance == "Added by you")
        #expect(MemoryItem(text: "x", origin: .brain).provenance == "Learned")

        // Facts saved before provenance was kept still open.
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"Bins go out on Sunday","origin":"brain","createdAt":0}"#
        let item = try JSONDecoder().decode(MemoryItem.self, from: Data(old.utf8))
        #expect(item.source == nil)
        #expect(!item.edited)
    }
}

extension LearningTests {
    /// The approval picker for memory.save is gone from Connections, so an old Never there
    /// mustn't block learning with no way to undo it.
    @Test func anOldNeverOnRememberingIsIgnored() {
        var policy = Self.policy(.learnAndShow)
        policy.set(Grant(access: .readWrite, approvals: [MemoryItem.saveTool: .never]), for: .memory)
        #expect(ActionValidator.decide(Self.fact, policy: policy, from: .onDeviceBrain) == .runAndTell)
    }
}
