import Foundation
import Testing
@testable import InglenookCore

/// Roadmap 5.3: the family channel's rules. Invented family: Sam, Ella and their devices.
@Suite("Family rules")
struct FamilyRulesTests {
    static let samPhone = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    static let ellaPhone = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
    static let ellaIPad = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!
    static let newPhone = UUID(uuidString: "00000000-0000-0000-0000-0000000000D4")!

    static let addEvent = ProposedAction(tool: "calendar.create", arguments: ["title": "Parents' evening", "start": "2027-01-14T18:00"])
    static let addReminder = ProposedAction(tool: "reminders.create", arguments: ["title": "Buy plimsolls"])

    /// Family on, calendars and reminders writable, with "Allow and tell me" on every action that
    /// may have it and cloud brains allowed to act: the most a user could grant.
    func generousPolicy() -> AccessPolicy {
        var policy = AccessPolicy()
        for connector in ConnectorID.allCases {
            var approvals: [String: Approval] = [:]
            for tool in ToolDescriptor.all where tool.connector == connector { approvals[tool.id] = .allowAndTell }
            policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: approvals, cloudMayAct: true), for: connector)
        }
        return policy
    }

    // MARK: Rule 4: a request is only a proposal

    @Test func aFamilyRequestNeverRuns() {
        let policy = generousPolicy()
        for tool in ToolDescriptor.all {
            let action = ProposedAction(tool: tool.id, arguments: [:])
            let decision = ActionValidator.decide(action, policy: policy, from: .family)
            #expect(decision != .run && decision != .runAndTell, "\(tool.id)")
            let request = FamilyRules.decide(request: action, policy: policy)
            #expect(request != .run && request != .runAndTell, "\(tool.id)")
        }
    }

    @Test func addingWaitsForATapEvenWithAllowAndTell() {
        let policy = generousPolicy()
        #expect(ActionValidator.decide(Self.addEvent, policy: policy, from: .onDeviceBrain) == .runAndTell)
        #expect(FamilyRules.decide(request: Self.addEvent, policy: policy) == .needsConfirmation)
        #expect(FamilyRules.decide(request: Self.addReminder, policy: policy) == .needsConfirmation)
    }

    @Test func aReadFromTheFamilyWaitsToo() {
        let action = ProposedAction(tool: "photos.find", arguments: ["query": "dog"])
        #expect(ActionValidator.decide(action, policy: generousPolicy(), from: .onDeviceBrain) == .run)
        #expect(ActionValidator.decide(action, policy: generousPolicy(), from: .family) == .needsConfirmation)
    }

    @Test func aRequestCanOnlyAskToAdd() {
        for tool in ["calendar.delete", "reminders.complete", "memory.save", "photos.find", "photos.delete", "gmail.send"] {
            let decision = FamilyRules.decide(request: ProposedAction(tool: tool, arguments: [:]), policy: generousPolicy())
            #expect(decision == .denied("A family request can't ask for \(tool)"))
        }
    }

    @Test func aRequestIsCheckedAgainstTheReceiversGrants() {
        var policy = generousPolicy()
        policy.set(Grant(access: .read), for: .calendar)
        #expect(FamilyRules.decide(request: Self.addEvent, policy: policy) == .denied("Calendars is not set to allow this"))
        policy.set(Grant(access: .readWrite, approvals: ["calendar.create": .never]), for: .calendar)
        #expect(FamilyRules.decide(request: Self.addEvent, policy: policy) == .denied("Calendars is set to never allow this"))
    }

    @Test func nothingArrivesWhileFamilyIsOff() {
        var policy = generousPolicy()
        policy.set(.off, for: .family)
        #expect(FamilyRules.decide(request: Self.addEvent, policy: policy) == .denied("Family is off"))
        #expect(FamilyRules.decide(request: Self.addEvent, policy: Vault.fresh.policy) == .denied("Family is off"))
    }

    // MARK: Request states

    @Test func onlyTheRecipientAnswersARequestOnce() {
        let ella = UUID()
        let sam = UUID()
        #expect(FamilyRules.mayMove(.pending, to: .accepted, by: ella, recipient: ella) == .allowed)
        #expect(FamilyRules.mayMove(.pending, to: .declined, by: ella, recipient: ella) == .allowed)
        #expect(FamilyRules.mayMove(.pending, to: .accepted, by: sam, recipient: ella) != .allowed)
        #expect(FamilyRules.mayMove(.accepted, to: .declined, by: ella, recipient: ella) != .allowed)
        #expect(FamilyRules.mayMove(.declined, to: .pending, by: ella, recipient: ella) != .allowed)
        #expect(FamilyRules.mayMove(.pending, to: .pending, by: ella, recipient: ella) != .allowed)
    }

    // MARK: What may be shared

    @Test func personalMemoryIsNeverShared() {
        for sharer in [FamilyRules.Sharer.user, .assistant] {
            #expect(FamilyRules.mayShare(.personalMemory, by: sharer) != .allowed)
        }
    }

    @Test func onlyTheFirstSetIsSharedAndOnlyByTheUser() {
        let firstSet: Set<FamilyRules.Content> = [.member, .personTag, .choreAssignee, .sharedFact, .request]
        for content in FamilyRules.Content.allCases {
            #expect((FamilyRules.mayShare(content, by: .user) == .allowed) == firstSet.contains(content), "\(content)")
            #expect(FamilyRules.mayShare(content, by: .assistant) != .allowed, "\(content)")
        }
    }

    // MARK: Approving a device

    func approve(_ device: UUID = newPhone, role: FamilyRules.Role = .adult, by approver: UUID = ellaPhone,
                 removed: Set<UUID> = [], compared: Bool = true) -> FamilyRuleDecision {
        FamilyRules.mayApprove(joining: device, role: role, by: approver, approvedDevices: [Self.samPhone, Self.ellaPhone],
                               removedDevices: removed, safetyCodeCompared: compared)
    }

    @Test func anyApprovedDeviceMayApproveAfterComparingTheCode() {
        #expect(approve(by: Self.samPhone) == .allowed)
        #expect(approve(by: Self.ellaPhone) == .allowed)
        #expect(approve(compared: false) == .refused("Compare the safety code on both devices first."))
    }

    @Test func outsidersSelfApprovalAndRepeatsAreRefused() {
        #expect(approve(by: Self.ellaIPad) != .allowed)
        #expect(approve(Self.ellaPhone, by: Self.ellaPhone) != .allowed)
        #expect(approve(Self.samPhone, by: Self.ellaPhone) != .allowed)
        #expect(approve(removed: [Self.newPhone]) != .allowed)
    }

    @Test func childrenAreNotInVersionOne() {
        #expect(approve(role: .child) == .refused("Children can't join yet. They come in a later version, read only."))
    }

    // MARK: Keys after a change

    static let devices: Set<UUID> = [samPhone, ellaPhone, ellaIPad]

    @Test func joiningKeepsTheEpoch() {
        #expect(FamilyRules.keyPlan(after: .deviceApproved(Self.newPhone), epoch: 3, devices: Self.devices) == .wrapCurrent(for: [Self.newPhone]))
        #expect(FamilyRules.keyPlan(after: .deviceReplacedKey(Self.ellaPhone), epoch: 3, devices: Self.devices) == .wrapCurrent(for: [Self.ellaPhone]))
    }

    @Test func removalAndLeavingMoveToANewEpoch() {
        let expected = FamilyRules.KeyPlan.newEpoch(4, wrapFor: [Self.samPhone, Self.ellaPhone])
        #expect(FamilyRules.keyPlan(after: .removed([Self.ellaIPad]), epoch: 3, devices: Self.devices) == expected)
        #expect(FamilyRules.keyPlan(after: .left([Self.ellaIPad]), epoch: 3, devices: Self.devices) == expected)
        // A whole member leaving takes all their devices out of the new key.
        #expect(FamilyRules.keyPlan(after: .left([Self.ellaPhone, Self.ellaIPad]), epoch: 3, devices: Self.devices)
                == .newEpoch(4, wrapFor: [Self.samPhone]))
    }

    @Test func theFamilyEndsWhenTheOrganiserStopsOrNoOneIsLeft() {
        #expect(FamilyRules.keyPlan(after: .organiserStopped, epoch: 3, devices: Self.devices) == .end)
        #expect(FamilyRules.keyPlan(after: .removed(Array(Self.devices)), epoch: 3, devices: Self.devices) == .end)
        #expect(FamilyRules.stopWarning.contains("ends it for everyone"))
    }

    @Test func leavingDeletesFamilyDataButKeepsYours() {
        let departure = FamilyRules.departure
        #expect(departure.deleteFamilyItems && departure.deleteFamilyKeys && departure.keepPersonalData)
        #expect(departure.notice.contains("can't take back"))
    }

    // MARK: Conflicts

    @Test func higherCounterWinsThenDeviceID() {
        let low = FamilyMerge.Stamp(counter: 2, deviceID: Self.samPhone)
        let high = FamilyMerge.Stamp(counter: 3, deviceID: Self.samPhone)
        #expect(FamilyMerge.resolve(local: high, server: low) == .local)
        #expect(FamilyMerge.resolve(local: low, server: high) == .server)
        let sam = FamilyMerge.Stamp(counter: 3, deviceID: Self.samPhone)
        let ella = FamilyMerge.Stamp(counter: 3, deviceID: Self.ellaPhone)
        #expect(FamilyMerge.resolve(local: ella, server: sam) == .local)
        #expect(FamilyMerge.resolve(local: sam, server: ella) == .server)
    }

    @Test func aDeleteBeatsAnEdit() {
        let edit = FamilyMerge.Stamp(counter: 9, deviceID: Self.ellaPhone)
        let delete = FamilyMerge.Stamp(counter: 1, deviceID: Self.samPhone, deleted: true)
        #expect(FamilyMerge.resolve(local: delete, server: edit) == .local)
        #expect(FamilyMerge.resolve(local: edit, server: delete) == .server)
    }

    @Test func bothPhonesPickTheSameWinner() {
        let stamps = [
            FamilyMerge.Stamp(counter: 1, deviceID: Self.samPhone),
            FamilyMerge.Stamp(counter: 1, deviceID: Self.ellaPhone),
            FamilyMerge.Stamp(counter: 2, deviceID: Self.samPhone),
            FamilyMerge.Stamp(counter: 1, deviceID: Self.ellaIPad, deleted: true),
            FamilyMerge.Stamp(counter: 5, deviceID: Self.samPhone, deleted: true)
        ]
        for a in stamps {
            for b in stamps where a != b {
                let onA = FamilyMerge.resolve(local: a, server: b) == .local ? a : b
                let onB = FamilyMerge.resolve(local: b, server: a) == .local ? b : a
                #expect(onA == onB)
            }
        }
    }
}
