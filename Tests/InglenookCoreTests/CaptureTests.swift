import Foundation
import Testing
@testable import InglenookCore

/// Capture: dated drafts from text you hand over, with every action waiting for your tap.
/// The letters are invented.
@Suite("Capture")
struct CaptureTests {
    var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    /// Thursday 10 December 2026, 10:20 in London.
    var now: Date { ISO8601DateFormatter().date(from: "2026-12-10T10:20:00Z")! }

    func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        london.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static let letter = """
        Oakfield Primary School
        Dear parents and carers,
        Year 4 trip to the Science Museum, Thursday 14 January, coaches leave 08:45
        Return the consent slip by Friday 8 January
        Please bring a packed lunch on 14/01/2027
        Book your slot at https://example.com/slots
        Mrs Patel, Year 4
        """

    func read(_ text: String, people: [String] = ["Ella", "Sam"]) -> [CaptureDraft] {
        CaptureReader.read(text, people: people, now: now, calendar: london)
    }

    // MARK: Rules

    @Test func freshInstallHasCaptureOffAndNoHost() {
        #expect(Vault.fresh.policy.grant(for: .capture) == .off)
        #expect(!Vault.fresh.policy.enabledConnectors.contains(.capture))
        let manifest = ConnectorManifest.manifest(for: .capture)
        #expect(manifest.hosts.isEmpty)
        #expect(!manifest.userSuppliedHost)
        #expect(manifest.status == .ready)

        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .capture)
        #expect(NetworkGuard(policy: policy, brain: .onDevice).allowedHosts.isEmpty)
    }

    @Test(arguments: AccessLevel.allCases, CloudVisibility.allCases)
    func captureOnlyReadsAndBrainsNotOnYourKeySeeAtMostDatedLines(access: AccessLevel, visibility: CloudVisibility) {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: visibility), for: .capture)
        #expect(policy.grant(for: .capture).access <= .read)
        #expect(policy.cloudVisibility(for: .capture, yourKey: false) <= .summary)
        #expect(MCPHandler.visibility(.capture, policy) <= .summary)
        if access == .off {
            #expect(policy.grant(for: .capture).cloudVisibility == .none)
            #expect(policy.cloudVisibility(for: .capture, yourKey: true) == .none)
        }
        #expect(ConnectorManifest.manifest(for: .capture).accessChoices == [.off, .read])
        #expect(ConnectorManifest.manifest(for: .capture).cloudVisibilityChoices == [.none, .summary, .full])
    }

    @Test func captureStartsSharingNothingWithCloudBrains() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .capture)
        #expect(policy.grant(for: .capture).cloudVisibility == .none)
        #expect(MCPHandler.visibility(.capture, policy) == .none)
        let manifest = ConnectorManifest.manifest(for: .capture)
        #expect(manifest.cloudVisibilityChoices.map(manifest.label(for:)) == ["Nothing", "Only lines with a date", "All of it"])
        #expect(!manifest.onlyForYourKey(.summary))
        #expect(manifest.onlyForYourKey(.full))
    }

    /// Everything allowed, every action set to "Allow and tell me", learning without asking wherever
    /// it may, cloud brains allowed to act:
    /// a capture still waits for a tap.
    static var wideOpen: AccessPolicy {
        var policy = AccessPolicy(allowedShortcuts: ["Holiday mode"])
        policy.set(Grant(access: .read), for: .capture)
        for connector in ConnectorID.allCases where connector != .capture {
            var approvals: [String: Approval] = [:]
            for tool in ToolDescriptor.all where tool.connector == connector { approvals[tool.id] = .allowAndTell }
            policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: approvals, cloudMayAct: true), for: connector)
        }
        for source in LearningSource.allCases { policy.learning.set(.learnAndShow, for: source) }
        return policy
    }

    @Test(arguments: ToolDescriptor.all.map(\.id))
    func captureActionsAlwaysWaitForATap(tool: String) {
        // shortcuts.run only opens a listed Shortcut, so it names one that is.
        let action = ProposedAction(tool: tool, arguments: tool == "shortcuts.run" ? ["name": "Holiday mode"] : [:])
        let decision = ActionValidator.decide(action, policy: Self.wideOpen, from: .capture)
        #expect(decision == .needsConfirmation)
        // The same action from Apple's model would run, so it is the capture mark that holds it.
        if ToolDescriptor.descriptor(tool)!.mayRunWithoutAsking {
            #expect(ActionValidator.decide(action, policy: Self.wideOpen, from: .onDeviceBrain) == .runAndTell)
        }
    }

    @Test func draftsFromALetterAreNeverRun() {
        for draft in read(Self.letter) {
            let decision = ActionValidator.decide(draft.action, policy: Self.wideOpen, from: .capture)
            #expect(decision != .run)
            #expect(decision != .runAndTell)
            #expect(decision == .needsConfirmation)
        }
    }

    @Test func aLetterAskingForADeleteStillWaits() {
        let action = ProposedAction(tool: "calendar.delete", arguments: ["eventID": "e1"])
        #expect(ActionValidator.decide(action, policy: Self.wideOpen, from: .capture) == .needsConfirmation)
    }

    @Test func captureOffRefusesEverything() {
        var policy = Self.wideOpen
        policy.set(.off, for: .capture)
        for draft in read(Self.letter) {
            #expect(ActionValidator.decide(draft.action, policy: policy, from: .capture) == .denied("Capture is off"))
        }
    }

    @Test func calendarsStillNeedTheirOwnGrant() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .capture)
        let event = read(Self.letter).first { $0.kind == .event }!
        #expect(ActionValidator.decide(event.action, policy: policy, from: .capture) == .denied("Calendars is not set to allow this"))
    }

    // MARK: Reading

    @Test func readsTheInventedLetter() {
        let drafts = read(Self.letter)
        #expect(drafts.count == 3)

        let trip = drafts[0]
        #expect(trip.kind == .event)
        #expect(trip.title == "Year 4 trip to the Science Museum")
        #expect(trip.start == day(2027, 1, 14, 8, 45))
        #expect(trip.end == day(2027, 1, 14, 9, 45))
        #expect(!trip.weekdayDiffers)
        #expect(!trip.isAllDay)

        let slip = drafts[1]
        #expect(slip.kind == .reminder)
        #expect(slip.title == "Return the consent slip")
        #expect(slip.start == day(2027, 1, 8))
        #expect(slip.isAllDay)

        let lunch = drafts[2]
        #expect(lunch.kind == .reminder)
        #expect(lunch.title == "Please bring a packed lunch")
        #expect(lunch.start == day(2027, 1, 14))
    }

    @Test(arguments: [
        ("Friday 9 January", 2027, 1, 9),
        ("Fri 9th Jan", 2027, 1, 9),
        ("Thursday the 15th of January", 2027, 1, 15),
        ("9 January 2028", 2028, 1, 9),
        ("January 9", 2027, 1, 9),
        ("9/1/2027", 2027, 1, 9),
        ("09.01.27", 2027, 1, 9),
        ("Monday 14 December", 2026, 12, 14),
        ("Saturday 12 December", 2026, 12, 12)
    ])
    func britishDatesResolve(text: String, year: Int, month: Int, dayOfMonth: Int) {
        let drafts = read("Sports day \(text)")
        #expect(drafts.count == 1)
        #expect(drafts.first?.start == day(year, month, dayOfMonth))
        #expect(drafts.first?.title == "Sports day")
    }

    @Test func aWeekdayThatDoesNotFitIsFlaggedNotFollowed() {
        // 9 January 2027 is a Saturday. The date wins, and the sheet says so; it doesn't jump to 2032.
        let draft = read("Return the consent slip by Friday 9 January").first!
        #expect(draft.start == day(2027, 1, 9))
        #expect(draft.weekdayDiffers)
        #expect(read("Disco Saturday 9 January").first?.weekdayDiffers == false)
    }

    @Test func pastDaysThisYearMoveToNextYear() {
        #expect(read("Nativity 3 December").first?.start == day(2027, 12, 3))
        #expect(read("Carol concert 10 December").first?.start == day(2026, 12, 10))
    }

    @Test func impossibleDatesAreIgnored() {
        #expect(read("Party 31 June").isEmpty)
        #expect(read("Party 30/2/2027").isEmpty)
    }

    @Test(arguments: [
        ("Parents evening Tuesday 12 January 6pm", 18, 0),
        ("Parents evening Tuesday 12 January at 5.30pm", 17, 30),
        ("Parents evening Tuesday 12 January 17:30", 17, 30),
        ("Parents evening Tuesday 12 January, 12 noon", 12, 0)
    ])
    func readsTimes(text: String, hour: Int, minute: Int) {
        let draft = read(text).first!
        #expect(draft.start == day(2027, 1, 12, hour, minute))
        #expect(!draft.isAllDay)
        #expect(draft.title == "Parents evening")
    }

    @Test func readsATimeRange() {
        let draft = read("Swimming gala Wednesday 13 January 3.30 to 5pm").first!
        #expect(draft.start == day(2027, 1, 13, 15, 30))
        #expect(draft.end == day(2027, 1, 13, 17, 0))
    }

    @Test func remindersComeFromTheirWords() {
        #expect(read("Deadline for clubs 20 January").first?.kind == .reminder)
        #expect(read("Bring wellies on Monday 11 January").first?.kind == .reminder)
        #expect(read("Forms in by 20 January").first?.kind == .reminder)
        #expect(read("Coffee morning 20 January").first?.kind == .event)
        // "by" only counts just before the date.
        #expect(read("Talk by the head teacher 20 January").first?.kind == .event)
    }

    @Test func findsTheFamilyMember() {
        let draft = read("Dentist for Ella Monday 11 January 4pm").first!
        #expect(draft.person == "Ella")
        #expect(draft.title == "Dentist")
    }

    @Test func aDateOnItsOwnLineTakesTheLineAbove() {
        let drafts = read("Christmas fair\nSaturday 12 December")
        #expect(drafts.count == 1)
        #expect(drafts.first?.title == "Christmas fair")
    }

    @Test func splitsSentences() {
        let text = "The Year 4 trip is on Thursday 15 January. Please return the slip by Friday 9 January."
        let drafts = read(text)
        #expect(drafts.map(\.kind) == [.event, .reminder])
    }

    @Test func linesWithoutDatesGiveNothing() {
        #expect(read("Dear parents,\nThank you for your support.\nMrs Patel").isEmpty)
        #expect(read("Doors open at 3pm").isEmpty)
        #expect(read("Children in Year 2 may bring a toy").isEmpty)
        #expect(read("Ella sat her test and the sun came out").isEmpty)
    }

    @Test func duplicatesAreMerged() {
        let drafts = read("Sports day Friday 9 January\nSports day Friday 9 January\nSPORTS DAY 9/1/2027")
        #expect(drafts.count == 1)
    }

    @Test func atMostTwentyDrafts() {
        let text = (1...28).map { "Club \($0) on \($0) February" }.joined(separator: "\n")
        #expect(read(text).count == CaptureReader.maxDrafts)
        #expect(CaptureReader.maxDrafts == 20)
    }

    @Test func longTextIsCut() {
        let padding = String(repeating: "x", count: CaptureReader.maxCharacters)
        #expect(read(padding + "\nSports day Friday 9 January").isEmpty)
    }

    // MARK: Links and the detector

    @Test func aLinkGoesInTheNotesAndIsNeverFetched() {
        let drafts = read("Book a slot for parents evening 12 January: https://example.com/slots.")
        let draft = drafts.first!
        #expect(draft.link == "https://example.com/slots")
        #expect(draft.title == "Book a slot for parents evening")
        #expect(draft.action.arguments["notes"] == "https://example.com/slots")
        #expect(ConnectorManifest.manifest(for: .capture).hosts.isEmpty)
    }

    @Test func theOnlyLinkInACaptureGoesWithEachEvent() {
        let drafts = read(Self.letter)
        #expect(drafts[0].link == "https://example.com/slots")
        #expect(drafts[1].action.arguments["notes"] == nil)
    }

    @Test func theDetectorFillsInWhatTheReaderDoesNotKnow() {
        let when = day(2026, 12, 15, 17)
        let drafts = CaptureReader.read("Swimming next Tues at 5pm", now: now, calendar: london) { line in
            line.contains("next Tues at 5pm") ? [DetectedDate(text: "next Tues at 5pm", date: when)] : []
        }
        #expect(drafts.first?.start == when)
        #expect(drafts.first?.title == "Swimming")
        #expect(drafts.first?.isAllDay == false)
    }

    @Test func aBareTimeFromTheDetectorIsNotADate() {
        let drafts = CaptureReader.read("Doors open at 3pm", now: now, calendar: london) { _ in
            [DetectedDate(text: "at 3pm", date: self.day(2026, 12, 10, 15))]
        }
        #expect(drafts.isEmpty)
    }

    @Test func actionsCarryWhatCalendarAndRemindersNeed() {
        let drafts = read(Self.letter)
        let event = drafts[0].action
        #expect(event.tool == "calendar.create")
        #expect(event.arguments["title"] == "Year 4 trip to the Science Museum")
        #expect(event.arguments["start"] == "2027-01-14T08:45:00Z")
        #expect(event.arguments["allDay"] == nil)
        let reminder = drafts[1].action
        #expect(reminder.tool == "reminders.create")
        #expect(reminder.arguments["due"] == "2027-01-08T00:00:00Z")
        #expect(reminder.arguments["allDay"] == "true")
    }
}
