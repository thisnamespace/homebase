import Foundation
import Testing
@testable import InglenookCore

/// Email rules: anything from a message waits for a tap, no mail reaches a cloud brain,
/// and the vault keeps message ids only. Every name, address and date here is invented.
@Suite("Mail rules")
struct MailTests {
    static let message = MailSummary(
        id: "msg-1001", fromAddress: "office@riverside-school.example.com", fromName: "Riverside School",
        subject: "Sports day on Friday", date: Date(timeIntervalSince1970: 1_800_000_000),
        snippet: "Sports day starts at 14:00 on the top field", body: "Please bring a water bottle and sun hat.",
        senderCheck: .passed)

    static var suggestion: MailSuggestion {
        let start = Date(timeIntervalSince1970: 1_800_200_000)
        return MailSuggestion(draft: EventDraft(title: "Sports day", start: start, end: start.addingTimeInterval(7200)),
                              provenance: MailProvenance(message))
    }

    func calendarPolicy(confirmWrites: Bool) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, approvals: confirmWrites ? [:] : ["calendar.create": .allowAndTell]), for: .calendar)
        policy.set(Grant(access: .read), for: .gmail)
        return policy
    }

    // MARK: Waiting for a tap

    @Test func mailActionsWaitEvenWithAskFirstOff() {
        let policy = calendarPolicy(confirmWrites: false)
        let plain = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming"])
        #expect(ActionValidator.decide(plain, policy: policy, from: .onDeviceBrain) == .runAndTell)
        #expect(ActionValidator.decide(Self.suggestion.action, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func mailActionsStillNeedTheGrant() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .calendar)
        #expect(ActionValidator.decide(Self.suggestion.action, policy: policy, from: .onDeviceBrain) == .denied("Calendars is not set to allow this"))
    }

    @Test func suggestionCarriesNoLinksOrBody() {
        let action = Self.suggestion.action
        #expect(action.fromMail)
        #expect(action.tool == "calendar.create")
        #expect(Set(action.arguments.keys) == ["title", "start", "end"])
        #expect(Self.suggestion.provenance.fromAddress == "office@riverside-school.example.com")
    }

    @Test(arguments: BrainKind.allCases)
    func everyBrainShownMailHasItsActionsMarked(kind: BrainKind) {
        let policy = calendarPolicy(confirmWrites: false)
        let shown = ContextGate.filter([Self.message.contextItem(when: "Fri 14:00")], policy: policy, brain: kind)
        let reply = BrainReply(reply: "Added", actions: [ProposedAction(tool: "calendar.create", arguments: ["title": "Sports day"])],
                               memories: ["Sports day is on Friday"])
        let actions = MailRule.actions(in: reply, shown: shown)
        #expect(actions.map(\.tool) == ["calendar.create", "memory.save"])
        if kind.leavesDevice {
            // A cloud brain is never shown mail, so there is nothing to mark.
            #expect(shown.isEmpty)
        } else {
            #expect(actions.allSatisfy { $0.fromMail })
            #expect(actions.allSatisfy {
                let decision = ActionValidator.decide($0, policy: policy, from: .onDeviceBrain)
                return decision != .run && decision != .runAndTell
            })
        }
    }

    @Test func noMailShownLeavesActionsAlone() {
        let reply = BrainReply(reply: "Added", actions: [ProposedAction(tool: "calendar.create", arguments: [:])])
        let shown = [ContextItem(id: "e1", source: .calendar, title: "Swimming")]
        #expect(MailRule.actions(in: reply, shown: shown).allSatisfy { !$0.fromMail })
    }

    @Test func aBrainCannotClearTheMark() throws {
        let text = #"{"reply":"ok","actions":[{"tool":"calendar.create","arguments":{"title":"Trip"},"fromMail":false}]}"#
        let reply = BrainReply.parse(text)
        #expect(reply.actions.first?.fromMail == false)
        let marked = MailRule.actions(in: reply, shown: [Self.message.contextItem(when: "Fri")])
        #expect(marked.first?.fromMail == true)

        let saved = try JSONEncoder().encode(Self.suggestion.action)
        #expect(try JSONDecoder().decode(ProposedAction.self, from: saved).fromMail)
    }

    // MARK: Cloud brains and the Mac connector

    @Test func gmailIsOffByDefaultAndNotYetBuilt() {
        let manifest = ConnectorManifest.manifest(for: .gmail)
        #expect(Vault.fresh.policy.grant(for: .gmail) == .off)
        #expect(manifest.status == .planned)
        #expect(manifest.maxCloudVisibility == CloudVisibility.none)
        #expect(manifest.ownKeyMaxCloudVisibility == CloudVisibility.none)
    }

    @Test func mailNeverReachesCloudBrains() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .gmail)
        #expect(policy.grant(for: .gmail).cloudVisibility == CloudVisibility.none)
        #expect(MCPHandler.visibility(.gmail, policy) == CloudVisibility.none)
        #expect(policy.cloudVisibility(for: .gmail, yourKey: true) == CloudVisibility.none)

        let item = Self.message.contextItem(when: "Fri 14:00")
        for kind in BrainKind.allCases {
            let seen = ContextGate.filter([item], policy: policy, brain: kind)
            #expect(seen == (kind.leavesDevice ? [] : [item]))
        }
    }

    @Test func anOlderVaultCannotShowMailToACloudBrain() throws {
        let saved = #"{"policy":{"grants":{"gmail":{"access":"read","cloudVisibility":"full","confirmWrites":false}}}}"#
        let vault = try JSONDecoder().decode(Vault.self, from: Data(saved.utf8))
        #expect(vault.policy.grant(for: .gmail).access == .read)
        #expect(vault.policy.grant(for: .gmail).cloudVisibility == CloudVisibility.none)
        let seen = ContextGate.filter([Self.message.contextItem(when: "Fri")], policy: vault.policy, brain: .claude)
        #expect(seen.isEmpty)
    }

    @Test func otherSourcesKeepTheirCloudVisibility() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .calendar)
        #expect(policy.grant(for: .calendar).cloudVisibility == .full)
    }

    @Test func titlesAndTimesDropTheSnippetAndBody() {
        let item = Self.message.contextItem(when: "Fri 14:00")
        #expect(item.title == "From Riverside School <office@riverside-school.example.com>: Sports day on Friday")
        #expect(item.detail?.contains("top field") == true)
        #expect(item.detail?.contains("water bottle") == true)
        // What `ContextGate` keeps at Titles and times, should the ceiling ever allow it.
        var cut = item
        cut.detail = nil
        let line = PromptBuilder.lines([cut]).joined()
        #expect(!line.contains("top field"))
        #expect(!line.contains("water bottle"))
    }

    @Test func senderAlwaysShowsTheRealAddress() {
        let forged = MailSummary(id: "m2", fromAddress: "x@evil.example", fromName: "PayPal", subject: "Hi",
                                 date: Date(), snippet: "")
        #expect(forged.sender == "PayPal <x@evil.example>")
        #expect(forged.senderCheck == .notVerified)
        #expect(MailSummary(id: "m3", fromAddress: "a@example.com", subject: "", date: Date(), snippet: "").sender == "a@example.com")
    }

    // MARK: The vault

    @Test func mailTypesCannotBeSaved() {
        #expect(!(MailSummary.self is any Encodable.Type))
        #expect(!(MailSuggestion.self is any Encodable.Type))
        #expect(!(MailProvenance.self is any Encodable.Type))
    }

    @Test func vaultKeepsOnlyMessageIDs() throws {
        var vault = Vault.fresh
        vault.markMailHandled(Self.message.id)
        let json = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(json.contains("msg-1001"))
        for text in [Self.message.subject, Self.message.snippet, Self.message.body!, Self.message.fromAddress, "Riverside"] {
            #expect(!json.contains(text))
        }
        let key = VaultCrypto.newKey()
        let opened = try VaultCrypto.open(try VaultCrypto.seal(vault, key: key), key: key)
        #expect(opened.isMailHandled("msg-1001"))
    }

    @Test func handledIDsAreUniqueAndCapped() {
        var vault = Vault.fresh
        vault.markMailHandled("a")
        vault.markMailHandled("b")
        vault.markMailHandled("a")
        #expect(vault.handledMailIDs == ["a", "b"])
        for i in 0..<(Vault.maxHandledMailIDs + 5) { vault.markMailHandled("m\(i)") }
        #expect(vault.handledMailIDs.count == Vault.maxHandledMailIDs)
        #expect(vault.handledMailIDs.first == "m\(Vault.maxHandledMailIDs + 4)")
        #expect(!vault.isMailHandled("a"))
    }
}
