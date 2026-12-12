import Foundation

// Finding dates in an email with plain code, on every phone, with no brain (rule 12).
// It reads the message in memory and returns a suggestion; nothing from the message is stored
// (rule 6). Every suggestion is marked as from mail, so it always waits for a tap (rule 4).
//
// This is plain parsing rather than `NSDataDetector`, which doesn't exist on Linux, so the same
// rules run, and are tested, everywhere.

public enum MailDates {
    /// Words that make a message from an unknown sender worth looking at. Messages from a known
    /// sender are always looked at.
    public static let keywords: [String] = [
        "sports day", "parents' evening", "parents evening", "school trip", "trip", "inset", "assembly",
        "concert", "performance", "rehearsal", "match", "fixture", "training", "practice", "lesson", "club",
        "appointment", "booking", "reservation", "party", "invitation", "deadline", "meeting", "exam"
    ]

    /// The suggestion for one message, or nil when there is nothing to suggest.
    ///
    /// Schema.org data in the HTML is used only when Gmail checked the sender, as Gmail itself does.
    /// Otherwise the subject and text are read, and only for a known sender or a message that
    /// mentions one of the `keywords`. Dates already past are dropped. Whatever the sender checks
    /// find goes on the suggestion as warnings; a warning never hides a suggestion, and no
    /// suggestion runs without a tap.
    public static func suggestion(for message: MailSummary, knownSenders: [KnownSender],
                                  now: Date, calendar: Calendar) -> MailSuggestion? {
        let provenance = MailProvenance(message, warnings: SenderChecks.warnings(for: message, knownSenders: knownSenders))

        if message.senderCheck == .passed, let html = message.html,
           let draft = SchemaOrgEvents.draft(in: html, calendar: calendar), isAhead(draft, now: now, calendar: calendar) {
            return MailSuggestion(kind: .event, draft: draft, provenance: provenance)
        }

        let known = SenderChecks.knownSender(for: message, in: knownSenders) != nil
        guard known || mentionsKeyword(message) else { return nil }
        guard let found = find(in: message, calendar: calendar), isAhead(found.draft, now: now, calendar: calendar) else {
            return nil
        }
        return MailSuggestion(kind: found.kind, draft: found.draft, provenance: provenance)
    }

    // MARK: Reading the text

    /// The first date in the subject, then the text, as a draft. The reference for "Friday" or
    /// "14 March" is the day the message was sent.
    static func find(in message: MailSummary, calendar: Calendar) -> (kind: MailSuggestion.Kind, draft: EventDraft)? {
        let subject = withoutReplyPrefixes(message.subject)
        let text = message.body ?? message.snippet
        let bodyLines = text.split(whereSeparator: \.isNewline).map(String.init)
        let lines = [subject] + bodyLines

        for (index, line) in lines.enumerated() {
            guard let day = findDay(in: line, reference: message.date, calendar: calendar) else { continue }
            var time = findTime(in: line, avoiding: day.range)
            // "Sports day on Friday" in the subject, "starts at 14:00" in the text.
            if time == nil, index == 0 {
                time = bodyLines.lazy
                    .filter { findDay(in: $0, reference: message.date, calendar: calendar) == nil }
                    .compactMap { findTime(in: $0, avoiding: nil) }
                    .first
            }

            let kind: MailSuggestion.Kind = isDeadline(line, before: day.range) ? .reminder : .event
            var title = subject
            if index == 0 {
                title = removing(String(line[day.range]), from: title)
                if let time, time.line == line { title = removing(time.text, from: title) }
            }
            title = QuickEntry.tidy(title)
            if title.isEmpty { title = QuickEntry.tidy(subject) }
            if title.isEmpty { title = "From \(message.fromAddress)" }

            guard let time else {
                return (kind, EventDraft(title: title, start: day.date, end: day.date, isAllDay: true))
            }
            let start = calendar.date(bySettingHour: time.start.hour, minute: time.start.minute, second: 0, of: day.date) ?? day.date
            var end = start.addingTimeInterval(3600)
            if let finish = time.end,
               let close = calendar.date(bySettingHour: finish.hour, minute: finish.minute, second: 0, of: day.date), close > start {
                end = close
            }
            return (kind, EventDraft(title: title, start: start, end: end))
        }
        return nil
    }

    static func mentionsKeyword(_ message: MailSummary) -> Bool {
        let text = [message.subject, message.snippet, message.body ?? ""].joined(separator: "\n").lowercased()
        return keywords.contains { text.range(of: "\\b" + NSRegularExpression.escapedPattern(for: $0) + "\\b",
                                              options: .regularExpression) != nil }
    }

    static func isAhead(_ draft: EventDraft, now: Date, calendar: Calendar) -> Bool {
        draft.isAllDay ? draft.start >= calendar.startOfDay(for: now) : draft.start >= now
    }

    static func withoutReplyPrefixes(_ subject: String) -> String {
        var text = subject.trimmingCharacters(in: .whitespaces)
        while let range = text.range(of: "^(re|fwd?|fw)\\s*:\\s*", options: [.regularExpression, .caseInsensitive]) {
            text.removeSubrange(range)
        }
        return text
    }

    /// Takes the date or time out of a title, with the "on" or "at" in front of it.
    static func removing(_ piece: String, from title: String) -> String {
        let pattern = "(?:\\b(?:on|at|from|by|this|next|until)\\s+)?" + NSRegularExpression.escapedPattern(for: piece)
        guard let range = title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return title }
        var text = title
        text.replaceSubrange(range, with: " ")
        return text
    }

    /// "Return the form by Friday": a reminder for something due, rather than an event.
    static func isDeadline(_ line: String, before range: Range<String.Index>) -> Bool {
        let before = String(line[..<range.lowerBound].suffix(30))
        return before.range(of: "\\b(by|before|deadline|due|no later than|closing date|closes)\\b",
                            options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Days

    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let monthPattern =
        "(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec)"
    private static let weekdayPrefix = "(?:(?:mon|tues?|wed(?:nes)?|thu(?:rs?)?|fri|sat(?:ur)?|sun)(?:day)?\\.?,?\\s+)?"

    struct FoundDay {
        var range: Range<String.Index>
        var date: Date
    }

    /// The earliest date in the line, as the start of that day. Where two readings start at the same
    /// place, the longer wins, so "Friday 14 March" beats "Friday".
    static func findDay(in line: String, reference: Date, calendar: Calendar) -> FoundDay? {
        let today = calendar.startOfDay(for: reference)
        var found: [FoundDay] = []

        for match in matches("\\b(\\d{4})-(\\d{2})-(\\d{2})\\b", in: line) {
            if let y = int(match, 1, line), let m = int(match, 2, line), let d = int(match, 3, line),
               let date = day(y, m, d, calendar), let range = Range(match.range, in: line) {
                found.append(FoundDay(range: range, date: date))
            }
        }
        for match in matches("\\b(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?\\b", in: line) {
            if let d = int(match, 1, line), let m = int(match, 2, line), let range = Range(match.range, in: line),
               let date = dayAhead(d, m, year: int(match, 3, line), from: today, calendar) {
                found.append(FoundDay(range: range, date: date))
            }
        }
        let dayMonth = "\\b" + weekdayPrefix + "(\\d{1,2})(?:st|nd|rd|th)?(?:\\s+of)?\\s+" + monthPattern + "\\b\\.?(?:,?\\s+(\\d{4})\\b)?"
        for match in matches(dayMonth, in: line) {
            if let d = int(match, 1, line), let m = month(text(match, 2, line)), let range = Range(match.range, in: line),
               let date = dayAhead(d, m, year: int(match, 3, line), from: today, calendar) {
                found.append(FoundDay(range: range, date: date))
            }
        }
        let monthDay = "\\b" + weekdayPrefix + monthPattern + "\\b\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?:,?\\s+(\\d{4})\\b)?"
        for match in matches(monthDay, in: line) {
            if let m = month(text(match, 1, line)), let d = int(match, 2, line), let range = Range(match.range, in: line),
               let date = dayAhead(d, m, year: int(match, 3, line), from: today, calendar) {
                found.append(FoundDay(range: range, date: date))
            }
        }
        for match in matches("\\b(?:(this|next)\\s+)?(" + weekdays.joined(separator: "|") + ")\\b", in: line) {
            guard let name = text(match, 2, line)?.lowercased(), let index = weekdays.firstIndex(of: name),
                  let range = Range(match.range, in: line) else { continue }
            let todayIndex = calendar.component(.weekday, from: today) - 1
            var ahead = (index - todayIndex + 7) % 7
            // "Next Friday" never means today.
            if ahead == 0, text(match, 1, line)?.lowercased() == "next" { ahead = 7 }
            if let date = calendar.date(byAdding: .day, value: ahead, to: today) {
                found.append(FoundDay(range: range, date: date))
            }
        }
        for match in matches("\\b(today|tonight|tomorrow)\\b", in: line) {
            guard let word = text(match, 1, line)?.lowercased(), let range = Range(match.range, in: line),
                  let date = calendar.date(byAdding: .day, value: word == "tomorrow" ? 1 : 0, to: today) else { continue }
            found.append(FoundDay(range: range, date: date))
        }

        return found.min { a, b in
            a.range.lowerBound != b.range.lowerBound
                ? a.range.lowerBound < b.range.lowerBound
                : line.distance(from: a.range.lowerBound, to: a.range.upperBound) > line.distance(from: b.range.lowerBound, to: b.range.upperBound)
        }
    }

    private static func month(_ name: String?) -> Int? {
        guard let name = name?.lowercased() else { return nil }
        return months.firstIndex { name.hasPrefix($0) }.map { $0 + 1 }
    }

    /// A real calendar day, or nil for something like 31 February.
    private static func day(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return parts.year == year && parts.month == month && parts.day == day ? date : nil
    }

    /// The day in the year given, or, with no year, the next time it comes round.
    private static func dayAhead(_ d: Int, _ m: Int, year: Int?, from today: Date, _ calendar: Calendar) -> Date? {
        if let year { return day(year < 100 ? 2000 + year : year, m, d, calendar) }
        let thisYear = calendar.component(.year, from: today)
        if let date = day(thisYear, m, d, calendar), date >= today { return date }
        return day(thisYear + 1, m, d, calendar)
    }

    // MARK: Times

    struct FoundTime {
        var line: String
        var text: String
        var start: (hour: Int, minute: Int)
        var end: (hour: Int, minute: Int)?
    }

    private static let meridiem = "(am|pm|a\\.m\\.?|p\\.m\\.?)"

    /// The first time, or time range, in the line, outside the date's own text.
    static func findTime(in line: String, avoiding dayRange: Range<String.Index>?) -> FoundTime? {
        func outside(_ match: NSTextCheckingResult) -> Range<String.Index>? {
            guard let range = Range(match.range, in: line) else { return nil }
            if let dayRange, range.overlaps(dayRange) { return nil }
            return range
        }

        let rangePattern = "\\b(\\d{1,2})(?:([:.])(\\d{2}))?\\s*" + meridiem + "?\\s*(?:-|–|to|until|till)\\s*(\\d{1,2})(?:([:.])(\\d{2}))?\\s*" + meridiem + "?(?![a-z])"
        for match in matches(rangePattern, in: line) {
            guard let range = outside(match) else { continue }
            let firstMer = text(match, 4, line), secondMer = text(match, 8, line)
            let colon = text(match, 2, line) == ":" || text(match, 6, line) == ":"
            guard colon || firstMer != nil || secondMer != nil,
                  let h1 = int(match, 1, line), let h2 = int(match, 5, line),
                  var end = clock(h2, int(match, 7, line) ?? 0, secondMer) else { continue }
            guard var start = clock(h1, int(match, 3, line) ?? 0, firstMer ?? secondMer) else { continue }
            // "11 to 1pm" starts in the morning.
            if firstMer == nil, secondMer != nil, start.hour > end.hour, start.hour >= 12 { start.hour -= 12 }
            if end.hour < start.hour, secondMer == nil, end.hour < 12 { end.hour += 12 }
            return FoundTime(line: line, text: String(line[range]), start: start, end: end)
        }

        var singles: [(Range<String.Index>, (hour: Int, minute: Int))] = []
        for match in matches("\\b(\\d{1,2})(?:[:.](\\d{2}))?\\s*" + meridiem + "(?![a-z])", in: line) {
            if let range = outside(match), let h = int(match, 1, line),
               let time = clock(h, int(match, 2, line) ?? 0, text(match, 3, line)) {
                singles.append((range, time))
            }
        }
        for match in matches("\\b(\\d{1,2}):(\\d{2})\\b", in: line) {
            if let range = outside(match), let h = int(match, 1, line), let time = clock(h, int(match, 2, line) ?? 0, nil) {
                singles.append((range, time))
            }
        }
        for match in matches("\\b(noon|midday)\\b", in: line) {
            if let range = outside(match) { singles.append((range, (12, 0))) }
        }
        guard let first = singles.min(by: { $0.0.lowerBound < $1.0.lowerBound }) else { return nil }
        return FoundTime(line: line, text: String(line[first.0]), start: first.1, end: nil)
    }

    /// A 24-hour time from an hour, minute and optional "am" or "pm", or nil if it isn't a real time.
    private static func clock(_ hour: Int, _ minute: Int, _ meridiem: String?) -> (hour: Int, minute: Int)? {
        guard (0...59).contains(minute) else { return nil }
        guard let meridiem = meridiem?.lowercased() else { return (0...23).contains(hour) ? (hour, minute) : nil }
        guard (1...12).contains(hour) else { return nil }
        let pm = meridiem.hasPrefix("p")
        return ((hour % 12) + (pm ? 12 : 0), minute)
    }

    // MARK: Regular expressions

    static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    static func text(_ match: NSTextCheckingResult, _ group: Int, _ line: String) -> String? {
        let range = match.range(at: group)
        guard range.location != NSNotFound, let bounds = Range(range, in: line) else { return nil }
        return String(line[bounds])
    }

    private static func int(_ match: NSTextCheckingResult, _ group: Int, _ line: String) -> Int? {
        text(match, group, line).flatMap { Int($0) }
    }
}

/// The schema.org data some senders put in their HTML (JSON-LD), as Gmail reads it for its own
/// cards. Only the name and times are taken: no links, addresses or booking numbers.
enum SchemaOrgEvents {
    static func draft(in html: String, calendar: Calendar) -> EventDraft? {
        let pattern = "<script[^>]*application/ld\\+json[^>]*>(.*?)</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let json = MailDates.text(match, 1, html),
                  let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) else { continue }
            for item in items(in: object) {
                if let draft = draft(from: item, calendar: calendar) { return draft }
            }
        }
        return nil
    }

    private static func items(in object: Any) -> [[String: Any]] {
        if let list = object as? [Any] { return list.flatMap { items(in: $0) } }
        guard let item = object as? [String: Any] else { return [] }
        if let graph = item["@graph"] { return items(in: graph) }
        return [item]
    }

    private static func types(of item: [String: Any]) -> [String] {
        if let type = item["@type"] as? String { return [type] }
        return item["@type"] as? [String] ?? []
    }

    private static func draft(from item: [String: Any], calendar: Calendar) -> EventDraft? {
        let types = types(of: item)
        let reserved = item["reservationFor"] as? [String: Any]

        if types.contains("EventReservation"), let reserved { return event(reserved, calendar: calendar) }
        if types.contains("FoodEstablishmentReservation"),
           let start = (item["startTime"] as? String).flatMap({ date($0, calendar: calendar) }) {
            let name = (reserved?["name"] as? String).map { "Table at \($0)" } ?? "Table booking"
            let end = (item["endTime"] as? String).flatMap { date($0, calendar: calendar) }
            return make(name, start: start, end: end)
        }
        if types.contains("FlightReservation"), let reserved,
           let start = (reserved["departureTime"] as? String).flatMap({ date($0, calendar: calendar) }) {
            let airline = (reserved["airline"] as? [String: Any])?["iataCode"] as? String ?? ""
            let number = reserved["flightNumber"] as? String ?? ""
            let from = (reserved["departureAirport"] as? [String: Any])?["iataCode"] as? String
            let to = (reserved["arrivalAirport"] as? [String: Any])?["iataCode"] as? String
            var name = "Flight \(airline)\(number)".trimmingCharacters(in: .whitespaces)
            if let from, let to { name += " \(from) to \(to)" }
            let end = (reserved["arrivalTime"] as? String).flatMap { date($0, calendar: calendar) }
            return make(name, start: start, end: end)
        }
        if types.contains(where: { $0.hasSuffix("Event") }) { return event(item, calendar: calendar) }
        return nil
    }

    private static func event(_ item: [String: Any], calendar: Calendar) -> EventDraft? {
        guard let name = item["name"] as? String,
              let start = (item["startDate"] as? String).flatMap({ date($0, calendar: calendar) }) else { return nil }
        let end = (item["endDate"] as? String).flatMap { date($0, calendar: calendar) }
        return make(name, start: start, end: end)
    }

    private static func make(_ name: String, start: (date: Date, allDay: Bool), end: (date: Date, allDay: Bool)?) -> EventDraft {
        if start.allDay { return EventDraft(title: name, start: start.date, end: start.date, isAllDay: true) }
        let finish = end.map(\.date).flatMap { $0 > start.date ? $0 : nil } ?? start.date.addingTimeInterval(3600)
        return EventDraft(title: name, start: start.date, end: finish)
    }

    /// An ISO 8601 date, with or without a time and zone. A date alone is an all-day event; a time
    /// with no zone is read in the calendar's own zone.
    static func date(_ text: String, calendar: Calendar) -> (date: Date, allDay: Bool)? {
        let text = text.trimmingCharacters(in: .whitespaces)
        if text.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil {
            let parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
            return (date, true)
        }
        let zoned = ISO8601DateFormatter()
        if let date = zoned.date(from: text) { return (date, false) }
        zoned.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = zoned.date(from: text) { return (date, false) }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.calendar = calendar
        local.timeZone = calendar.timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm"] {
            local.dateFormat = format
            if let date = local.date(from: text) { return (date, false) }
        }
        return nil
    }
}
