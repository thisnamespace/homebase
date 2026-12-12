import Foundation

/// How much of the family's day may show outside Inglenook's own lock: in the morning
/// notification, on the widget, and when Siri reads the briefing. Starts off.
public enum BriefingLevel: String, Codable, Sendable, CaseIterable {
    /// Nothing sits outside the lock.
    case off
    /// Counts only, such as "3 events, 1 clash". No titles or names.
    case summary
    /// Titles, times and names.
    case details

    public var label: String {
        switch self {
        case .off: "Off"
        case .summary: "Counts only"
        case .details: "Titles, times and names"
        }
    }
}

/// The user's choice, kept in the vault.
public struct BriefingSettings: Codable, Sendable, Hashable {
    public var level: BriefingLevel
    public var hour: Int
    public var minute: Int

    public init(level: BriefingLevel = .off, hour: Int = 7, minute: Int = 0) {
        self.level = level
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    public static let off = BriefingSettings()
}

/// The only Inglenook data kept outside the encrypted vault, so the widget and Siri can work
/// while Inglenook is locked. It holds no events. At `.summary` it holds no names either.
public struct LockScreenSettings: Codable, Sendable, Equatable {
    public var level: BriefingLevel
    public var hour: Int
    public var minute: Int
    /// Calendar identifier to person. Real names at `.details`; opaque numbers at `.summary`,
    /// which is enough to count clashes without saying whose they are.
    public var personTags: [String: String]
    /// Whether Reminders are switched on in Inglenook, so Siri may say what's left to do.
    public var remindersReadable: Bool
    /// Present only while new-clash nudges are on, for the background check: the opaque keys
    /// of clashes already seen, and the nudges it scheduled. No titles, names or times in the clear.
    public var clashNudges: NudgeHistory?

    public init(level: BriefingLevel = .off, hour: Int = 7, minute: Int = 0, personTags: [String: String] = [:],
                remindersReadable: Bool = false, clashNudges: NudgeHistory? = nil) {
        self.level = level
        self.hour = hour
        self.minute = minute
        self.personTags = personTags
        self.remindersReadable = remindersReadable
        self.clashNudges = clashNudges
    }

    // A file saved before `remindersReadable` existed still loads, with reminders kept private.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        level = try c.decode(BriefingLevel.self, forKey: .level)
        hour = try c.decode(Int.self, forKey: .hour)
        minute = try c.decode(Int.self, forKey: .minute)
        personTags = try c.decode([String: String].self, forKey: .personTags)
        remindersReadable = try c.decodeIfPresent(Bool.self, forKey: .remindersReadable) ?? false
        clashNudges = try c.decodeIfPresent(NudgeHistory.self, forKey: .clashNudges)
    }

    public static let off = LockScreenSettings()

    /// Cuts the vault's settings down to what this level allows outside the lock.
    /// With Calendars switched off in Inglenook, the result is always off.
    public static func make(briefing: BriefingSettings, calendarReadable: Bool, personTags: [String: String],
                            remindersReadable: Bool = false, clashNudges: NudgeHistory? = nil) -> LockScreenSettings {
        guard calendarReadable else { return .off }
        let tags: [String: String]
        switch briefing.level {
        case .off:
            return .off
        case .summary:
            let names = Array(Set(personTags.values)).sorted()
            var numbers: [String: String] = [:]
            for (index, name) in names.enumerated() { numbers[name] = String(index + 1) }
            tags = personTags.mapValues { numbers[$0] ?? "0" }
        case .details:
            tags = personTags
        }
        return LockScreenSettings(level: briefing.level, hour: briefing.hour, minute: briefing.minute, personTags: tags,
                                  remindersReadable: remindersReadable, clashNudges: clashNudges)
    }
}

/// One day's briefing as text: a title and a few lines.
public struct Briefing: Sendable, Equatable {
    public var title: String
    public var lines: [String]

    public init(title: String, lines: [String]) {
        self.title = title
        self.lines = lines
    }

    public var body: String { lines.joined(separator: "\n") }

    /// For Siri to read out.
    public var spoken: String { ([title] + lines).joined(separator: ". ") + "." }
}

public enum BriefingBuilder {
    public static let maxEventLines = 6
    public static let maxClashLines = 2
    public static let maxTitleLength = 60

    /// The briefing for `day`, or nil when the level is off. Plain code, no AI.
    public static func build(for day: Date, events: [FamilyEvent], level: BriefingLevel, calendar: Calendar) -> Briefing? {
        guard level != .off else { return nil }
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }

        let todays = events
            .filter { $0.start < end && $0.end > start }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.id) }
        let clashes = ClashDetector.clashes(in: todays)

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        let title = formatter.string(from: start)

        guard !todays.isEmpty else { return Briefing(title: title, lines: ["Nothing on."]) }

        var lines: [String] = []
        switch level {
        case .off:
            return nil
        case .summary:
            var line = todays.count == 1 ? "1 event" : "\(todays.count) events"
            if let first = todays.first(where: { !$0.isAllDay && $0.start >= start }) {
                line += ", the first at \(time(first.start, calendar))"
            }
            lines.append(line)
            if !clashes.isEmpty { lines.append(clashes.count == 1 ? "1 clash" : "\(clashes.count) clashes") }
        case .details:
            for event in todays.prefix(maxEventLines) {
                let when: String
                if event.isAllDay {
                    when = "All day"
                } else if event.start < start {
                    when = "Until \(time(event.end, calendar))"
                } else {
                    when = time(event.start, calendar)
                }
                var line = "\(when) \(short(event.title))"
                if let person = event.person, !person.isEmpty { line += " (\(short(person)))" }
                lines.append(line)
            }
            if todays.count > maxEventLines { lines.append("and \(todays.count - maxEventLines) more") }
            for clash in clashes.prefix(maxClashLines) {
                lines.append("Clash: \(short(clash.person)) has \(short(clash.first.title)) and \(short(clash.second.title)) at the same time")
            }
        }
        return Briefing(title: title, lines: lines)
    }

    static func time(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        return (hour < 10 ? "0" : "") + String(hour) + ":" + (minute < 10 ? "0" : "") + String(minute)
    }

    /// One line, capped, so a long or multi-line calendar title can't flood a notification.
    static func short(_ text: String) -> String {
        let oneLine = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return oneLine.count > maxTitleLength ? String(oneLine.prefix(maxTitleLength - 1)) + "…" : oneLine
    }
}
