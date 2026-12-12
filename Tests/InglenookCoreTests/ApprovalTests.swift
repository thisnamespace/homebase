import Foundation
import Testing
@testable import InglenookCore

/// Roadmap 2.6 and rule 4: how each change the brain proposes is approved, and the limits no
/// choice can lift.
@Suite("Approvals")
struct ApprovalTests {
    static let create = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2027-01-12T17:00"])
    static let tickOff = ProposedAction(tool: "reminders.complete", arguments: ["reminderID": "r1"])

    func policy(_ approvals: [String: Approval] = [:], cloudMayAct: Bool = false) -> AccessPolicy {
        var policy = AccessPolicy()
        let calendar = approvals.filter { $0.key.hasPrefix("calendar.") }
        let reminders = approvals.filter { $0.key.hasPrefix("reminders.") }
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary, approvals: calendar, cloudMayAct: cloudMayAct), for: .calendar)
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary, approvals: reminders, cloudMayAct: cloudMayAct), for: .reminders)
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary, approvals: [:], cloudMayAct: cloudMayAct), for: .photos)
        return policy
    }

    @Test func everyChangeAsksByDefault() {
        let policy = policy()
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(Self.create, policy: policy, from: proposer) == .needsConfirmation)
        }
    }

    @Test func allowAndTellRunsForTheOnDeviceBrain() {
        let policy = policy(["calendar.create": .allowAndTell])
        #expect(ActionValidator.decide(Self.create, policy: policy, from: .onDeviceBrain) == .runAndTell)
    }

    @Test func cloudBrainsAskUnlessTheUserLetsThemAct() {
        let asked = policy(["calendar.create": .allowAndTell])
        #expect(ActionValidator.decide(Self.create, policy: asked, from: .cloudBrain) == .needsConfirmation)
        let allowed = policy(["calendar.create": .allowAndTell], cloudMayAct: true)
        #expect(ActionValidator.decide(Self.create, policy: allowed, from: .cloudBrain) == .runAndTell)
    }

    @Test func skillsAndMacAppsAlwaysAsk() {
        let policy = policy(["calendar.create": .allowAndTell], cloudMayAct: true)
        #expect(ActionValidator.decide(Self.create, policy: policy, from: .skill) == .needsConfirmation)
        #expect(ActionValidator.decide(Self.create, policy: policy, from: .macApp) == .needsConfirmation)
    }

    @Test func neverRefusesWhoeverAsks() {
        let policy = policy(["reminders.complete": .never])
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(Self.tickOff, policy: policy, from: proposer)
                    == .denied("Reminders is set to never allow this"))
        }
    }

    @Test func neverRefusesEvenWhenTheActionCameFromAnEmail() {
        var action = Self.tickOff
        action.fromMail = true
        #expect(ActionValidator.decide(action, policy: policy(["reminders.complete": .never]), from: .onDeviceBrain)
                == .denied("Reminders is set to never allow this"))
    }

    /// Deletes, and later anything that leaves the house, can't be set to run without asking.
    @Test(arguments: ToolDescriptor.all.filter(\.alwaysConfirm))
    func fixedLimitsCannotBeLifted(tool: ToolDescriptor) {
        // shortcuts.run only opens a Shortcut on the user's list, so the test names one that is.
        var policy = AccessPolicy(allowedShortcuts: ["Holiday mode"])
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary, approvals: [tool.id: .allowAndTell], cloudMayAct: true),
                   for: tool.connector)
        #expect(policy.grant(for: tool.connector).approval(for: tool.id) == .ask)
        let action = ProposedAction(tool: tool.id, arguments: tool.id == "shortcuts.run" ? ["name": "Holiday mode"] : [:])
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
        }
    }

    @Test func deletesAlwaysAsk() {
        #expect(ToolDescriptor.descriptor("calendar.delete")?.alwaysConfirm == true)
        #expect(ToolDescriptor.descriptor("photos.delete")?.alwaysConfirm == true)
    }

    @Test func anythingFromAnEmailAsks() {
        var action = Self.create
        action.fromMail = true
        let policy = policy(["calendar.create": .allowAndTell], cloudMayAct: true)
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func readsRunWithoutAChoice() {
        let find = ProposedAction(tool: "photos.find", arguments: ["query": "screenshots"])
        #expect(ActionValidator.decide(find, policy: policy(), from: .onDeviceBrain) == .run)
    }

    /// A brain can't approve its own action: anything it adds to the action is ignored.
    @Test func noBrainCanLiftALimit() {
        let text = #"{"reply":"Done","actions":[{"tool":"calendar.create","arguments":{"title":"Swimming"},"approval":"allowAndTell","fromMail":false,"confirmed":true}]}"#
        let reply = BrainReply.parse(text)
        #expect(reply.actions.count == 1)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain] {
            #expect(ActionValidator.decide(reply.actions[0], policy: policy(), from: proposer) == .needsConfirmation)
        }
    }

    @Test func choicesForOtherSourcesOrUnknownActionsAreDropped() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, approvals: ["reminders.create": .allowAndTell, "shell.run": .allowAndTell]), for: .calendar)
        #expect(policy.grant(for: .calendar).approvals.isEmpty)
    }

    // MARK: Older vaults

    @Test func askBeforeEveryChangeOnStaysAsking() throws {
        let json = #"{"grants":{"calendar":{"access":"readWrite","cloudVisibility":"summary","confirmWrites":true}}}"#
        let policy = try JSONDecoder().decode(AccessPolicy.self, from: Data(json.utf8))
        #expect(policy.grant(for: .calendar).approvals.isEmpty)
        #expect(ActionValidator.decide(Self.create, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func askBeforeEveryChangeOffBecomesAllowAndTellOnDeviceOnly() throws {
        let json = #"{"grants":{"calendar":{"access":"readWrite","cloudVisibility":"summary","confirmWrites":false}}}"#
        let policy = try JSONDecoder().decode(AccessPolicy.self, from: Data(json.utf8))
        let grant = policy.grant(for: .calendar)
        #expect(grant.approval(for: "calendar.create") == .allowAndTell)
        #expect(grant.approval(for: "calendar.delete") == .ask)
        #expect(grant.cloudMayAct == false)
        #expect(ActionValidator.decide(Self.create, policy: policy, from: .onDeviceBrain) == .runAndTell)
        #expect(ActionValidator.decide(Self.create, policy: policy, from: .cloudBrain) == .needsConfirmation)
    }

    @Test func anUnknownChoiceReadsAsAsk() throws {
        let json = #"{"grants":{"calendar":{"access":"readWrite","cloudVisibility":"none","approvals":{"calendar.create":"always"}}}}"#
        let policy = try JSONDecoder().decode(AccessPolicy.self, from: Data(json.utf8))
        #expect(policy.grant(for: .calendar).approval(for: "calendar.create") == .ask)
    }

    @Test func theOldSwitchIsNotWrittenBack() throws {
        let json = #"{"grants":{"reminders":{"access":"readWrite","cloudVisibility":"none","confirmWrites":false}}}"#
        let policy = try JSONDecoder().decode(AccessPolicy.self, from: Data(json.utf8))
        let saved = String(decoding: try JSONEncoder().encode(policy), as: UTF8.self)
        #expect(!saved.contains("confirmWrites"))
        let again = try JSONDecoder().decode(AccessPolicy.self, from: Data(saved.utf8))
        #expect(again == policy)
    }
}

@Suite("Action log")
struct ActionLogTests {
    @Test func theLogKeepsNoTitles() throws {
        var vault = Vault()
        vault.record(ActionRecord(tool: "calendar.create", by: "Apple's on-device model"))
        let saved = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(saved.contains("calendar.create"))
        #expect(!saved.contains("Swimming"))
        #expect(vault.actionLog.first?.summary == "Add an event")
    }

    @Test func undoIsRecorded() {
        var vault = Vault()
        let record = ActionRecord(tool: "reminders.complete", by: "Apple's on-device model")
        vault.record(record)
        vault.markUndone(record.id)
        #expect(vault.actionLog.first?.undone == true)
    }

    @Test func anOlderVaultOpensWithAnEmptyLog() throws {
        let vault = try JSONDecoder().decode(Vault.self, from: Data("{}".utf8))
        #expect(vault.actionLog.isEmpty)
    }
}
