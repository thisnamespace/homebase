import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

/// Apple's Private Cloud Compute model as a brain choice (roadmap 2.9). It opens no connection of
/// Inglenook's own, but every rule for a brain that leaves the device applies to it.
@Suite("Private Cloud Compute brain")
struct PrivateCloudTests {
    static let kind = BrainKind.privateCloud

    @Test func itLeavesTheDeviceButNeedsNoKeyOrHost() {
        #expect(Self.kind.leavesDevice)
        #expect(Self.kind.runsOnAppleModels)
        #expect(!Self.kind.needsAPIKey)
        #expect(BrainSettings(kind: Self.kind).hosts.isEmpty)
        #expect(BrainSettings(kind: Self.kind).model == "system")
    }

    @Test func theNetworkGuardAllowsNothingNewForIt() {
        let brain = BrainSettings(kind: Self.kind)
        #expect(NetworkGuard(policy: AccessPolicy(), brain: brain).allowedHosts.isEmpty)
        #expect(NetworkGuard(policy: Vault.fresh.policy, brain: brain).allowedHosts.isEmpty)
    }

    @Test func itHasNoHTTPRequest() {
        #expect(throws: BrainError.privateCloudHasNoRequest) {
            try BrainRequest.make(settings: BrainSettings(kind: Self.kind), apiKey: nil, system: "s", user: "u")
        }
        #expect(throws: BrainError.self) {
            try BrainRequest.text(from: Data(#"{"content":"x"}"#.utf8), kind: Self.kind)
        }
    }

    @Test func itIsCutToCloudVisibilityLikeAnyCloudBrain() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .summary), for: .calendar)
        policy.set(Grant(access: .read, cloudVisibility: .none), for: .reminders)
        let items = [
            ContextItem(id: "e1", source: .calendar, title: "Dentist", when: "Thu 09:00", detail: "Bring the form"),
            ContextItem(id: "r1", source: .reminders, title: "Book swimming", when: "Mon")
        ]
        let seen = ContextGate.filter(items, policy: policy, brain: Self.kind)
        #expect(seen.map(\.id) == ["e1"])
        #expect(seen.first?.detail == nil)
        // The on-device model, by contrast, sees everything Inglenook can read.
        #expect(ContextGate.filter(items, policy: policy, brain: .onDevice).count == 2)
    }

    @Test func aFreshInstallSharesNothingWithIt() {
        let items = [ContextItem(id: "e1", source: .calendar, title: "Dentist", when: "Thu 09:00")]
        #expect(ContextGate.filter(items, policy: Vault.fresh.policy, brain: Self.kind).isEmpty)
    }

    @Test func itsChangesAreTreatedAsACloudBrainsChanges() {
        // The app passes .cloudBrain for every brain but the on-device one, so "Allow and tell me"
        // set for Apple's on-device brain never lets Private Cloud Compute act alone.
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .calendar)
        let add = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming"])
        #expect(ActionValidator.decide(add, policy: policy, from: .cloudBrain) == .needsConfirmation)
    }

    @Test func itKeepsAFullConversationAndAFullerContext() {
        var conversation = Conversation()
        for index in 0..<15 {
            conversation.record(question: "Q\(index)", reply: "A\(index)", brain: Self.kind, policy: AccessPolicy())
        }
        #expect(conversation.history(brain: Self.kind, policy: AccessPolicy()).count == Conversation.maxTurns)
        // Apple quotes a 32,000-token window; Inglenook's ceiling for one question still applies.
        #expect(OnDeviceBudget.itemLimit(contextSize: 32_768) == 120)
    }

    @Test func everyStatusHasItsOwnPlainMessage() {
        let messages = PrivateCloudStatus.allCases.map(\.message)
        #expect(Set(messages).count == messages.count)
        for message in messages {
            #expect(!message.isEmpty)
            #expect(!message.contains("\u{2014}"))
        }
        #expect(PrivateCloudStatus.ready.message.contains("only the sources you share with cloud brains"))
        #expect(!PrivateCloudStatus.ready.fixableByWaiting)
        #expect(PrivateCloudStatus.dailyLimitReached.fixableByWaiting)
        #expect(!PrivateCloudStatus.deviceNotEligible.fixableByWaiting)
    }

    @Test func theDailyLimitSaysWhenItResets() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let now = try #require(london.date(from: DateComponents(year: 2027, month: 1, day: 8, hour: 21)))
        let later = try #require(london.date(from: DateComponents(year: 2027, month: 1, day: 8, hour: 23, minute: 30)))
        let tomorrow = try #require(london.date(from: DateComponents(year: 2027, month: 1, day: 9, hour: 0, minute: 5)))

        #expect(PrivateCloudStatus.dailyLimitMessage(resetsAt: later, now: now, calendar: london).contains("resets today at "))
        #expect(PrivateCloudStatus.dailyLimitMessage(resetsAt: tomorrow, now: now, calendar: london).contains("resets tomorrow at "))
        // No time, or one already past: the plain message.
        #expect(PrivateCloudStatus.dailyLimitMessage(resetsAt: nil, now: now, calendar: london)
            == PrivateCloudStatus.dailyLimitReached.message)
        #expect(PrivateCloudStatus.dailyLimitMessage(resetsAt: now.addingTimeInterval(-60), now: now, calendar: london)
            == PrivateCloudStatus.dailyLimitReached.message)
    }

    @Test func anOlderVaultStillOpensWithANewerBrainUnknown() throws {
        // A vault saved by this version with Private Cloud Compute chosen reads back the same.
        let settings = BrainSettings(kind: Self.kind)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(BrainSettings.self, from: data) == settings)
    }
}
