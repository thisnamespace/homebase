import Foundation
import Testing
@testable import InglenookCore

@Suite("Widget board")
struct WidgetBoardTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func event(_ id: String, _ title: String, _ start: String, _ end: String, person: String? = nil, allDay: Bool = false,
               calendar: String = "c") -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: date(start), end: date(end), isAllDay: allDay, calendarID: calendar, person: person)
    }

    // Invented family: Tuesday 8 December has a clash, Wednesday has two events.
    var events: [FamilyEvent] {
        [
            event("a", "Swimming", "2026-12-08T17:00:00Z", "2026-12-08T18:00:00Z", person: "Ella", calendar: "ella"),
            event("b", "Piano", "2026-12-08T17:30:00Z", "2026-12-08T18:30:00Z", person: "Ella", calendar: "ella"),
            event("c", "Dentist", "2026-12-08T09:05:00Z", "2026-12-08T09:35:00Z", person: "Sam", calendar: "sam"),
            event("d", "Bin day", "2026-12-08T00:00:00Z", "2026-12-08T23:59:59Z", allDay: true),
            event("e", "Football", "2026-12-09T10:00:00Z", "2026-12-09T11:00:00Z", person: "Sam", calendar: "sam"),
            event("f", "Grandad's birthday", "2026-12-09T00:00:00Z", "2026-12-09T23:59:59Z", allDay: true)
        ]
    }

    func make(at time: String, level: BriefingLevel = .details, events custom: [FamilyEvent]? = nil) throws -> WidgetBoard {
        try #require(WidgetBoardBuilder.build(now: date(time), events: custom ?? events, level: level, calendar: utc))
    }

    @Test func offGivesNoBoard() {
        #expect(WidgetBoardBuilder.build(now: date("2026-12-08T06:00:00Z"), events: events, level: .off, calendar: utc) == nil)
    }

    @Test func morningListsTheRestOfTodayWithAllDayOnTheLeft() throws {
        let board = try make(at: "2026-12-08T06:00:00Z")
        #expect(board.weekday == "Tuesday")
        #expect(board.dayNumber == "8")
        #expect(!board.showsTomorrow)
        #expect(board.eventCount == 4)
        #expect(board.allDay.map(\.title) == ["Bin day"])
        #expect(board.listed.map(\.title) == ["Dentist", "Swimming", "Piano"])
        #expect(board.listed.map(\.time) == ["09:05 – 09:35", "17:00 – 18:00", "17:30 – 18:30"])
        #expect(board.listed.map(\.person) == ["Sam", "Ella", "Ella"])
        #expect(board.listed.map(\.calendarID) == ["sam", "ella", "ella"])
        #expect(board.nextNote == "Next at 09:05")
        #expect(board.emptyNote == nil)
    }

    @Test func clashingEventsAreFlagged() throws {
        let board = try make(at: "2026-12-08T06:00:00Z")
        #expect(board.clashCount == 1)
        #expect(board.listed.map(\.clashes) == [false, true, true])
    }

    @Test func finishedEventsDropOff() throws {
        let board = try make(at: "2026-12-08T12:00:00Z")
        #expect(board.listed.map(\.title) == ["Swimming", "Piano"])
        #expect(board.eventCount == 4)
        #expect(board.nextNote == "Next at 17:00")
    }

    @Test func anEventInProgressSaysWhenItEnds() throws {
        let board = try make(at: "2026-12-08T17:10:00Z")
        #expect(board.listed.map(\.title) == ["Swimming", "Piano"])
        #expect(board.nextNote == "Now until 18:00")
    }

    @Test func onceTodayIsOverItShowsTomorrow() throws {
        let board = try make(at: "2026-12-08T20:00:00Z")
        #expect(board.showsTomorrow)
        #expect(board.weekday == "Tuesday")
        #expect(board.eventCount == 2)
        // The left side still shows today's all-day events.
        #expect(board.allDay.map(\.title) == ["Bin day"])
        #expect(board.listed.map(\.title) == ["Grandad's birthday", "Football"])
        #expect(board.listed.map(\.time) == ["All day", "10:00 – 11:00"])
        #expect(board.nextNote == "First at 10:00")
        #expect(board.clashCount == 0)
    }

    @Test func withNothingTomorrowItSaysTodayIsDone() throws {
        let onlyToday = events.filter { $0.id != "e" && $0.id != "f" }
        let board = try make(at: "2026-12-08T20:00:00Z", events: onlyToday)
        #expect(!board.showsTomorrow)
        #expect(board.listed.isEmpty)
        #expect(board.emptyNote == "No more events today")
        #expect(board.nextNote == nil)
    }

    @Test func emptyNotesTellTheThreeCasesApart() throws {
        let nothing = try make(at: "2026-12-12T06:00:00Z")
        #expect(nothing.emptyNote == "Nothing on today")
        #expect(nothing.eventCount == 0)

        let binDay = [event("d", "Bin day", "2026-12-08T00:00:00Z", "2026-12-08T23:59:59Z", allDay: true)]
        let onlyAllDay = try make(at: "2026-12-08T06:00:00Z", events: binDay)
        #expect(onlyAllDay.emptyNote == "Nothing else today")
        #expect(onlyAllDay.allDay.map(\.title) == ["Bin day"])
    }

    @Test func summaryHasCountsButNoTitlesOrNames() throws {
        let board = try make(at: "2026-12-08T06:00:00Z", level: .summary)
        #expect(board.eventCount == 4)
        #expect(board.clashCount == 1)
        #expect(board.nextNote == "Next at 09:05")
        #expect(board.allDay.isEmpty)
        #expect(board.listed.isEmpty)
        #expect(board.more == 0)
        let everything = String(describing: board)
        for secret in ["Swimming", "Piano", "Dentist", "Bin day", "Ella", "Sam", "ella", "sam"] {
            #expect(!everything.contains(secret))
        }
    }

    @Test func eventsThatCrossMidnightSayUntilOrFrom() throws {
        let night = [
            event("n", "Night shift", "2026-12-07T22:00:00Z", "2026-12-08T06:00:00Z", person: "Sam"),
            event("p", "Party", "2026-12-08T21:00:00Z", "2026-12-09T01:00:00Z", person: "Ella"),
            event("w", "Camping", "2026-12-07T10:00:00Z", "2026-12-10T10:00:00Z")
        ]
        let board = try make(at: "2026-12-08T05:00:00Z", events: night)
        #expect(board.listed.map(\.title) == ["Camping", "Night shift", "Party"])
        #expect(board.listed.map(\.time) == ["All day", "Until 06:00", "From 21:00"])
    }

    @Test func longDaysAndLongTitlesAreCapped() throws {
        var many: [FamilyEvent] = []
        for hour in 8..<20 {
            let h = hour < 10 ? "0\(hour)" : "\(hour)"
            many.append(event("m\(h)", String(repeating: "Long title ", count: 12), "2026-12-08T\(h):00:00Z", "2026-12-08T\(h):30:00Z"))
        }
        let board = try make(at: "2026-12-08T06:00:00Z", events: many)
        #expect(board.listed.count == WidgetBoardBuilder.maxListed)
        #expect(board.more == 12 - WidgetBoardBuilder.maxListed)
        #expect(board.listed.allSatisfy { $0.title.count <= BriefingBuilder.maxTitleLength })
    }

    @Test func changeDatesAreTheEndsOfTodaysRemainingEvents() {
        let now = date("2026-12-08T09:00:00Z")
        let dates = WidgetBoardBuilder.changeDates(now: now, until: date("2026-12-08T18:00:00Z"), events: events, calendar: utc)
        // Dentist ends 09:35 and Swimming 18:00. Piano ends after `until`; the rest are all day or tomorrow.
        #expect(dates == [date("2026-12-08T09:35:00Z"), date("2026-12-08T18:00:00Z")])
    }
}
