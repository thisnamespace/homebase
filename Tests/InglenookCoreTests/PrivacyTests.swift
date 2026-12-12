import Foundation
import Testing
@testable import InglenookCore

/// The tests behind the public claim: with every connector off and the on-device brain,
/// Inglenook allows no network host at all.
@Suite("Network guard")
struct NetworkGuardTests {
    @Test func freshInstallAllowsNoHosts() throws {
        let guardian = Vault.fresh.networkGuard
        #expect(guardian.allowedHosts.isEmpty)
        for host in ["api.anthropic.com", "api.openai.com", "generativelanguage.googleapis.com", "gmail.googleapis.com", "example.com"] {
            #expect(throws: NetworkGuardError.hostNotAllowed(host)) {
                try guardian.check(URL(string: "https://\(host)/")!)
            }
        }
    }

    @Test(arguments: ConnectorID.allCases)
    func eachConnectorAloneAllowsOnlyItsOwnHosts(id: ConnectorID) {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: id)
        let guardian = NetworkGuard(policy: policy, brain: .onDevice, homeAssistantHost: "homeassistant.local:8123")
        var expected = Set(ConnectorManifest.manifest(for: id).hosts)
        if id == .homeAssistant { expected.insert("homeassistant.local") }
        #expect(guardian.allowedHosts == expected)
    }

    @Test func localConnectorsNeverUseTheNetwork() {
        var policy = AccessPolicy()
        for id in [ConnectorID.calendar, .reminders, .memory, .photos, .family] {
            policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: id)
        }
        #expect(NetworkGuard(policy: policy, brain: .onDevice).allowedHosts.isEmpty)
    }

    @Test(arguments: BrainKind.allCases)
    func eachBrainAddsOnlyItsOwnHost(kind: BrainKind) {
        let brain = BrainSettings(kind: kind, ollamaHost: "192.168.1.20:11434")
        let hosts = NetworkGuard(policy: AccessPolicy(), brain: brain).allowedHosts
        switch kind {
        case .onDevice: #expect(hosts.isEmpty)
        case .privateCloud: #expect(hosts.isEmpty)
        case .claude: #expect(hosts == ["api.anthropic.com"])
        case .openAI: #expect(hosts == ["api.openai.com"])
        case .gemini: #expect(hosts == ["generativelanguage.googleapis.com"])
        case .ollama: #expect(hosts == ["192.168.1.20"])
        }
    }

    @Test func homeAssistantHostCountsOnlyWhileItIsOn() {
        let off = NetworkGuard(policy: AccessPolicy(), brain: .onDevice, homeAssistantHost: "homeassistant.local")
        #expect(off.allowedHosts.isEmpty)
    }

    @Test func everyConnectorHasAManifest() {
        #expect(Set(ConnectorManifest.all.map(\.id)) == Set(ConnectorID.allCases))
    }
}

@Suite("Access and actions")
struct AccessTests {
    @Test func switchingOffAlsoHidesFromCloudBrains() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .off, cloudVisibility: .full), for: .calendar)
        #expect(policy.grant(for: .calendar).cloudVisibility == CloudVisibility.none)
    }

    @Test func unknownConnectorIsOff() {
        #expect(AccessPolicy().grant(for: .gmail) == .off)
    }

    @Test func actionsFollowTheGrant() {
        let create = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming"])
        var policy = AccessPolicy()
        #expect(ActionValidator.decide(create, policy: policy, from: .onDeviceBrain) == .denied("Calendars is not set to allow this"))

        policy.set(Grant(access: .read), for: .calendar)
        #expect(ActionValidator.decide(create, policy: policy, from: .onDeviceBrain) == .denied("Calendars is not set to allow this"))

        policy.set(Grant(access: .readWrite), for: .calendar)
        #expect(ActionValidator.decide(create, policy: policy, from: .onDeviceBrain) == .needsConfirmation)

        policy.set(Grant(access: .readWrite, approvals: ["calendar.create": .allowAndTell]), for: .calendar)
        #expect(ActionValidator.decide(create, policy: policy, from: .onDeviceBrain) == .runAndTell)
    }

    @Test func unknownActionsAreRefused() {
        var policy = AccessPolicy()
        for id in ConnectorID.allCases { policy.set(Grant(access: .readWrite), for: id) }
        let action = ProposedAction(tool: "shell.run", arguments: [:])
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .denied("Unknown action shell.run"))
    }

    @Test func brainIsOnlyToldAboutAllowedActions() {
        var policy = AccessPolicy()
        let none = PromptBuilder.system(policy: policy, people: [], now: Date(), timeZone: TimeZone(identifier: "UTC")!)
        #expect(none.contains("You may not take any actions"))
        #expect(!none.contains("calendar.create"))

        policy.set(Grant(access: .readWrite), for: .reminders)
        let some = PromptBuilder.system(policy: policy, people: ["Ella"], now: Date(), timeZone: TimeZone(identifier: "UTC")!)
        #expect(some.contains("reminders.create"))
        #expect(!some.contains("calendar.create"))
    }
}

@Suite("Context gate")
struct ContextGateTests {
    let items = [
        ContextItem(id: "e1", source: .calendar, title: "Swimming", when: "Tue 17:00", detail: "for Ella; Leisure centre"),
        ContextItem(id: "r1", source: .reminders, title: "Pay school trip"),
        ContextItem(id: "m1", source: .memory, title: "Dad drives on Tuesdays")
    ]

    func policy(calendar: CloudVisibility, reminders: AccessLevel = .read, memory: CloudVisibility = .none) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: calendar), for: .calendar)
        policy.set(Grant(access: reminders, cloudVisibility: .full), for: .reminders)
        policy.set(Grant(access: .read, cloudVisibility: memory), for: .memory)
        return policy
    }

    @Test func onDeviceBrainSeesEverythingInglenookCanRead() {
        let seen = ContextGate.filter(items, policy: policy(calendar: .none), brain: .onDevice)
        #expect(seen == items)
    }

    @Test func cloudBrainSeesNothingMarkedNothing() {
        let seen = ContextGate.filter(items, policy: policy(calendar: .none), brain: .claude)
        #expect(seen.map(\.id) == ["r1"])
    }

    @Test func summaryDropsTheDetail() throws {
        let seen = ContextGate.filter(items, policy: policy(calendar: .summary), brain: .gemini)
        let event = try #require(seen.first { $0.id == "e1" })
        #expect(event.title == "Swimming")
        #expect(event.when == "Tue 17:00")
        #expect(event.detail == nil)
    }

    @Test func sourcesSwitchedOffAreDroppedForEveryBrain() {
        for brain in BrainKind.allCases {
            let seen = ContextGate.filter(items, policy: policy(calendar: .full, reminders: .off), brain: brain)
            #expect(!seen.contains { $0.source == .reminders })
        }
    }
}

@Suite("Encrypted vault")
struct VaultTests {
    @Test func roundTrips() throws {
        var vault = Vault.fresh
        vault.memory.append(MemoryItem(text: "Ella has swimming on Tuesdays", origin: .user))
        vault.personTags["cal-1"] = "Ella"
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .summary), for: .calendar)
        let key = VaultCrypto.newKey()
        let sealed = try VaultCrypto.seal(vault, key: key)
        let opened = try VaultCrypto.open(sealed, key: key)
        #expect(opened == vault)
    }

    @Test func sealedBytesDoNotContainThePlainText() throws {
        var vault = Vault.fresh
        vault.memory.append(MemoryItem(text: "secret-marker-7731", origin: .user))
        let sealed = try VaultCrypto.seal(vault, key: VaultCrypto.newKey())
        #expect(sealed.range(of: Data("secret-marker-7731".utf8)) == nil)
    }

    @Test func wrongKeyCannotOpen() throws {
        let sealed = try VaultCrypto.seal(.fresh, key: VaultCrypto.newKey())
        #expect(throws: VaultError.cannotOpen) {
            try VaultCrypto.open(sealed, key: VaultCrypto.newKey())
        }
    }

    @Test func olderVaultsStillOpen() throws {
        // A vault saved by 0.1.0, before localConnectorEnabled existed.
        let old = #"{"version":1,"policy":{"grants":{}},"brain":{"kind":"onDevice","model":"system","ollamaHost":""},"homeAssistantHost":"","personTags":{"c1":"Ella"},"skills":[],"memory":[],"ledger":[]}"#
        let vault = try JSONDecoder().decode(Vault.self, from: Data(old.utf8))
        #expect(vault.personTags == ["c1": "Ella"])
        #expect(vault.localConnectorEnabled == false)
        #expect(vault.briefing == .off)
    }

    @Test func ledgerKeepsTheNewest500() {
        var vault = Vault.fresh
        for i in 0..<510 {
            vault.record(EgressRecord(host: "api.anthropic.com", purpose: "q\(i)", sources: [], bytesSent: i))
        }
        #expect(vault.ledger.count == 500)
        #expect(vault.ledger.first?.purpose == "q509")
    }
}
