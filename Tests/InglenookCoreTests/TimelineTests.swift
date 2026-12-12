import Foundation
import Testing
@testable import InglenookCore

@Suite("Timeline")
struct TimelineTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func event(_ id: String, _ start: String, _ end: String, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: "Event \(id)", start: date(start), end: date(end), isAllDay: allDay, calendarID: "c")
    }

    /// Thursday 10 December 2026. Invented events only.
    var day: [FamilyEvent] {
        [
            event("fair", "2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", allDay: true),
            event("swim", "2026-12-10T08:00:00Z", "2026-12-10T09:00:00Z"),
            event("piano", "2026-12-10T10:00:00Z", "2026-12-10T11:00:00Z"),
            event("tea", "2026-12-10T17:30:00Z", "2026-12-10T18:00:00Z")
        ]
    }

    @Test func nowLineGoesBeforeTheFirstEventToCome() {
        let now = date("2026-12-10T09:35:00Z")
        #expect(DayTimeline.nowIndex(day, day: now, now: now, calendar: utc) == 2)
        // While piano is on, the line goes after it.
        #expect(DayTimeline.nowIndex(day, day: now, now: date("2026-12-10T10:20:00Z"), calendar: utc) == 3)
        #expect(DayTimeline.nowIndex(day, day: now, now: date("2026-12-10T19:00:00Z"), calendar: utc) == 4)
        #expect(DayTimeline.nowIndex(day, day: now, now: date("2026-12-10T06:00:00Z"), calendar: utc) == 1)
        #expect(DayTimeline.nowIndex([], day: now, now: now, calendar: utc) == 0)
    }

    @Test func noNowLineOnOtherDays() {
        #expect(DayTimeline.nowIndex(day, day: date("2026-12-11T12:00:00Z"), now: date("2026-12-10T09:35:00Z"),
                                     calendar: utc) == nil)
    }

    @Test func countdownsSayHowLong() {
        let now = date("2026-12-10T09:35:00Z")
        #expect(DayTimeline.countdown(day[2], now: now, calendar: utc) == "In 25 minutes")
        #expect(DayTimeline.countdown(day[3], now: now, calendar: utc) == "In 7 hours 55 minutes")
        #expect(DayTimeline.countdown(day[2], now: date("2026-12-10T08:59:30Z"), calendar: utc) == "In 1 hour 1 minute")
        #expect(DayTimeline.countdown(day[2], now: date("2026-12-10T09:59:30Z"), calendar: utc) == "In 1 minute")
        #expect(DayTimeline.countdown(day[2], now: date("2026-12-10T09:00:00Z"), calendar: utc) == "In 1 hour")
        #expect(DayTimeline.countdown(day[2], now: date("2026-12-10T10:30:00Z"), calendar: utc) == "On now")
    }

    @Test func noCountdownForAllDayPastOrLaterDays() {
        let now = date("2026-12-10T09:35:00Z")
        #expect(DayTimeline.countdown(day[0], now: now, calendar: utc) == nil)
        #expect(DayTimeline.countdown(day[1], now: now, calendar: utc) == nil)
        let tomorrow = event("bins", "2026-12-11T07:00:00Z", "2026-12-11T07:15:00Z")
        #expect(DayTimeline.countdown(tomorrow, now: now, calendar: utc) == nil)
    }
}
