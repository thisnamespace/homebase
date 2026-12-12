import Foundation
import InglenookCore

/// The rough day switch: the user's own confirmed change, like editing each to-do by hand, so it
/// needs no validator (rule 4). Plain code, no brain.
extension AppModel {
    /// What a confirmed rough day changed, so it can be put back.
    struct RoughDayDone {
        var moved: [(reminder: FamilyReminder, from: Date?)]
        var skipped: [CheckIn]
        var failed: Int

        var summary: String {
            var parts: [String] = []
            if !moved.isEmpty { parts.append(moved.count == 1 ? "Moved 1 to-do to tomorrow" : "Moved \(moved.count) to-dos to tomorrow") }
            if !skipped.isEmpty { parts.append(skipped.count == 1 ? "skipped 1 check-in today" : "skipped \(skipped.count) check-ins today") }
            var text = parts.isEmpty ? "Nothing changed" : parts.joined(separator: " and ")
            text = text.prefix(1).uppercased() + text.dropFirst() + "."
            if failed > 0 { text += " \(failed) couldn't be changed." }
            return text
        }
    }

    func roughDayProposal(now: Date = Date()) -> RoughDayProposal {
        RoughDay.propose(reminders: remindersOn ? reminders : [], checkIns: vault.checkIns, log: vault.checkInLog,
                         now: now, calendar: .current)
    }

    /// Moves the chosen to-dos to tomorrow and skips the chosen check-ins for today.
    func applyRoughDay(moves: [RoughDayProposal.Move], skips: [CheckIn], now: Date = Date()) async -> RoughDayDone {
        var done = RoughDayDone(moved: [], skipped: [], failed: 0)
        for move in moves {
            let reminder = move.reminder
            let draft = ReminderDraft(title: reminder.title, due: move.to, dueHasTime: reminder.dueHasTime, repeats: reminder.repeats)
            do {
                _ = try saveReminder(draft, listID: nil, id: reminder.id)
                done.moved.append((reminder, reminder.due))
            } catch {
                done.failed += 1
            }
        }
        for checkIn in skips {
            if await answer(.skip(at: now), for: checkIn, now: now) == nil {
                done.skipped.append(checkIn)
            } else {
                done.failed += 1
            }
        }
        return done
    }

    /// Puts each to-do back on its old date, and the check-ins back to waiting.
    func undoRoughDay(_ done: RoughDayDone) async {
        for (reminder, from) in done.moved {
            let draft = ReminderDraft(title: reminder.title, due: from, dueHasTime: reminder.dueHasTime, repeats: reminder.repeats)
            _ = try? saveReminder(draft, listID: nil, id: reminder.id)
        }
        for checkIn in done.skipped { await undoCheckIn(checkIn) }
    }
}
