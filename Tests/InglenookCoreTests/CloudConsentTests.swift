import Foundation
import Testing
@testable import InglenookCore

/// The sheet before the first send to a brain off the device (guideline 5.1.2(i), and gap 1 in
/// docs/privacy-tiers.md): who gets it, which sources at what level, and what they keep.
@Suite("Cloud consent")
struct CloudConsentTests {
    static let claude = BrainSettings(kind: .claude)

    static func policy(calendar: CloudVisibility = .summary, reminders: CloudVisibility = .none) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: calendar), for: .calendar)
        policy.set(Grant(access: .read, cloudVisibility: reminders), for: .reminders)
        return policy
    }

    @Test func theOnDeviceBrainNeverAsks() {
        #expect(ConsentBook.summary(policy: Self.policy(), settings: .onDevice) == nil)
        #expect(!ConsentBook.needsConsent(policy: Self.policy(), settings: .onDevice, consents: []))
    }

    @Test(arguments: [BrainKind.privateCloud, .claude, .openAI, .gemini, .ollama])
    func everyBrainOffTheDeviceAsksFirst(kind: BrainKind) throws {
        let settings = BrainSettings(kind: kind, ollamaHost: "192.168.1.20:11434")
        #expect(ConsentBook.needsConsent(policy: Self.policy(), settings: settings, consents: []))
        let summary = try #require(ConsentBook.summary(policy: Self.policy(), settings: settings))
        #expect(!summary.keeps.isEmpty)
        #expect(!summary.recipient.isEmpty)
    }

    @Test func itNamesTheProviderAndHost() throws {
        let summary = try #require(ConsentBook.summary(policy: Self.policy(), settings: Self.claude))
        #expect(summary.recipient == "Anthropic")
        #expect(summary.destination == "api.anthropic.com")
        let cloud = try #require(ConsentBook.summary(policy: Self.policy(), settings: BrainSettings(kind: .privateCloud)))
        #expect(cloud.destination == BrainKind.privateCloudDestination)
    }

    @Test func itListsOnlySourcesTheBrainCanSeeAtTheirLevel() throws {
        let summary = try #require(ConsentBook.summary(policy: Self.policy(calendar: .full, reminders: .none), settings: Self.claude))
        #expect(summary.shares.map(\.source) == [.calendar])
        #expect(summary.shares.first?.visibility == .full)
    }

    @Test func aSourceIsShownAtTheBrainsCapNotTheRawGrant() throws {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .capture)
        let yours = try #require(ConsentBook.summary(policy: policy, settings: Self.claude))
        let ollama = try #require(ConsentBook.summary(policy: policy, settings: BrainSettings(kind: .ollama, ollamaHost: "10.0.0.2")))
        #expect(yours.shares.first { $0.source == .capture }?.visibility == .full)
        #expect(ollama.shares.first { $0.source == .capture }?.visibility == .summary)
    }

    @Test func nothingSharedStillAsksBecauseTheQuestionGoes() throws {
        let summary = try #require(ConsentBook.summary(policy: AccessPolicy(), settings: Self.claude))
        #expect(summary.shares.isEmpty)
        #expect(ConsentBook.needsConsent(policy: AccessPolicy(), settings: Self.claude, consents: []))
    }

    @Test func agreeingCoversTheSameShare() {
        var vault = Vault(policy: Self.policy(), brain: Self.claude)
        #expect(vault.needsCloudConsent)
        vault.agree(to: ConsentBook.summary(policy: vault.policy, settings: vault.brain)!)
        #expect(!vault.needsCloudConsent)
        // Showing less than was agreed doesn't ask again.
        vault.policy.set(Grant(access: .read, cloudVisibility: .none), for: .calendar)
        #expect(!vault.needsCloudConsent)
    }

    @Test func showingMoreAsksAgain() {
        var vault = Vault(policy: Self.policy(calendar: .summary), brain: Self.claude)
        vault.agree(to: ConsentBook.summary(policy: vault.policy, settings: vault.brain)!)
        vault.policy.set(Grant(access: .read, cloudVisibility: .full), for: .calendar)
        #expect(vault.needsCloudConsent)
        vault.policy.set(Grant(access: .read, cloudVisibility: .summary), for: .calendar)
        vault.policy.set(Grant(access: .read, cloudVisibility: .summary), for: .reminders)
        #expect(vault.needsCloudConsent)
    }

    @Test func eachBrainAndHostAsksForItself() {
        var vault = Vault(policy: Self.policy(), brain: Self.claude)
        vault.agree(to: ConsentBook.summary(policy: vault.policy, settings: vault.brain)!)
        vault.brain = BrainSettings(kind: .openAI)
        #expect(vault.needsCloudConsent)

        vault.brain = BrainSettings(kind: .ollama, ollamaHost: "192.168.1.20:11434")
        vault.agree(to: ConsentBook.summary(policy: vault.policy, settings: vault.brain)!)
        #expect(!vault.needsCloudConsent)
        vault.brain = BrainSettings(kind: .ollama, ollamaHost: "192.168.1.30:11434")
        #expect(vault.needsCloudConsent)
    }

    @Test func withdrawingAsksAgain() {
        var vault = Vault(policy: Self.policy(), brain: Self.claude)
        vault.agree(to: ConsentBook.summary(policy: vault.policy, settings: vault.brain)!)
        vault.withdrawConsent(for: .claude)
        #expect(vault.needsCloudConsent)
        #expect(vault.cloudConsents.isEmpty)
    }

    @Test func agreeingTwiceKeepsOneRecord() {
        var vault = Vault(policy: Self.policy(), brain: Self.claude)
        let summary = ConsentBook.summary(policy: vault.policy, settings: vault.brain)!
        vault.agree(to: summary)
        vault.agree(to: summary)
        #expect(vault.cloudConsents.count == 1)
    }

    @Test func consentsSurviveTheVaultAndOlderFilesOpen() throws {
        var vault = Vault(policy: Self.policy(), brain: Self.claude)
        vault.agree(to: ConsentBook.summary(policy: vault.policy, settings: vault.brain)!, at: Date(timeIntervalSince1970: 1_800_000_000))
        let decoded = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(decoded.cloudConsents == vault.cloudConsents)
        #expect(!decoded.needsCloudConsent)

        let older = try JSONDecoder().decode(Vault.self, from: Data(#"{"version":1}"#.utf8))
        #expect(older.cloudConsents.isEmpty)
    }

    @Test func geminiSaysWhatTheFreeTierMeans() throws {
        let summary = try #require(ConsentBook.summary(policy: Self.policy(), settings: BrainSettings(kind: .gemini)))
        #expect(summary.keeps.contains { $0.contains("free tier") })
    }
}

/// Gaps 3 and 6 in docs/privacy-tiers.md.
@Suite("What providers keep")
struct ProviderKeepsTests {
    @Test func everyProviderOnAKeyOrNetworkHasALineForAsk() {
        for kind in [BrainKind.claude, .openAI, .gemini, .ollama] {
            #expect(ConsentBook.keepsInBrief(kind)?.isEmpty == false)
        }
        #expect(ConsentBook.keepsInBrief(.onDevice) == nil)
        #expect(ConsentBook.keepsInBrief(.privateCloud) == nil)
    }

    @Test func geminiWarnsAboutTheFreeTier() {
        #expect(ConsentBook.keepsInBrief(.gemini)!.contains("free tier"))
        #expect(ConsentBook.geminiFreeTierWarning.contains("people at Google may read them"))
        #expect(ConsentBook.geminiFreeTierWarning.contains("billing"))
    }
}

extension CloudConsentTests {
    @Test func aConsentThisBuildCantReadIsDroppedNotFatal() throws {
        let json = #"{"version":1,"cloudConsents":[{"brain":"claude","destination":"api.anthropic.com","sources":{"calendar":"summary"},"agreedAt":0},{"brain":"somethingNew","destination":"x","sources":{},"agreedAt":0}]}"#
        let vault = try JSONDecoder().decode(Vault.self, from: Data(json.utf8))
        #expect(vault.cloudConsents.map(\.brain) == [.claude])
    }
}
