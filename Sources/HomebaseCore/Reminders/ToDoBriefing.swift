import Foundation

/// "What's left to do", for Siri. Plain code, no AI, at the same levels as the morning briefing:
/// counts only, or titles, times and names.
public enum ToDoBriefingBuilder {
    public static let maxLines = 6
    public static let title = "Left to do"

    /// Nil when the level is off.
    public static func build(now: Date, reminders: [FamilyReminder], level: BriefingLevel, calendar: Calendar) -> Briefing? {
        guard level != .off else { return nil }
        let board = ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: calendar)
        let overdue = board.items(.overdue)
        let today = board.items(.today)
        let week = board.items(.week)

        var lines: [String] = []
        if overdue.isEmpty && today.isEmpty {
            lines.append("Nothing due today.")
        } else {
            switch level {
            case .off:
                return nil
            case .summary:
                var parts: [String] = []
                if !today.isEmpty { parts.append("\(today.count) due today") }
                if !overdue.isEmpty { parts.append("\(overdue.count) overdue") }
                lines.append(parts.joined(separator: ", "))
            case .details:
                let due = overdue.map { ("Overdue:", $0) } + today.map { ("Today", $0) }
                for (label, reminder) in due.prefix(maxLines) {
                    var line = label
                    if label == "Today", reminder.dueHasTime, let time = reminder.due {
                        line += " " + BriefingBuilder.time(time, calendar)
                    }
                    line += " " + BriefingBuilder.short(reminder.title)
                    if let person = reminder.person, !person.isEmpty { line += " (\(BriefingBuilder.short(person)))" }
                    lines.append(line)
                }
                if due.count > maxLines { lines.append("and \(due.count - maxLines) more") }
            }
        }
        if !week.isEmpty { lines.append("\(week.count) more in the next 7 days") }
        return Briefing(title: title, lines: lines)
    }
}
