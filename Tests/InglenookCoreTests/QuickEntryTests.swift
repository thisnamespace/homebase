import Foundation
import Testing
@testable import InglenookCore

@Suite("Adding events by hand")
struct QuickEntryTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    var now: Date { date("2026-12-08T10:20:00Z") }
    let people = ["Ella", "Sam", "Ella-May"]

    @Test func splitsTitleTimeAndPerson() {
        let draft = QuickEntry.draft(
            from: "Swimming Tuesday 5pm for Ella", dateText: "Tuesday 5pm", start: date("2026-12-15T17:00:00Z"),
            duration: nil, people: people, now: now, calendar: utc)
        #expect(draft.title == "Swimming")
        #expect(draft.person == "Ella")
        #expect(draft.start == date("2026-12-15T17:00:00Z"))
        #expect(draft.end == date("2026-12-15T18:00:00Z"))
        #expect(!draft.isAllDay)
    }

    @Test func aDayWithNoTimeIsAllDay() {
        let draft = QuickEntry.draft(
            from: "Bin day on Friday", dateText: "Friday", start: date("2026-12-11T12:00:00Z"),
            duration: nil, people: people, now: now, calendar: utc)
        #expect(draft.title == "Bin day")
        #expect(draft.isAllDay)
        #expect(draft.start == date("2026-12-11T00:00:00Z"))
        #expect(draft.person == nil)
    }

    @Test func usesTheDetectedLength() {
        let draft = QuickEntry.draft(
            from: "Parents evening Thursday 6pm to 8pm", dateText: "Thursday 6pm to 8pm", start: date("2026-12-10T18:00:00Z"),
            duration: 7200, people: people, now: now, calendar: utc)
        #expect(draft.title == "Parents evening")
        #expect(draft.end == date("2026-12-10T20:00:00Z"))
    }

    @Test func noDateMeansTheNextFullHour() {
        let draft = QuickEntry.draft(
            from: "Call the plumber", dateText: nil, start: nil, duration: nil, people: people, now: now, calendar: utc)
        #expect(draft.title == "Call the plumber")
        #expect(draft.start == date("2026-12-08T11:00:00Z"))
        #expect(draft.end == date("2026-12-08T12:00:00Z"))
        #expect(!draft.isAllDay)
    }

    @Test func onlyKnownFamilyMembersAreTakenAsThePerson() {
        let draft = QuickEntry.draft(
            from: "Cake for Grandma at 3pm", dateText: "3pm", start: date("2026-12-08T15:00:00Z"),
            duration: nil, people: people, now: now, calendar: utc)
        #expect(draft.person == nil)
        #expect(draft.title == "Cake for Grandma")
    }

    @Test func longerNamesWinAndCaseIsIgnored() {
        let draft = QuickEntry.draft(
            from: "Dentist for ella-may", dateText: nil, start: nil, duration: nil, people: people, now: now, calendar: utc)
        #expect(draft.person == "Ella-May")
        #expect(draft.title == "Dentist")
    }

    @Test(arguments: ["5pm", "5 PM", "17:00", "5.30pm", "noon", "Tuesday at midnight", "3 o'clock"])
    func recognisesTimes(text: String) {
        #expect(QuickEntry.mentionsTime(text))
    }

    @Test(arguments: ["Tuesday", "8 December", "next week", "tomorrow", "12/12/2026"])
    func recognisesDaysWithoutTimes(text: String) {
        #expect(!QuickEntry.mentionsTime(text))
    }

    @Test func draftsAreChecked() {
        let start = date("2026-12-08T15:00:00Z")
        #expect(EventDraft(title: "  ", start: start, end: start).problems == ["Give the event a title."])
        #expect(EventDraft(title: "Swim", start: start, end: start.addingTimeInterval(-60)).problems == ["It ends before it starts."])
        #expect(EventDraft(title: "Swim", start: start, end: start).problems.isEmpty)
    }

    @Test func titlesAreOneLineAndCapped() {
        let start = date("2026-12-08T15:00:00Z")
        let long = EventDraft(title: String(repeating: "x", count: 500), start: start, end: start)
        #expect(long.cleanTitle.count == EventDraft.maxTitleLength)
        #expect(EventDraft(title: "School\ntrip", start: start, end: start).cleanTitle == "School trip")
    }
}
