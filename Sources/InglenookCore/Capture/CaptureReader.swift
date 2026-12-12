import Foundation

/// An event or reminder found in something you captured. Held in memory only, until you add or skip it (rule 6).
public struct CaptureDraft: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable { case event, reminder }

    public var kind: Kind
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// A family member's name, when the line says "for Ella" and Ella is in People.
    public var person: String?
    /// The line it came from, shown under the draft so you can check it.
    public var line: String
    /// A link found with it. Never fetched: it goes in the event's notes.
    public var link: String?
    /// The text named a weekday the date doesn't fall on, such as "Friday 9 January" in 2027.
    /// The date wins; the sheet points it out.
    public var weekdayDiffers = false
    /// The brain that read it, such as "Claude (Anthropic)". Nil when plain code read it.
    public var readBy: String?

    public var id: String { "\(kind.rawValue)|\(title.lowercased())|\(start.timeIntervalSince1970)" }

    /// What Inglenook is asked to do if you tap Add. It still passes `ActionValidator` as `.capture`.
    public var action: ProposedAction {
        let iso = ISO8601DateFormatter()
        var arguments = ["title": title]
        switch kind {
        case .event:
            arguments["start"] = iso.string(from: start)
            arguments["end"] = iso.string(from: end)
            if let person { arguments["person"] = person }
            if let link { arguments["notes"] = link }
        case .reminder:
            arguments["due"] = iso.string(from: start)
        }
        if isAllDay { arguments["allDay"] = "true" }
        return ProposedAction(tool: kind == .event ? "calendar.create" : "reminders.create", arguments: arguments)
    }
}

/// A date the platform's detector found in a line, passed in by the app. `NSDataDetector` isn't
/// available on Linux, so the reader takes its matches rather than calling it.
public struct DetectedDate: Sendable, Equatable {
    public var text: String
    public var date: Date
    public var duration: TimeInterval?

    public init(text: String, date: Date, duration: TimeInterval? = nil) {
        self.text = text
        self.date = date
        self.duration = duration
    }
}

/// Turns captured text, such as a school letter read from a photo, into dated drafts. Plain code
/// with no brain (rule 12). It reads British dates itself ("Friday 9 January", "9/1/2027" as
/// 9 January) and falls back on the app's date detector for the rest ("tomorrow").
public enum CaptureReader {
    /// The most drafts one capture gives.
    public static let maxDrafts = 20
    /// The most text read from one capture. Anything after it is ignored.
    public static let maxCharacters = 20_000
    /// Words that make a dated line a reminder rather than an event. "by" counts only just before the date.
    public static let reminderWords = ["bring", "return", "deadline"]

    public static func read(_ text: String, people: [String] = [], now: Date, calendar: Calendar,
                            detect: (String) -> [DetectedDate] = { _ in [] }) -> [CaptureDraft] {
        let text = String(text.prefix(maxCharacters))
        let allLinks = links(in: text)
        let onlyLink = allLinks.count == 1 ? allLinks.first : nil
        var drafts: [CaptureDraft] = []
        var seen: Set<String> = []
        var previous: String?

        for line in lines(in: text) {
            defer { previous = line }
            guard var draft = draft(from: line, previous: previous, people: people, now: now,
                                    calendar: calendar, detect: detect) else { continue }
            if draft.link == nil, draft.kind == .event { draft.link = onlyLink }
            guard seen.insert(draft.id).inserted else { continue }
            drafts.append(draft)
            if drafts.count == maxDrafts { break }
        }
        return drafts
    }

    /// Lines, with each sentence on its own line, so a pasted paragraph gives one draft per date.
    public static func lines(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).flatMap { line -> [String] in
            let line = String(line)
            var parts: [String] = []
            var rest = line[...]
            // A full stop, question or exclamation mark, a space, then a capital letter.
            while let range = rest.range(of: "[.!?]\\s+(?=[A-Z])", options: .regularExpression) {
                parts.append(String(rest[..<range.lowerBound]) + String(rest[range].prefix(1)))
                rest = rest[range.upperBound...]
            }
            parts.append(String(rest))
            return parts
        }
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    }

    public static func links(in text: String) -> [String] {
        let pattern = "https?://[^\\s<>\"]+"
        var found: [String] = []
        var rest = text[...]
        while let range = rest.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
            let link = String(rest[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:)]!?'"))
            if !found.contains(link) { found.append(link) }
            rest = rest[range.upperBound...]
        }
        return found
    }

    // MARK: One line

    static func draft(from line: String, previous: String?, people: [String], now: Date, calendar: Calendar,
                      detect: (String) -> [DetectedDate]) -> CaptureDraft? {
        let link = links(in: line).first
        var text = line
        for found in links(in: line) { text = text.replacingOccurrences(of: found, with: " ") }

        // The date: British forms first, then the detector, but never a bare time ("doors open at 3pm").
        let day: Date
        let dayRange: Range<String.Index>
        var weekdayDiffers = false
        if let match = findDay(in: text, now: now, calendar: calendar) {
            day = match.date
            dayRange = match.range
            weekdayDiffers = match.weekdayDiffers
        } else if let match = detect(text).first(where: { !isTimeOnly($0.text) }),
                  let range = text.range(of: match.text) {
            day = calendar.startOfDay(for: match.date)
            dayRange = range
            if QuickEntry.mentionsTime(match.text) {
                // The detector already worked out the time; keep it.
                var rest = text
                rest.replaceSubrange(range, with: " ")
                let before = String(text[..<range.lowerBound])
                return make(rest: rest, before: before, line: line, previous: previous, link: link,
                            start: match.date, duration: match.duration, timeText: match.text,
                            people: people, now: now, calendar: calendar)
            }
        } else {
            return nil
        }

        let before = String(text[..<dayRange.lowerBound])
        var rest = text
        rest.replaceSubrange(dayRange, with: " ")

        var start = day
        var duration: TimeInterval?
        var timeText: String?
        if let time = findTime(in: rest) {
            start = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) ?? day
            if let endTime = time.end,
               let end = calendar.date(bySettingHour: endTime.hour, minute: endTime.minute, second: 0, of: day), end > start {
                duration = end.timeIntervalSince(start)
            }
            timeText = String(rest[time.range])
            rest.replaceSubrange(time.range, with: " ")
        }
        var draft = make(rest: rest, before: before, line: line, previous: previous, link: link,
                         start: start, duration: duration, timeText: timeText, people: people, now: now, calendar: calendar)
        draft?.weekdayDiffers = weekdayDiffers
        return draft
    }

    private static func make(rest: String, before: String, line: String, previous: String?, link: String?,
                             start: Date, duration: TimeInterval?, timeText: String?,
                             people: [String], now: Date, calendar: Calendar) -> CaptureDraft? {
        let lower = line.lowercased()
        let isReminder = reminderWords.contains { lower.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }
            || before.range(of: "\\bby\\s*$", options: [.regularExpression, .caseInsensitive]) != nil

        // The title is the first clause with words in it once the date and time are gone:
        // "Year 4 trip to the Science Museum, Thursday 15 January, coaches leave 08:45".
        let clauses = rest.components(separatedBy: CharacterSet(charactersIn: ",;:|()\u{2013}\u{2014}"))
            .flatMap { $0.components(separatedBy: " - ") }
        var phrase = clauses.first { hasWords(QuickEntry.tidy($0)) }
        if phrase == nil, let previous, findDay(in: previous, now: now, calendar: calendar) == nil,
           hasWords(QuickEntry.tidy(previous)) {
            // A date on a line of its own takes the line above as its title.
            phrase = previous
        }
        guard let phrase else { return nil }

        // QuickEntry makes the title and finds "for Ella". The time text decides all day or not.
        let entry = QuickEntry.draft(from: phrase, dateText: timeText, start: start, duration: duration,
                                     people: people, now: now, calendar: calendar)
        guard hasWords(entry.title) else { return nil }
        let allDay = timeText == nil
        let begin = allDay ? calendar.startOfDay(for: start) : start
        let end = allDay ? begin : begin.addingTimeInterval((duration ?? 0) > 0 ? duration! : 3600)
        return CaptureDraft(kind: isReminder ? .reminder : .event, title: entry.title, start: begin, end: end,
                            isAllDay: allDay, person: entry.person, line: line, link: link)
    }

    private static func hasWords(_ text: String) -> Bool {
        text.rangeOfCharacter(from: .letters) != nil
    }

    static func isTimeOnly(_ text: String) -> Bool {
        var rest = text.lowercased()
        for pattern in ["\\b\\d{1,2}([:.]\\d{2})?\\s*(am|pm)\\b", "\\b\\d{1,2}:\\d{2}\\b", "\\b(noon|midday|midnight)\\b",
                        "o['\u{2019}]clock", "\\b(at|from|to|until|till)\\b", "\\d+", "[-\u{2013}]"] {
            rest = rest.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return !hasWords(rest)
    }

    // MARK: Days

    struct DayMatch {
        var date: Date
        var range: Range<String.Index>
        var weekdayDiffers = false
    }

    static let months = ["january", "february", "march", "april", "may", "june", "july", "august",
                         "september", "october", "november", "december"]
    static let monthPattern = "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
    static let weekdayPattern = "(mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:r(?:s(?:day)?)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)"

    /// Finds a day in British forms: "Friday 9 January", "Thu 15th Jan 2027", "9 January",
    /// "January 9", "9/1/2027" (day first), "tomorrow", "Friday". With no year, the next such day
    /// from today. A weekday that doesn't fit is flagged, not used to pick a later year.
    static func findDay(in text: String, now: Date, calendar: Calendar) -> DayMatch? {
        let weekday = weekdayPattern + ",?\\s+"
        let dayFirst = "\\b(?:\(weekday))?(?:the\\s+)?(\\d{1,2})(?:st|nd|rd|th)?(?:\\s+of)?\\s+\(monthPattern)\\b\\.?(?:,?\\s+(\\d{4}))?"
        let monthFirst = "\\b(?:\(weekday))?\(monthPattern)\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?:,?\\s+(\\d{4}))?"
        let numeric = "\\b(?:\(weekday))?(\\d{1,2})[/.](\\d{1,2})[/.](\\d{4}|\\d{2})\\b"

        // "Year 2 may bring a toy" is not 2 May: a month in lower case must not be "may".
        if let m = match(dayFirst, in: text), m.string(3) != "may",
           let found = resolve(day: m.int(2), month: monthNumber(m.string(3)), year: m.int(4),
                               weekday: m.string(1), now: now, calendar: calendar) {
            return DayMatch(date: found.date, range: m.range, weekdayDiffers: found.weekdayDiffers)
        }
        if let m = match(monthFirst, in: text), m.string(2) != "may",
           let found = resolve(day: m.int(3), month: monthNumber(m.string(2)), year: m.int(4),
                               weekday: m.string(1), now: now, calendar: calendar) {
            return DayMatch(date: found.date, range: m.range, weekdayDiffers: found.weekdayDiffers)
        }
        if let m = match(numeric, in: text), var year = m.int(4) {
            if year < 100 { year += 2000 }
            if let found = resolve(day: m.int(2), month: m.int(3), year: year, weekday: m.string(1), now: now, calendar: calendar) {
                return DayMatch(date: found.date, range: m.range, weekdayDiffers: found.weekdayDiffers)
            }
        }
        if let m = match("\\b(today|tomorrow)\\b", in: text) {
            let today = calendar.startOfDay(for: now)
            let offset = m.string(1)?.lowercased() == "tomorrow" ? 1 : 0
            if let date = calendar.date(byAdding: .day, value: offset, to: today) {
                return DayMatch(date: date, range: m.range)
            }
        }
        // Full names only on their own, so "sat" and "sun" stay words.
        let fullDay = "(monday|tuesday|wednesday|thursday|friday|saturday|sunday)"
        if let m = match("\\b(?:(next|this)\\s+)?\(fullDay)\\b", in: text),
           let target = weekdayNumber(m.string(2)) {
            let today = calendar.startOfDay(for: now)
            let current = calendar.component(.weekday, from: today)
            var ahead = (target - current + 7) % 7
            if m.string(1)?.lowercased() == "next" && ahead == 0 { ahead = 7 }
            if let date = calendar.date(byAdding: .day, value: ahead, to: today) {
                return DayMatch(date: date, range: m.range)
            }
        }
        return nil
    }

    private static func resolve(day: Int?, month: Int?, year: Int?, weekday: String?,
                                now: Date, calendar: Calendar) -> (date: Date, weekdayDiffers: Bool)? {
        guard let day, let month, (1...12).contains(month), (1...31).contains(day) else { return nil }
        func make(_ year: Int) -> Date? {
            let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
            // Rejects 31 June and 30 February, which `date(from:)` would roll over.
            guard let date, calendar.component(.day, from: date) == day else { return nil }
            return date
        }
        let date: Date?
        if let year {
            date = make(year)
        } else {
            // The next one from today. Four years ahead covers 29 February.
            let today = calendar.startOfDay(for: now)
            let thisYear = calendar.component(.year, from: now)
            date = (thisYear...thisYear + 4).lazy.compactMap(make).first { $0 >= today }
        }
        guard let date else { return nil }
        let differs = weekdayNumber(weekday).map { $0 != calendar.component(.weekday, from: date) } ?? false
        return (date, differs)
    }

    private static func monthNumber(_ text: String?) -> Int? {
        guard let text = text?.lowercased(), text.count >= 3 else { return nil }
        return months.firstIndex { $0.hasPrefix(String(text.prefix(3))) }.map { $0 + 1 }
    }

    /// Sunday is 1, as in `Calendar`.
    private static func weekdayNumber(_ text: String?) -> Int? {
        guard let text = text?.lowercased(), text.count >= 2 else { return nil }
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        return names.firstIndex { text.hasPrefix($0) }.map { $0 + 1 }
    }

    // MARK: Times

    struct TimeMatch {
        var hour: Int
        var minute: Int
        var end: (hour: Int, minute: Int)?
        var range: Range<String.Index>
    }

    /// "08:45", "8.45am", "3pm", "noon", and a range such as "3.30 to 5pm" or "18:00-20:00".
    static func findTime(in text: String) -> TimeMatch? {
        let one = "(\\d{1,2})(?:[:.](\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)?"
        let range = "\\b\(one)\\s*(?:-|\u{2013}|to|until|till)\\s*\(one)(?![\\w:.]\\d)"
        if let m = match(range, in: text),
           let first = clock(m.int(1), m.int(2), m.string(3)), let second = clock(m.int(4), m.int(5), m.string(6)),
           m.string(2) != nil || m.string(3) != nil || m.string(5) != nil || m.string(6) != nil {
            var start = first
            // "3.30 to 5pm": the first takes the second's pm.
            if m.string(3) == nil, m.string(6)?.lowercased().hasPrefix("p") == true, start.hour < 12, start.hour + 12 <= second.hour {
                start.hour += 12
            }
            return TimeMatch(hour: start.hour, minute: start.minute, end: second, range: m.range)
        }
        if let m = match("\\b(\\d{1,2})(?:[:.](\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)(?!\\w)", in: text),
           let time = clock(m.int(1), m.int(2), m.string(3)) {
            return TimeMatch(hour: time.hour, minute: time.minute, end: nil, range: m.range)
        }
        if let m = match("\\b(\\d{1,2})[:.](\\d{2})\\b(?![:.]\\d)", in: text), let time = clock(m.int(1), m.int(2), nil) {
            return TimeMatch(hour: time.hour, minute: time.minute, end: nil, range: m.range)
        }
        if let m = match("\\b(noon|midday)\\b", in: text) {
            return TimeMatch(hour: 12, minute: 0, end: nil, range: m.range)
        }
        return nil
    }

    private static func clock(_ hour: Int?, _ minute: Int?, _ suffix: String?) -> (hour: Int, minute: Int)? {
        guard var hour else { return nil }
        let minute = minute ?? 0
        guard minute < 60 else { return nil }
        if let suffix = suffix?.lowercased() {
            guard (1...12).contains(hour) else { return nil }
            if suffix.hasPrefix("p") && hour < 12 { hour += 12 }
            if suffix.hasPrefix("a") && hour == 12 { hour = 0 }
        }
        guard hour < 24 else { return nil }
        return (hour, minute)
    }

    // MARK: Matching

    struct Match {
        let text: String
        let result: NSTextCheckingResult
        var range: Range<String.Index> { Range(result.range, in: text)! }

        func string(_ group: Int) -> String? {
            guard group < result.numberOfRanges, let range = Range(result.range(at: group), in: text) else { return nil }
            return String(text[range])
        }

        func int(_ group: Int) -> Int? { string(group).flatMap { Int($0) } }
    }

    static func match(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return Match(text: text, result: result)
    }
}
