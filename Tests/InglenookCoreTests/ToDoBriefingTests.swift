import Foundation
import Testing
@testable import InglenookCore

@Suite("What's left to do")
struct ToDoBriefingTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func reminder(_ id: String, _ title: String, due: String? = nil, timed: Bool = false, person: String? = nil,
                  done: String? = nil) -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: due.map(date), dueHasTime: timed, listID: person ?? "home",
                       person: person, isDone: done != nil, completed: done.map(date))
    }

    // Wednesday 9 December 2026, 10:00. Invented family.
    var now: Date { date("2026-12-09T10:00:00Z") }

    var reminders: [FamilyReminder] {
        [
            reminder("a", "Book the dentist", due: "2026-12-07T00:00:00Z", person: "Sam"),
            reminder("b", "Collect parcel", due: "2026-12-09T17:00:00Z", timed: true),
            reminder("c", "Feed the cat", due: "2026-12-09T00:00:00Z", person: "Ella"),
            reminder("d", "Bins out", due: "2026-12-15T00:00:00Z"),
            reminder("e", "Water plants", due: "2026-12-09T00:00:00Z", done: "2026-12-09T08:30:00Z"),
            reminder("f", "Buy stamps")
        ]
    }

    @Test func offSaysNothing() {
        #expect(ToDoBriefingBuilder.build(now: now, reminders: reminders, level: .off, calendar: utc) == nil)
    }

    @Test func countsOnlyHasNoTitlesOrNames() throws {
        let briefing = try #require(ToDoBriefingBuilder.build(now: now, reminders: reminders, level: .summary, calendar: utc))
        #expect(briefing.lines == ["2 due today, 1 overdue", "1 more in the next 7 days"])
        for word in ["dentist", "parcel", "cat", "Bins", "Sam", "Ella"] {
            #expect(!briefing.spoken.contains(word))
        }
    }

    @Test func detailsListsOverdueFirstWithTimesAndNames() throws {
        let briefing = try #require(ToDoBriefingBuilder.build(now: now, reminders: reminders, level: .details, calendar: utc))
        #expect(briefing.title == "Left to do")
        #expect(briefing.lines == [
            "Overdue: Book the dentist (Sam)",
            "Today Feed the cat (Ella)",
            "Today 17:00 Collect parcel",
            "1 more in the next 7 days"
        ])
    }

    @Test func doneAndUndatedAreLeftOut() throws {
        let briefing = try #require(ToDoBriefingBuilder.build(now: now, reminders: reminders, level: .details, calendar: utc))
        #expect(!briefing.spoken.contains("Water plants"))
        #expect(!briefing.spoken.contains("Buy stamps"))
    }

    @Test func nothingDue() throws {
        let later = [reminder("d", "Bins out", due: "2026-12-15T00:00:00Z")]
        let briefing = try #require(ToDoBriefingBuilder.build(now: now, reminders: later, level: .summary, calendar: utc))
        #expect(briefing.lines == ["Nothing due today.", "1 more in the next 7 days"])
        let empty = try #require(ToDoBriefingBuilder.build(now: now, reminders: [], level: .details, calendar: utc))
        #expect(empty.lines == ["Nothing due today."])
    }

    @Test func longListsAreCapped() throws {
        let many = (1...9).map { reminder("r\($0)", "Job \($0)", due: "2026-12-09T00:00:00Z") }
        let briefing = try #require(ToDoBriefingBuilder.build(now: now, reminders: many, level: .details, calendar: utc))
        #expect(briefing.lines.count == ToDoBriefingBuilder.maxLines + 1)
        #expect(briefing.lines.last == "and 3 more")
    }
}

@Suite("Reminders outside the lock")
struct LockScreenRemindersTests {
    @Test func followsTheVault() {
        var vault = Vault.fresh
        vault.briefing = BriefingSettings(level: .summary)
        vault.policy.set(Grant(access: .read), for: .calendar)
        #expect(vault.lockScreenSettings.remindersReadable == false)
        vault.policy.set(Grant(access: .read), for: .reminders)
        #expect(vault.lockScreenSettings.remindersReadable == true)
    }

    @Test func offStaysOffWithReminders() {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .reminders)
        #expect(vault.lockScreenSettings == .off)
    }

    @Test func anOlderFileStillLoadsWithRemindersPrivate() throws {
        let old = #"{"level":"details","hour":7,"minute":0,"personTags":{"cal-1":"Ella"}}"#
        let settings = try JSONDecoder().decode(LockScreenSettings.self, from: Data(old.utf8))
        #expect(settings.level == .details)
        #expect(settings.personTags == ["cal-1": "Ella"])
        #expect(settings.remindersReadable == false)
    }
}
