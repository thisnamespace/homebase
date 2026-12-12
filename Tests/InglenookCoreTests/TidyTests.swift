import Foundation
import Testing
@testable import InglenookCore

/// Calendar and reminder clean-up, over invented calendars, events and reminders.
@Suite("Tidy calendars and reminders")
struct TidyTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    static let now = utc.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 9))!

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    static let family = TidyCalendar(id: "family", title: "Family", accountID: "icloud", accountTitle: "iCloud")
    static let ella = TidyCalendar(id: "ella", title: "Ella", accountID: "icloud", accountTitle: "iCloud")
    static let work = TidyCalendar(id: "work", title: "Work", accountID: "google", accountTitle: "Google")
    static let shared = TidyCalendar(id: "club", title: "Swim club", accountID: "icloud", accountTitle: "iCloud",
                                     allowsChanges: false)
    static let holidays = TidyCalendar(id: "holidays", title: "Holidays", accountID: "subs", accountTitle: "Subscribed",
                                       allowsChanges: false, isSubscribed: true)
    static let birthdays = TidyCalendar(id: "birthdays", title: "Birthdays", accountID: "other", accountTitle: "Other",
                                        allowsChanges: false, isImmutable: true, isBirthday: true)
    static let calendars = [family, ella, work, shared, holidays, birthdays]

    static func event(_ id: String, _ title: String, on calendar: TidyCalendar, start: Date = at(2027, 3, 13),
                      hours: Double = 1, recurring: Bool = false) -> TidyEvent {
        TidyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(hours * 3600),
                  calendarID: calendar.id, isRecurring: recurring)
    }

    // MARK: Duplicate events

    @Test func titlesMatchWhateverTheCaseAccentsAndSpacing() {
        #expect(DuplicateEvents.normalise("  Swimming  – Ella!") == "swimming ella")
        #expect(DuplicateEvents.normalise("Café with Sam") == DuplicateEvents.normalise("cafe with sam"))
        #expect(DuplicateEvents.normalise("Swimming") != DuplicateEvents.normalise("Swimming lesson"))
    }

    @Test func findsTheSameEventTwiceAndKeepsOne() throws {
        let events = [
            Self.event("e1", "Swimming", on: Self.family),
            Self.event("e2", "swimming ", on: Self.ella),
            Self.event("e3", "Dentist", on: Self.family)
        ]
        let found = DuplicateEvents.find(events, calendars: Self.calendars)
        let set = try #require(found.first)
        #expect(found.count == 1)
        #expect(set.kept.id == "e2")
        #expect(set.extras.map(\.id) == ["e1"])
    }

    @Test func differentTimesAreNotDuplicates() {
        let events = [
            Self.event("e1", "Swimming", on: Self.family),
            Self.event("e2", "Swimming", on: Self.family, start: Self.at(2027, 3, 13, 10)),
            Self.event("e3", "Swimming", on: Self.family, hours: 2)
        ]
        #expect(DuplicateEvents.find(events, calendars: Self.calendars).isEmpty)
    }

    @Test func allDayAndTimedEventsDoNotMatch() {
        let start = Self.at(2027, 3, 13, 0)
        let events = [
            TidyEvent(id: "e1", title: "Inset day", start: start, end: start.addingTimeInterval(86_400), isAllDay: true, calendarID: "family"),
            TidyEvent(id: "e2", title: "Inset day", start: start, end: start.addingTimeInterval(86_400), calendarID: "ella")
        ]
        #expect(DuplicateEvents.find(events, calendars: Self.calendars).isEmpty)
    }

    @Test func onlyWritableCopiesAreOfferedAndOneIsAlwaysKept() {
        let events = [
            Self.event("e1", "Gala", on: Self.family),
            Self.event("e2", "Gala", on: Self.shared),
            Self.event("e3", "Gala", on: Self.holidays),
            Self.event("e4", "Gala", on: Self.birthdays)
        ]
        // One writable copy and three that Inglenook may not change: nothing to offer.
        #expect(DuplicateEvents.find(events, calendars: Self.calendars).isEmpty)

        let more = events + [Self.event("e5", "Gala", on: Self.work)]
        let found = DuplicateEvents.find(more, calendars: Self.calendars)
        #expect(found.count == 1)
        #expect(found.flatMap(\.extras).allSatisfy { ["family", "work"].contains($0.calendarID) })
        #expect(found.first?.extras.count == 1)
    }

    @Test func recurringEventsAreLeftAlone() {
        let events = [
            Self.event("e1", "Piano", on: Self.family, recurring: true),
            Self.event("e2", "Piano", on: Self.ella, recurring: true)
        ]
        #expect(DuplicateEvents.find(events, calendars: Self.calendars).isEmpty)
    }

    @Test func threeCopiesOfferTwo() {
        let events = (1...3).map { Self.event("e\($0)", "Parents' evening", on: Self.family) }
        let found = DuplicateEvents.find(events, calendars: Self.calendars)
        #expect(found.first?.kept.id == "e1")
        #expect(found.first?.extras.map(\.id) == ["e2", "e3"])
    }

    // MARK: Stale calendars

    @Test func aCalendarWithNothingAYearEitherSideIsStale() {
        let calendars = Self.calendars + [TidyCalendar(id: "old", title: "Old club", accountID: "icloud", accountTitle: "iCloud")]
        let events = [
            Self.event("e1", "Swimming", on: Self.family),
            Self.event("e2", "Match", on: Self.ella, start: Self.at(2026, 4, 1)),
            Self.event("e3", "Conference", on: Self.work, start: Self.at(2028, 2, 1)),
            Self.event("e4", "Bank holiday", on: Self.holidays, start: Self.at(2027, 5, 3))
        ]
        let stale = StaleCalendars.find(calendars, events: events, defaultCalendarID: nil, now: Self.now, calendar: Self.utc)
        #expect(stale.map(\.id) == ["old"])
    }

    @Test func eventsOutsideTheWindowDoNotCount() {
        let calendars = [Self.family, Self.ella]
        let events = [Self.event("e1", "Sports day", on: Self.ella, start: Self.at(2025, 6, 1))]
        let stale = StaleCalendars.find(calendars, events: events, defaultCalendarID: nil, now: Self.now, calendar: Self.utc)
        #expect(Set(stale.map(\.id)) == ["family", "ella"])
    }

    @Test func neverTheDefaultTheLastInAnAccountBirthdaysOrReadOnly() {
        let stale = StaleCalendars.find(Self.calendars, events: [], defaultCalendarID: "family", now: Self.now, calendar: Self.utc)
        // Family is the default; Work is Google's only calendar; the swim club is read only; birthdays never.
        #expect(Set(stale.map(\.id)) == ["ella", "holidays"])
    }

    @Test func anEmptySubscribedCalendarIsOffered() {
        let stale = StaleCalendars.find([Self.holidays], events: [], defaultCalendarID: nil, now: Self.now, calendar: Self.utc)
        #expect(stale.map(\.id) == ["holidays"])
        #expect(stale.first?.isSubscribed == true)
    }

    // MARK: Reminders

    static let chores = TidyCalendar(id: "chores", title: "Chores", accountID: "icloud", accountTitle: "iCloud")
    static let shopping = TidyCalendar(id: "shopping", title: "Shopping", accountID: "icloud", accountTitle: "iCloud")
    static let packing = TidyCalendar(id: "packing", title: "Packing", accountID: "icloud", accountTitle: "iCloud")
    static let readOnlyList = TidyCalendar(id: "school", title: "School", accountID: "exchange", accountTitle: "Exchange",
                                           allowsChanges: false)
    static let lists = [chores, shopping, packing, readOnlyList]

    @Test func completedMoreThanAYearAgo() {
        let reminders = [
            TidyReminder(id: "r1", title: "Bins", listID: "chores", isCompleted: true, completed: Self.at(2025, 12, 1)),
            TidyReminder(id: "r2", title: "Milk", listID: "shopping", isCompleted: true, completed: Self.at(2026, 6, 1)),
            TidyReminder(id: "r3", title: "Passports", listID: "packing"),
            TidyReminder(id: "r4", title: "Water plants", listID: "chores", isCompleted: true, completed: Self.at(2025, 1, 1),
                         isRecurring: true),
            TidyReminder(id: "r5", title: "Permission slip", listID: "school", isCompleted: true, completed: Self.at(2024, 9, 1)),
            TidyReminder(id: "r6", title: "No date", listID: "chores", isCompleted: true, completed: nil)
        ]
        let old = OldCompletedReminders.find(reminders, lists: Self.lists, now: Self.now, calendar: Self.utc)
        #expect(old.map(\.id) == ["r1"])
    }

    @Test func emptyListsAreThoseWithNothingInThem() {
        let reminders = [
            TidyReminder(id: "r1", title: "Bins", listID: "chores"),
            TidyReminder(id: "r2", title: "Milk", listID: "shopping", isCompleted: true, completed: Self.at(2023, 1, 1))
        ]
        let empty = EmptyLists.find(Self.lists, reminders: reminders, defaultListID: nil)
        // Shopping has a ticked-off reminder, so it isn't empty; School is read only.
        #expect(empty.map(\.id) == ["packing"])
        #expect(EmptyLists.find(Self.lists, reminders: reminders, defaultListID: "packing").isEmpty)
    }

    @Test func theLastListInAnAccountStays() {
        let only = TidyCalendar(id: "home", title: "Home", accountID: "local", accountTitle: "On My iPhone")
        #expect(EmptyLists.find([only], reminders: [], defaultListID: nil).isEmpty)
    }

    // MARK: Checking deletes

    @Test func eventDeletesSkipReadOnlySubscribedAndRecurring() {
        let events = [
            Self.event("e1", "Swimming", on: Self.family),
            Self.event("e2", "Gala", on: Self.shared),
            Self.event("e3", "Bank holiday", on: Self.holidays),
            Self.event("e4", "Piano", on: Self.family, recurring: true),
            Self.event("e5", "Sam's birthday", on: Self.birthdays)
        ]
        let checked = TidyRules.checkEventDelete(["e1", "e2", "e3", "e4", "e5", "e1", "gone"], events: events,
                                                 calendars: Self.calendars)
        #expect(checked.allowed == ["e1"])
        #expect(checked.heldBack == 5)
    }

    @Test func reminderDeletesSkipReadOnlyListsAndRepeats() {
        let reminders = [
            TidyReminder(id: "r1", title: "Bins", listID: "chores"),
            TidyReminder(id: "r2", title: "Slip", listID: "school"),
            TidyReminder(id: "r3", title: "Plants", listID: "chores", isRecurring: true)
        ]
        let checked = TidyRules.checkReminderDelete(["r1", "r2", "r3"], reminders: reminders, lists: Self.lists)
        #expect(checked.allowed == ["r1"])
        #expect(checked.heldBack == 2)
    }

    @Test func onlyOfferedCalendarsMayBeRemoved() {
        let checked = TidyRules.checkRemoval(["ella", "family", "work"], offered: [Self.ella])
        #expect(checked.allowed == ["ella"])
        #expect(checked.heldBack == 2)
    }

    @Test func findingsCountWhatIsThere() {
        let library = TidyLibrary(
            calendars: Self.calendars,
            events: [Self.event("e1", "Swimming", on: Self.family), Self.event("e2", "Swimming", on: Self.ella)],
            lists: Self.lists,
            reminders: [TidyReminder(id: "r1", title: "Bins", listID: "chores", isCompleted: true, completed: Self.at(2025, 1, 1))],
            defaultCalendarID: "family", defaultListID: "chores")
        let found = TidyRules.findings(in: library, now: Self.now, calendar: Self.utc)
        #expect(found.counts == TidyCounts(events: 2, calendars: 6, completedReminders: 1, lists: 4))
        #expect(found.duplicateExtras.count == 1)
        #expect(found.oldReminders.map(\.id) == ["r1"])
        #expect(found.emptyLists.map(\.id) == ["packing", "shopping"])
        #expect(found.staleCalendars.map(\.id) == ["holidays"])
        #expect(!found.isEmpty)
    }

    @Test func idsSplitAsTheBrainSendsThem() {
        #expect(TidyRules.ids(" e1, e2,,e3 ") == ["e1", "e2", "e3"])
        #expect(TidyRules.ids(nil).isEmpty)
    }

    // MARK: Deletes always wait (rule 4)

    static let tidyTools = ["calendar.deleteMany", "calendar.deleteCalendars", "reminders.deleteMany", "reminders.deleteLists"]

    @Test(arguments: tidyTools)
    func tidyToolsAreDeclaredAsDeletes(id: String) throws {
        let tool = try #require(ToolDescriptor.descriptor(id))
        #expect(tool.effect == .write)
        #expect(tool.alwaysConfirm)
        #expect(!tool.mayRunWithoutAsking)
    }

    @Test(arguments: tidyTools)
    func everyProposerWaitsForATap(id: String) throws {
        let tool = try #require(ToolDescriptor.descriptor(id))
        for confirmWrites in [true, false] {
            var policy = AccessPolicy()
            policy.set(Grant(access: .readWrite, cloudVisibility: .full,
                             approvals: confirmWrites ? [:] : [id: .allowAndTell], cloudMayAct: true),
                       for: tool.connector)
            let action = ProposedAction(tool: id, arguments: [:])
            for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
                #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
            }
        }
    }

    @Test(arguments: tidyTools)
    func deletesNeedReadAndWrite(id: String) throws {
        let tool = try #require(ToolDescriptor.descriptor(id))
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: tool.connector)
        let action = ProposedAction(tool: id, arguments: [:])
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("\(id) ran with read-only access")
            return
        }
    }
}
