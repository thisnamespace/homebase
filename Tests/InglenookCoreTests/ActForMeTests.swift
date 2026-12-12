import Foundation
import Testing
@testable import InglenookCore

/// Roadmap 2.7 and rule 4: Messages, Mail, event invites and Shortcuts. Each only fills in an
/// iOS sheet or opens Shortcuts by name, and always waits for the user's tap.
@Suite("Act for me")
struct ActForMeTests {
    static let outgoingTools = ["messages.draft", "mail.draft", "calendar.invite", "shortcuts.run"]
    static let outgoingSources: [ConnectorID] = [.messages, .mail, .invites, .shortcuts]

    static func action(_ tool: String) -> ProposedAction {
        switch tool {
        case "messages.draft": ProposedAction(tool: tool, arguments: ["to": "Sam", "body": "Swimming moved to 5"])
        case "mail.draft": ProposedAction(tool: tool, arguments: ["to": "coach@example.com", "subject": "Saturday", "body": "See you at 10"])
        case "calendar.invite": ProposedAction(tool: tool, arguments: ["eventID": "e1"])
        default: ProposedAction(tool: tool, arguments: ["name": "Leaving home"])
        }
    }

    /// Every source switched on, each choice set as loosely as the user could.
    static func loosest() -> AccessPolicy {
        var policy = AccessPolicy(allowedShortcuts: ["Leaving home"])
        for id in outgoingSources {
            let approvals = Dictionary(uniqueKeysWithValues: ToolDescriptor.all.filter { $0.connector == id }.map { ($0.id, Approval.allowAndTell) })
            policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: approvals, cloudMayAct: true), for: id)
        }
        return policy
    }

    @Test(arguments: outgoingTools)
    func eachIsAlwaysConfirmedAndLeavesTheDevice(id: String) throws {
        let tool = try #require(ToolDescriptor.descriptor(id))
        #expect(tool.effect == .write)
        #expect(tool.alwaysConfirm)
        #expect(!tool.mayRunWithoutAsking)
        #expect(tool.leavesDeviceTo != nil)
    }

    @Test(arguments: outgoingTools)
    func noneCanBeSetToAllowAndTellMe(id: String) throws {
        let tool = try #require(ToolDescriptor.descriptor(id))
        let grant = Self.loosest().grant(for: tool.connector)
        #expect(grant.approval(for: id) == .ask)
    }

    @Test(arguments: outgoingTools)
    func everyProposerWaitsForATap(id: String) {
        let policy = Self.loosest()
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(Self.action(id), policy: policy, from: proposer) == .needsConfirmation)
        }
    }

    @Test(arguments: outgoingTools)
    func neverRefusesThem(id: String) throws {
        let tool = try #require(ToolDescriptor.descriptor(id))
        var policy = Self.loosest()
        policy.set(Grant(access: .readWrite, approvals: [id: .never]), for: tool.connector)
        #expect(ActionValidator.decide(Self.action(id), policy: policy, from: .onDeviceBrain)
                == .denied("\(ConnectorManifest.manifest(for: tool.connector).name) is set to never allow this"))
    }

    @Test(arguments: outgoingTools)
    func offByDefault(id: String) {
        #expect(ActionValidator.decide(Self.action(id), policy: AccessPolicy(), from: .onDeviceBrain)
                == .denied("\(ConnectorManifest.manifest(for: ToolDescriptor.descriptor(id)!.connector).name) is not set to allow this"))
    }

    @Test(arguments: outgoingSources)
    func manifestsHaveNoHostsAndAreOffByDefault(id: ConnectorID) {
        let manifest = ConnectorManifest.manifest(for: id)
        #expect(manifest.hosts.isEmpty)
        #expect(!manifest.userSuppliedHost)
        #expect(manifest.leavesDeviceThrough != nil)
        #expect(manifest.maxCloudVisibility == CloudVisibility.none)
        #expect(manifest.accessChoices == [.off, .readWrite])
        #expect(Vault.fresh.policy.grant(for: id) == .off)
    }

    @Test func switchingThemOnAllowsNoHost() {
        let guardian = NetworkGuard(policy: Self.loosest(), brain: .onDevice)
        #expect(guardian.allowedHosts.isEmpty)
        for host in ["shortcuts", "example.com", "icloud.com"] {
            #expect(throws: NetworkGuardError.hostNotAllowed(host)) {
                try guardian.check(URL(string: "https://\(host)/")!)
            }
        }
    }

    @Test func onlyActionsThatLeaveTheDeviceHaveADestination() {
        for tool in ToolDescriptor.all where tool.leavesDeviceTo != nil {
            #expect(tool.alwaysConfirm)
        }
        #expect(ToolDescriptor.descriptor("calendar.create")?.leavesDeviceTo == nil)
        #expect(ToolDescriptor.descriptor("messages.draft")?.leavesDeviceTo == "Messages")
        #expect(ToolDescriptor.descriptor("mail.draft")?.leavesDeviceTo == "Mail")
        #expect(ToolDescriptor.descriptor("shortcuts.run")?.leavesDeviceTo == "Shortcuts")
    }

    // MARK: Shortcuts

    @Test func aShortcutNotOnTheListIsRefused() {
        let policy = Self.loosest()
        let unknown = ProposedAction(tool: "shortcuts.run", arguments: ["name": "Delete everything"])
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(unknown, policy: policy, from: proposer)
                    == .denied("Shortcuts may only run the Shortcuts on your list in Settings"))
        }
        let blank = ProposedAction(tool: "shortcuts.run", arguments: [:])
        #expect(ActionValidator.decide(blank, policy: policy, from: .onDeviceBrain) != .needsConfirmation)
    }

    @Test func aShortcutFromAnEmailIsStillRefusedIfNotListed() {
        let action = ProposedAction(tool: "shortcuts.run", arguments: ["name": "Open the garage"], fromMail: true)
        #expect(ActionValidator.decide(action, policy: Self.loosest(), from: .onDeviceBrain)
                == .denied("Shortcuts may only run the Shortcuts on your list in Settings"))
    }

    @Test func theListMatchesNamesWithoutCaseAndKeepsTheUsersSpelling() {
        let policy = AccessPolicy(allowedShortcuts: ["  Leaving home ", "leaving HOME", "", "Bedtime"])
        #expect(policy.allowedShortcuts == ["Leaving home", "Bedtime"])
        #expect(policy.allowedShortcut(named: "LEAVING HOME") == "Leaving home")
        #expect(policy.allowedShortcut(named: "Leaving") == nil)
        #expect(policy.allowedShortcut(named: "") == nil)
    }

    @Test func theListIsSavedAndAnOlderVaultHasNone() throws {
        let saved = try JSONEncoder().encode(Self.loosest())
        let again = try JSONDecoder().decode(AccessPolicy.self, from: saved)
        #expect(again.allowedShortcuts == ["Leaving home"])
        let old = try JSONDecoder().decode(AccessPolicy.self, from: Data(#"{"grants":{}}"#.utf8))
        #expect(old.allowedShortcuts.isEmpty)
    }

    @Test func theShortcutLinkOnlyCarriesTheName() throws {
        let url = try #require(ShortcutLink.url(name: "Mum & Dad's night=out #2"))
        #expect(url.absoluteString == "shortcuts://run-shortcut?name=Mum%20%26%20Dad%27s%20night%3Dout%20%232")
        #expect(ShortcutLink.url(name: "  ") == nil)
    }

    @Test func theBrainIsToldOnlyTheListedShortcuts() {
        let prompt = PromptBuilder.system(policy: Self.loosest(), people: [], now: Date(), timeZone: TimeZone(identifier: "UTC")!)
        #expect(prompt.contains("Shortcuts you may name in shortcuts.run: Leaving home"))
        let off = PromptBuilder.system(policy: AccessPolicy(allowedShortcuts: ["Leaving home"]), people: [],
                                       now: Date(), timeZone: TimeZone(identifier: "UTC")!)
        #expect(!off.contains("Leaving home"))
    }

    // MARK: Drafts

    @Test func aMessageKeepsNumbersAndLeavesNamesToPick() throws {
        let draft = try #require(OutgoingMessage(arguments: ["to": "Sam, +44 7700 900123", "body": " Swimming moved to 5 "]))
        #expect(draft.addresses == ["+44 7700 900123"])
        #expect(draft.namesToPick == ["Sam"])
        #expect(draft.body == "Swimming moved to 5")
        #expect(OutgoingMessage(arguments: ["to": "Sam", "body": "  "]) == nil)
    }

    @Test func anEmailKeepsOnlyAddresses() throws {
        let draft = try #require(OutgoingEmail(arguments: ["to": "coach@example.com; Sam", "subject": "Saturday", "body": ""]))
        #expect(draft.addresses == ["coach@example.com"])
        #expect(OutgoingEmail(arguments: ["to": "coach@example.com"]) == nil)
    }

    @Test func theMailtoLinkCannotBeBentBySubjectOrBody() throws {
        let draft = try #require(OutgoingEmail(arguments: ["to": "coach@example.com", "subject": "Kit & boots", "body": "Line one\nbcc=x@example.com"]))
        let url = try #require(draft.mailtoURL)
        #expect(url.absoluteString == "mailto:coach@example.com?subject=Kit%20%26%20boots&body=Line%20one%0Abcc%3Dx%40example.com")
    }

    @Test func recipientsAreRecognised() {
        #expect(Recipients.isPhoneNumber("+44 7700 900123"))
        #expect(Recipients.isPhoneNumber("(555) 010-0199"))
        #expect(!Recipients.isPhoneNumber("Sam"))
        #expect(!Recipients.isPhoneNumber("12"))
        #expect(Recipients.isEmailAddress("ella@example.com"))
        #expect(!Recipients.isEmailAddress("ella@example"))
        #expect(!Recipients.isEmailAddress("ella smith@example.com"))
        #expect(Recipients.list(["Sam", "Alex", "Jo"]) == "Sam, Alex and Jo")
    }

    // MARK: Invites

    static let utc = TimeZone(identifier: "UTC")!
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }

    static let swimming = FamilyEvent(
        id: "e1", title: "Swimming, lane 3", start: Date(timeIntervalSince1970: 1_799_773_200),
        end: Date(timeIntervalSince1970: 1_799_776_800), calendarID: "c1",
        location: "Leisure centre", notes: "Bring the blue towel", person: "Ella")

    @Test func anInviteCarriesTitleTimesAndPlaceButNoNotes() {
        let ics = InviteFile.ics(for: Self.swimming, uid: "u1@inglenook", now: Date(timeIntervalSince1970: 1_799_700_000), calendar: Self.calendar)
        #expect(ics.hasPrefix("BEGIN:VCALENDAR\r\n"))
        #expect(ics.contains("SUMMARY:Swimming\\, lane 3\r\n"))
        #expect(ics.contains("LOCATION:Leisure centre\r\n"))
        #expect(ics.contains("DTSTART:20270112T170000Z\r\n"))
        #expect(ics.contains("DTEND:20270112T180000Z\r\n"))
        #expect(!ics.contains("towel"))
        #expect(!ics.contains("Ella"))
    }

    @Test func anAllDayInviteEndsTheDayAfter() {
        var event = Self.swimming
        event.isAllDay = true
        event.start = Self.calendar.startOfDay(for: event.start)
        event.end = event.start.addingTimeInterval(86_399)
        let ics = InviteFile.ics(for: event, uid: "u1", now: event.start, calendar: Self.calendar)
        #expect(ics.contains("DTSTART;VALUE=DATE:20270112\r\n"))
        #expect(ics.contains("DTEND;VALUE=DATE:20270113\r\n"))
    }

    @Test func longLinesAreFolded() {
        var event = Self.swimming
        event.title = String(repeating: "Parents evening ", count: 10)
        let ics = InviteFile.ics(for: event, uid: "u1", now: event.start, calendar: Self.calendar)
        for line in ics.components(separatedBy: "\r\n") { #expect(line.utf8.count <= 75) }
        #expect(InviteFile.fileName(for: Self.swimming) == "Swimming, lane 3.ics")
    }

    // MARK: Sentences

    @Test func theCardSaysAPlainSentence() {
        #expect(OutboundSentence.describe(Self.action("messages.draft")) == "Message Sam: Swimming moved to 5")
        #expect(OutboundSentence.describe(Self.action("mail.draft")) == "Email coach@example.com: Saturday")
        #expect(OutboundSentence.describe(Self.action("shortcuts.run")) == "Run the Shortcut \u{201C}Leaving home\u{201D}")
        #expect(OutboundSentence.describe(Self.action("calendar.invite"), event: Self.swimming, timeZone: Self.utc)
                == "Share the invite for Swimming, lane 3, Tue 12 Jan at 17:00")
        #expect(OutboundSentence.describe(Self.action("calendar.invite")) == "Share an event invite")
        #expect(OutboundSentence.describe(ProposedAction(tool: "calendar.create", arguments: [:])) == nil)
    }
}
