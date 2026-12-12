import Foundation
import Testing
@testable import InglenookCore

@Suite("To do")
struct ToDoTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func reminder(_ id: String, _ title: String, due: String? = nil, timed: Bool = false, person: String? = nil,
                  repeats: ReminderRepeat = .never, done: String? = nil) -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: due.map(date), dueHasTime: timed, listID: person ?? "home",
                       person: person, repeats: repeats, isDone: done != nil, completed: done.map(date))
    }

    // Wednesday 9 December 2026, 10:00. Invented family.
    var now: Date { date("2026-12-09T10:00:00Z") }

    var reminders: [FamilyReminder] {
        [
            reminder("a", "Feed the cat", due: "2026-12-09T00:00:00Z", person: "Ella", repeats: .daily),
            reminder("b", "Book the dentist", due: "2026-12-07T00:00:00Z", person: "Sam"),
            reminder("c", "Ring school", due: "2026-12-09T09:00:00Z", timed: true, person: "Sam"),
            reminder("d", "Collect parcel", due: "2026-12-09T17:00:00Z", timed: true),
            reminder("e", "Bins out", due: "2026-12-15T00:00:00Z", repeats: .weekly),
            reminder("f", "Renew passport", due: "2027-02-01T00:00:00Z", person: "Sam"),
            reminder("g", "Buy stamps"),
            reminder("h", "Water plants", due: "2026-12-09T00:00:00Z", person: "Ella", done: "2026-12-09T08:30:00Z"),
            reminder("i", "Old job", due: "2026-12-01T00:00:00Z", done: "2026-12-01T12:00:00Z")
        ]
    }

    func titles(_ board: ToDoBoard, _ kind: ToDoBoard.Kind) -> [String] {
        board.items(kind).map(\.title)
    }

    @Test func remindersFallIntoSectionsByDueDate() {
        let board = ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: utc)
        #expect(board.sections.map(\.kind) == [.overdue, .today, .week, .later, .undated, .done])
        // A day with no time is late once the day is over; a time is late once it has passed.
        #expect(titles(board, .overdue) == ["Book the dentist", "Ring school"])
        #expect(titles(board, .today) == ["Feed the cat", "Collect parcel"])
        #expect(titles(board, .week) == ["Bins out"])
        #expect(titles(board, .later) == ["Renew passport"])
        #expect(titles(board, .undated) == ["Buy stamps"])
        #expect(board.openCount == 7)
        #expect(board.overdueCount == 2)
    }

    @Test func onlyThingsTickedOffTodayAreShownAsDone() {
        let board = ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: utc)
        #expect(titles(board, .done) == ["Water plants"])
    }

    @Test func emptySectionsAreLeftOut() {
        let board = ToDoBoardBuilder.build(now: now, reminders: [reminder("g", "Buy stamps")], calendar: utc)
        #expect(board.sections.map(\.kind) == [.undated])
        #expect(ToDoBoardBuilder.build(now: now, reminders: [], calendar: utc).sections.isEmpty)
    }

    @Test func aPersonSeesOnlyTheirOwn() {
        let sam = ToDoBoardBuilder.build(now: now, reminders: reminders, person: "sam", calendar: utc)
        #expect(sam.sections.flatMap(\.items).map(\.title) == ["Book the dentist", "Ring school", "Renew passport"])

        let untagged = ToDoBoardBuilder.build(now: now, reminders: reminders, person: ToDoBoardBuilder.everyone, calendar: utc)
        #expect(untagged.sections.flatMap(\.items).map(\.title) == ["Collect parcel", "Bins out", "Buy stamps"])
    }

    @Test func theSevenDayWindowEndsAWeekFromToday() {
        let edge = [
            reminder("x", "In seven days", due: "2026-12-16T00:00:00Z"),
            reminder("y", "In eight days", due: "2026-12-17T00:00:00Z")
        ]
        let board = ToDoBoardBuilder.build(now: now, reminders: edge, calendar: utc)
        #expect(titles(board, .week) == ["In seven days"])
        #expect(titles(board, .later) == ["In eight days"])
    }

    @Test func dueLabelsReadLikeAPersonWouldSayThem() {
        func label(_ due: String, timed: Bool = false) -> String? {
            ToDoBoardBuilder.dueLabel(for: reminder("z", "Z", due: due, timed: timed), now: now, calendar: utc)
        }
        #expect(label("2026-12-09T00:00:00Z") == "Today")
        #expect(label("2026-12-09T17:00:00Z", timed: true) == "Today 17:00")
        #expect(label("2026-12-10T00:00:00Z") == "Tomorrow")
        #expect(label("2026-12-08T00:00:00Z") == "Yesterday")
        #expect(label("2026-12-11T08:15:00Z", timed: true) == "Fri 11 Dec 08:15")
        #expect(label("2027-02-01T00:00:00Z") == "Mon 1 Feb 2027")
        #expect(ToDoBoardBuilder.dueLabel(for: reminder("g", "Buy stamps"), now: now, calendar: utc) == nil)
    }

    @Test func filtersAreOfferedOnlyWhenThereIsAChoice() {
        #expect(ToDoBoardBuilder.filters(people: ["Ella", "Sam", "Jo"], reminders: reminders) == ["Ella", "Sam", "Everyone"])
        let onlySam = reminders.filter { $0.person == "Sam" }
        #expect(ToDoBoardBuilder.filters(people: ["Ella", "Sam"], reminders: onlySam).isEmpty)
    }

    @Test func aDraftNeedsATitleAndRepeatsNeedADate() {
        #expect(ReminderDraft(title: "  \n ").problems == ["Give it a title."])
        #expect(ReminderDraft(title: "Bins out", repeats: .weekly).problems == ["Something that repeats needs a first date."])
        #expect(ReminderDraft(title: "Bins out", due: now, repeats: .weekly).problems.isEmpty)
        #expect(ReminderDraft(title: " Feed\nthe cat ").cleanTitle == "Feed the cat")
        #expect(ReminderDraft(title: String(repeating: "x", count: 300)).cleanTitle.count == ReminderDraft.maxTitleLength)
    }

    @Test func aChoreIsAReminderThatRepeats() {
        #expect(reminder("a", "Feed the cat", repeats: .daily).isChore)
        #expect(!reminder("g", "Buy stamps").isChore)
        #expect(ReminderRepeat.choices.map(\.label) == ["Never", "Every day", "Every week", "Every 2 weeks", "Every month", "Every year"])
    }
}
