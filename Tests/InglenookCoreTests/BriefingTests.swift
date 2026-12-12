import Foundation
import Testing
@testable import InglenookCore

@Suite("Briefing")
struct BriefingTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func event(_ id: String, _ title: String, _ start: String, _ end: String, person: String? = nil, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: date(start), end: date(end), isAllDay: allDay, calendarID: "c", person: person)
    }

    var day: Date { date("2026-12-08T06:00:00Z") }

    var events: [FamilyEvent] {
        [
            event("a", "Swimming", "2026-12-08T17:00:00Z", "2026-12-08T18:00:00Z", person: "Ella"),
            event("b", "Piano", "2026-12-08T17:30:00Z", "2026-12-08T18:30:00Z", person: "Ella"),
            event("c", "Dentist", "2026-12-08T09:05:00Z", "2026-12-08T09:35:00Z", person: "Sam"),
            event("d", "Bin day", "2026-12-08T00:00:00Z", "2026-12-08T23:59:59Z", allDay: true),
            event("e", "Football", "2026-12-09T10:00:00Z", "2026-12-09T11:00:00Z", person: "Sam")
        ]
    }

    @Test func offGivesNoBriefing() {
        #expect(BriefingBuilder.build(for: day, events: events, level: .off, calendar: utc) == nil)
    }

    @Test func summaryHasCountsButNoTitlesOrNames() throws {
        let briefing = try #require(BriefingBuilder.build(for: day, events: events, level: .summary, calendar: utc))
        #expect(briefing.title == "Tuesday 8 December")
        #expect(briefing.lines == ["4 events, the first at 09:05", "1 clash"])
        for secret in ["Swimming", "Piano", "Dentist", "Bin day", "Ella", "Sam"] {
            #expect(!briefing.spoken.contains(secret))
        }
    }

    @Test func detailsListsTheDayInOrderWithClashes() throws {
        let briefing = try #require(BriefingBuilder.build(for: day, events: events, level: .details, calendar: utc))
        #expect(briefing.lines == [
            "All day Bin day",
            "09:05 Dentist (Sam)",
            "17:00 Swimming (Ella)",
            "17:30 Piano (Ella)",
            "Clash: Ella has Swimming and Piano at the same time"
        ])
    }

    @Test func otherDaysAreLeftOut() throws {
        let tomorrow = try #require(BriefingBuilder.build(for: date("2026-12-09T06:00:00Z"), events: events, level: .details, calendar: utc))
        #expect(tomorrow.lines == ["10:00 Football (Sam)"])
    }

    @Test func anEmptyDaySaysSo() throws {
        let briefing = try #require(BriefingBuilder.build(for: date("2026-12-12T06:00:00Z"), events: events, level: .summary, calendar: utc))
        #expect(briefing.lines == ["Nothing on."])
    }

    @Test func longDaysAndLongTitlesAreCapped() throws {
        var many: [FamilyEvent] = []
        for hour in 8..<17 {
            let h = hour < 10 ? "0\(hour)" : "\(hour)"
            many.append(event("m\(hour)", String(repeating: "x", count: 200), "2026-12-08T\(h):00:00Z", "2026-12-08T\(h):30:00Z"))
        }
        let briefing = try #require(BriefingBuilder.build(for: day, events: many, level: .details, calendar: utc))
        #expect(briefing.lines.count == BriefingBuilder.maxEventLines + 1)
        #expect(briefing.lines.last == "and 3 more")
        #expect(briefing.lines.allSatisfy { $0.count <= BriefingBuilder.maxTitleLength + 10 })
    }

    @Test func multiLineTitlesBecomeOneLine() {
        #expect(BriefingBuilder.short("School\ntrip\r\nmoney") == "School trip money")
    }
}

@Suite("Outside the lock")
struct LockScreenSettingsTests {
    let tags = ["cal-1": "Ella", "cal-2": "Sam", "cal-3": "Ella"]

    @Test func freshVaultKeepsNothingOutside() {
        #expect(Vault.fresh.lockScreenSettings == .off)
    }

    @Test func offWhenCalendarsAreOffInInglenook() {
        let settings = LockScreenSettings.make(briefing: BriefingSettings(level: .details), calendarReadable: false, personTags: tags)
        #expect(settings == .off)
    }

    @Test func summaryKeepsNoNamesOutside() throws {
        let settings = LockScreenSettings.make(briefing: BriefingSettings(level: .summary, hour: 6, minute: 45), calendarReadable: true, personTags: tags)
        #expect(settings.level == .summary)
        #expect(settings.hour == 6)
        #expect(settings.minute == 45)
        let stored = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        #expect(!stored.contains("Ella"))
        #expect(!stored.contains("Sam"))
        // The same person keeps the same number, so clashes can still be counted.
        #expect(settings.personTags["cal-1"] == settings.personTags["cal-3"])
        #expect(settings.personTags["cal-1"] != settings.personTags["cal-2"])
    }

    @Test func detailsKeepsNames() {
        let settings = LockScreenSettings.make(briefing: BriefingSettings(level: .details), calendarReadable: true, personTags: tags)
        #expect(settings.personTags == tags)
    }

    @Test func settingsFollowTheVault() {
        var vault = Vault.fresh
        vault.personTags = tags
        vault.briefing = BriefingSettings(level: .details)
        #expect(vault.lockScreenSettings == .off) // Calendars still off.
        vault.policy.set(Grant(access: .read), for: .calendar)
        #expect(vault.lockScreenSettings.level == .details)
    }

    @Test func timesAreClamped() {
        let settings = BriefingSettings(level: .summary, hour: 99, minute: -5)
        #expect(settings.hour == 23)
        #expect(settings.minute == 0)
    }
}
