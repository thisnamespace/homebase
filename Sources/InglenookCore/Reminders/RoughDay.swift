import Foundation

/// The rough day switch: keep the essentials, and move the rest to tomorrow in one confirm.
/// Plain code, no brain (rule 12). Roadmap 8.7, from docs/plans/extra-support.md.
///
/// Nothing here changes anything. It proposes; the user unticks what to keep and confirms, and
/// the app then moves each to-do as an edit by hand would, and skips each check-in for today.
public struct RoughDayProposal: Sendable, Equatable, Identifiable {
    /// One proposal at a time, so a sheet can present it.
    public var id: String { "rough-day" }

    /// Open to-dos due today or overdue, each with the date it would move to.
    public var moves: [Move]
    /// Today's check-ins still waiting that can be skipped for today.
    public var skips: [CheckIn]
    /// What stays whatever happens: medication check-ins, and repeating chores, which come round again.
    public var kept: [String]

    public struct Move: Sendable, Equatable, Identifiable {
        public var reminder: FamilyReminder
        public var to: Date
        public var id: String { reminder.id }
    }

    public var isEmpty: Bool { moves.isEmpty && skips.isEmpty }
}

public enum RoughDay {
    public static func propose(reminders: [FamilyReminder], checkIns: [CheckIn], log: CheckInLog, now: Date,
                               calendar: Calendar) -> RoughDayProposal {
        let board = ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: calendar)
        let due = board.items(.overdue) + board.items(.today)
        var moves: [RoughDayProposal.Move] = []
        var kept: [String] = []
        for reminder in due {
            if reminder.repeats != .never {
                kept.append(reminder.title)
            } else if let to = tomorrow(for: reminder, now: now, calendar: calendar) {
                moves.append(.init(reminder: reminder, to: to))
            }
        }
        var skips: [CheckIn] = []
        for checkIn in checkIns {
            guard case .waiting = log.state(of: checkIn, on: now, now: now, calendar: calendar) else { continue }
            if checkIn.isMedication {
                if case .own(let question) = checkIn.subject { kept.append(question) }
            } else {
                skips.append(checkIn)
            }
        }
        return RoughDayProposal(moves: moves, skips: skips, kept: kept)
    }

    /// Tomorrow, at the reminder's own time of day if it has one.
    static func tomorrow(for reminder: FamilyReminder, now: Date, calendar: Calendar) -> Date? {
        guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
        guard reminder.dueHasTime, let due = reminder.due else { return next }
        let time = calendar.dateComponents([.hour, .minute], from: due)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: next)
    }
}
