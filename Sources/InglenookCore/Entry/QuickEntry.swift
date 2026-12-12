import Foundation

/// An event the user is adding by hand. No AI is involved anywhere in this file.
public struct EventDraft: Sendable, Equatable {
    public static let maxTitleLength = 120

    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// A family member's name, used to pick their calendar.
    public var person: String?

    public init(title: String, start: Date, end: Date, isAllDay: Bool = false, person: String? = nil) {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.person = person
    }

    /// One line, trimmed and capped.
    public var cleanTitle: String {
        let oneLine = title.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return String(oneLine.prefix(EventDraft.maxTitleLength))
    }

    /// Reasons it can't be saved yet. Empty means it can.
    public var problems: [String] {
        var problems: [String] = []
        if cleanTitle.isEmpty { problems.append("Give the event a title.") }
        if end < start { problems.append("It ends before it starts.") }
        return problems
    }
}

/// Turns a typed or spoken line such as "Swimming Tuesday 5pm for Ella" into a draft for the
/// add-event form, on phones with no AI model. The platform's date detector finds the date;
/// this plain code does the rest. The form always shows the result for the user to correct.
public enum QuickEntry {
    /// - Parameters:
    ///   - dateText: the part of the phrase the date detector matched, such as "Tuesday 5pm".
    ///   - start: the date it worked out for that text.
    ///   - duration: the length it found ("from 5 to 6"), or nil.
    public static func draft(from phrase: String, dateText: String?, start: Date?, duration: TimeInterval?,
                             people: [String], now: Date, calendar: Calendar) -> EventDraft {
        var text = phrase
        var person: String?

        // "for Ella", only when Ella is a known family member. Longest names first, so
        // "Ella-May" wins over "Ella".
        for name in people.sorted(by: { $0.count > $1.count }) where !name.isEmpty {
            let pattern = "\\bfor\\s+" + NSRegularExpression.escapedPattern(for: name) + "\\b"
            if let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                text.removeSubrange(range)
                person = name
                break
            }
        }

        if let dateText, !dateText.isEmpty, let range = text.range(of: dateText, options: [.caseInsensitive]) {
            text.removeSubrange(range)
        }

        let title = tidy(text)
        let timed = dateText.map(mentionsTime) ?? false

        if let start, !timed {
            // A day with no time, such as "Bin day Friday": an all-day event.
            let day = calendar.startOfDay(for: start)
            return EventDraft(title: title, start: day, end: day, isAllDay: true, person: person)
        }
        let begin = start ?? nextHour(after: now, calendar: calendar)
        let length = (duration ?? 0) > 0 ? duration! : 3600
        return EventDraft(title: title, start: begin, end: begin.addingTimeInterval(length), isAllDay: false, person: person)
    }

    /// True for "5pm", "5 pm", "17:00", "5.30pm", "noon", "midnight" and "o'clock"; false for "Tuesday" or "8 December".
    public static func mentionsTime(_ text: String) -> Bool {
        let patterns = [
            "\\b\\d{1,2}([:.]\\d{2})?\\s*(am|pm)\\b",
            "\\b\\d{1,2}:\\d{2}\\b",
            "\\b(noon|midday|midnight)\\b",
            "o['’]clock"
        ]
        return patterns.contains { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// The start of the next full hour.
    public static func nextHour(after date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        let thisHour = calendar.date(from: parts) ?? date
        return calendar.date(byAdding: .hour, value: 1, to: thisHour) ?? date.addingTimeInterval(3600)
    }

    /// Collapses spaces and drops the joining words a removed date or name leaves behind.
    static func tidy(_ text: String) -> String {
        var words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let strays: Set<String> = ["on", "at", "this", "next", "from", "by", "in", "-", ",", "."]
        while let last = words.last, strays.contains(last.lowercased()) { words.removeLast() }
        while let first = words.first, [",", ".", "-"].contains(first) { words.removeFirst() }
        let joined = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,.-"))
        return String(joined.prefix(EventDraft.maxTitleLength))
    }
}
