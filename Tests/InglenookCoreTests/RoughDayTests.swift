import Foundation
import Testing
@testable import InglenookCore

@Suite("Rough day")
struct RoughDayTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Thursday 10 December 2026, 09:00. Invented to-dos only.
    var now: Date { date("2026-12-10T09:00:00Z") }

    var reminders: [FamilyReminder] {
        [
            FamilyReminder(id: "parcel", title: "Post the parcel", due: date("2026-12-08T00:00:00Z"), listID: "l"),
            FamilyReminder(id: "call", title: "Call the garage", due: date("2026-12-10T14:30:00Z"), dueHasTime: true, listID: "l"),
            FamilyReminder(id: "bins", title: "Put the bins out", due: date("2026-12-10T00:00:00Z"), listID: "l", repeats: .weekly),
            FamilyReminder(id: "later", title: "Book the dentist", due: date("2026-12-14T00:00:00Z"), listID: "l"),
            FamilyReminder(id: "done", title: "Water the plants", due: date("2026-12-10T00:00:00Z"), listID: "l",
                           isDone: true, completed: date("2026-12-10T08:00:00Z"))
        ]
    }

    var checkIns: [CheckIn] {
        [
            CheckIn(id: "med", subject: .own(question: "Morning medication?"), start: 8 * 60, lastAsk: 11 * 60,
                    isMedication: true, created: date("2026-12-01T00:00:00Z")),
            CheckIn(id: "walk", subject: .own(question: "Have you been for a walk?"), start: 8 * 60, lastAsk: 18 * 60,
                    created: date("2026-12-01T00:00:00Z")),
            CheckIn(id: "fish", subject: .own(question: "Fed the fish?"), start: 7 * 60, lastAsk: 20 * 60,
                    created: date("2026-12-01T00:00:00Z"))
        ]
    }

    @Test func movesOpenToDosToTomorrowAtTheirOwnTime() {
        let proposal = RoughDay.propose(reminders: reminders, checkIns: [], log: .empty, now: now, calendar: utc)
        #expect(proposal.moves.map(\.id) == ["parcel", "call"])
        #expect(proposal.moves.first { $0.id == "parcel" }?.to == date("2026-12-11T00:00:00Z"))
        #expect(proposal.moves.first { $0.id == "call" }?.to == date("2026-12-11T14:30:00Z"))
    }

    @Test func keepsMedicationAndRepeatingChores() throws {
        var log = CheckInLog.empty
        try log.answer(.done(at: now), for: checkIns[2], now: now, calendar: utc)
        let proposal = RoughDay.propose(reminders: reminders, checkIns: checkIns, log: log, now: now, calendar: utc)
        #expect(proposal.skips.map(\.id) == ["walk"])
        #expect(proposal.kept.sorted() == ["Morning medication?", "Put the bins out"])
    }

    @Test func nothingToProposeOnAClearDay() {
        let proposal = RoughDay.propose(reminders: [reminders[3]], checkIns: [], log: .empty, now: now, calendar: utc)
        #expect(proposal.isEmpty)
    }
}
