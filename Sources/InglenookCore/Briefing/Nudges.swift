import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// The kinds of nudge Inglenook can send. Each has its own switch, and every one starts off.
public enum NudgeKind: String, Codable, Sendable, CaseIterable {
    /// A clash that wasn't there at the last refresh.
    case newClash
    /// Chores past their due date, at most once each morning.
    case choresOverdue
    /// A birthday in the next few days with nothing else planned that day.
    case birthday

    public var label: String {
        switch self {
        case .newClash: "New clashes"
        case .choresOverdue: "Chores overdue"
        case .birthday: "Birthdays with nothing planned"
        }
    }
}

/// The user's nudge switches, kept in the vault. All off by default.
public struct NudgeSettings: Codable, Sendable, Hashable {
    public var newClash: Bool
    public var choresOverdue: Bool
    public var birthday: Bool

    public init(newClash: Bool = false, choresOverdue: Bool = false, birthday: Bool = false) {
        self.newClash = newClash
        self.choresOverdue = choresOverdue
        self.birthday = birthday
    }

    /// A file saved before a switch existed still loads, with that switch off.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        newClash = try c.decodeIfPresent(Bool.self, forKey: .newClash) ?? false
        choresOverdue = try c.decodeIfPresent(Bool.self, forKey: .choresOverdue) ?? false
        birthday = try c.decodeIfPresent(Bool.self, forKey: .birthday) ?? false
    }

    public static let off = NudgeSettings()

    public func isOn(_ kind: NudgeKind) -> Bool {
        switch kind {
        case .newClash: newClash
        case .choresOverdue: choresOverdue
        case .birthday: birthday
        }
    }

    public mutating func set(_ kind: NudgeKind, _ on: Bool) {
        switch kind {
        case .newClash: newClash = on
        case .choresOverdue: choresOverdue = on
        case .birthday: birthday = on
        }
    }

    public var anyOn: Bool { NudgeKind.allCases.contains { isOn($0) } }
}

/// What Inglenook remembers so a nudge is never sent twice. Only opaque keys (hashes of
/// identifiers and dates) and times: no titles, names or calendar contents (rule 6).
public struct NudgeHistory: Codable, Sendable, Equatable {
    /// Keys of the clashes seen at the last refresh. Nil until new-clash nudges are on, so
    /// switching them on doesn't nudge about every clash already in the calendar.
    public var knownClashes: [String]?
    /// Each nudge's key and when it fires. Once that time has passed, it counts as sent.
    public var scheduled: [String: Date]

    public init(knownClashes: [String]? = nil, scheduled: [String: Date] = [:]) {
        self.knownClashes = knownClashes
        self.scheduled = scheduled
    }

    // Stored as "clashKeys" since clash keys stopped including the person, so that the
    // background check, which knows people only as numbers at Counts only, makes the same keys.
    // A history saved with the older keys loads with none known, and quietly starts again.
    enum CodingKeys: String, CodingKey {
        case knownClashes = "clashKeys"
        case scheduled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        knownClashes = try c.decodeIfPresent([String].self, forKey: .knownClashes)
        scheduled = try c.decodeIfPresent([String: Date].self, forKey: .scheduled) ?? [:]
    }

    public static let empty = NudgeHistory()

    /// The part the background check may keep outside the vault: the keys of the clashes
    /// already seen. Opaque hashes only, and nothing about chores or birthdays.
    public var lockScreenCopy: NudgeHistory {
        NudgeHistory(knownClashes: knownClashes, scheduled: [:])
    }

    /// Adds the nudges the background check scheduled while Inglenook was locked, so the
    /// foreground counts them as sent, or reschedules them if they haven't fired yet.
    public func absorbing(_ outside: NudgeHistory?) -> NudgeHistory {
        guard let outside else { return self }
        var merged = self
        for (key, fire) in outside.scheduled where merged.scheduled[key] == nil {
            merged.scheduled[key] = fire
        }
        return merged
    }
}

/// One nudge, worded at the briefing level, ready to hand to the notification centre.
public struct Nudge: Sendable, Equatable, Identifiable {
    /// Opaque: a hash of identifiers and a date. Also the notification's identifier.
    public var key: String
    public var kind: NudgeKind
    public var fire: Date
    public var title: String
    public var body: String

    public var id: String { key }
}

public struct NudgePlan: Sendable, Equatable {
    /// The nudges to schedule now, replacing any scheduled before.
    public var nudges: [Nudge]
    /// The history to keep in the vault.
    public var history: NudgeHistory
}

/// Decides which nudges are due and words them. Plain code, no AI. Every nudge arrives at the
/// morning notification time, so none comes in the middle of the night, and none is sent with
/// the briefing level off.
public enum NudgeBuilder {
    /// How far ahead a birthday counts: the morning it arrives and this many days after.
    public static let birthdayDaysAhead = 3
    public static let maxClashNudges = 3
    public static let maxBirthdayNudges = 3
    public static let maxChoreLines = 3
    /// Sent keys older than this are forgotten. Every key includes a date, so it can't come round again.
    public static let keepDays = 35

    public static func plan(now: Date, settings: NudgeSettings, briefing: BriefingSettings,
                            events: [FamilyEvent], reminders: [FamilyReminder], birthdayCalendarIDs: Set<String> = [],
                            history: NudgeHistory, calendar: Calendar) -> NudgePlan {
        let oldest = now.addingTimeInterval(-Double(keepDays) * 86_400)
        let sent = history.scheduled.filter { $0.value <= now && $0.value > oldest }
        let pending = history.scheduled.filter { $0.value > now }

        guard briefing.level != .off, settings.anyOn,
              let fire = nextMorning(after: now, hour: briefing.hour, minute: briefing.minute, calendar: calendar) else {
            return NudgePlan(nudges: [], history: NudgeHistory(knownClashes: nil, scheduled: sent))
        }

        var nudges: [Nudge] = []
        var knownClashes: [String]?

        if settings.newClash {
            let clashes = ClashDetector.clashes(in: events)
            let keyed = clashes.map { (key: clashKey($0), clash: $0) }
            if let known = history.knownClashes.map(Set.init) {
                let due = keyed.filter { item in
                    (!known.contains(item.key) || pending[item.key] != nil)
                        && sent[item.key] == nil
                        && item.clash.second.start > fire
                }
                for item in due.prefix(maxClashNudges) {
                    nudges.append(clashNudge(item.clash, key: item.key, fire: fire, level: briefing.level, calendar: calendar))
                }
            }
            knownClashes = keyed.map(\.key).sorted()
        }

        if settings.choresOverdue, let nudge = choresNudge(fire: fire, reminders: reminders, level: briefing.level,
                                                            sent: sent, calendar: calendar) {
            nudges.append(nudge)
        }

        if settings.birthday {
            nudges += birthdayNudges(fire: fire, events: events, birthdayCalendarIDs: birthdayCalendarIDs,
                                     level: briefing.level, sent: sent, calendar: calendar)
        }

        var scheduled = sent
        for nudge in nudges { scheduled[nudge.key] = nudge.fire }
        return NudgePlan(nudges: nudges, history: NudgeHistory(knownClashes: knownClashes, scheduled: scheduled))
    }

    /// The check run in the background while Inglenook is locked. It has only what the lock
    /// screen may hold: the briefing level and time, the person tags at that level, and the
    /// opaque keys of clashes already seen. It returns only clashes not seen before, worded at
    /// the briefing level, and the keys to keep. Nil when the briefing or new-clash nudges are off.
    public static func background(now: Date, lockScreen: LockScreenSettings, events: [FamilyEvent],
                                  calendar: Calendar) -> NudgePlan? {
        guard lockScreen.level != .off, let history = lockScreen.clashNudges else { return nil }
        let result = plan(now: now, settings: NudgeSettings(newClash: true),
                          briefing: BriefingSettings(level: lockScreen.level, hour: lockScreen.hour, minute: lockScreen.minute),
                          events: events, reminders: [], history: history, calendar: calendar)
        // A nudge this check scheduled on an earlier run is already with iOS.
        let fresh = result.nudges.filter { history.scheduled[$0.key] == nil }
        return NudgePlan(nudges: fresh, history: result.history)
    }

    /// Today at the briefing time if that's still ahead, otherwise tomorrow.
    static func nextMorning(after now: Date, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        for offset in 0...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { continue }
            if fire > now { return fire }
        }
        return nil
    }

    // MARK: Clashes

    /// Leaves out the person: each event belongs to one calendar, so to one person, and the
    /// background check knows people only as numbers at Counts only.
    static func clashKey(_ clash: Clash) -> String {
        key("clash", clash.first.id, clash.second.id,
            String(Int(clash.first.start.timeIntervalSince1970)), String(Int(clash.second.start.timeIntervalSince1970)))
    }

    static func clashNudge(_ clash: Clash, key: String, fire: Date, level: BriefingLevel, calendar: Calendar) -> Nudge {
        let day = dayName(clash.second.start, calendar)
        let body: String
        switch level {
        case .details:
            body = "\(BriefingBuilder.short(clash.person)) has \(BriefingBuilder.short(clash.first.title)) and "
                + "\(BriefingBuilder.short(clash.second.title)) at the same time on \(day)."
        case .summary, .off:
            body = "A new clash on \(day), at \(BriefingBuilder.time(clash.second.start, calendar))."
        }
        return Nudge(key: key, kind: .newClash, fire: fire, title: "New clash", body: body)
    }

    // MARK: Chores

    static func choresNudge(fire: Date, reminders: [FamilyReminder], level: BriefingLevel,
                            sent: [String: Date], calendar: Calendar) -> Nudge? {
        let key = key("chores", stamp(fire, calendar))
        guard sent[key] == nil else { return nil }
        let chores = reminders.filter(\.isChore)
        let overdue = ToDoBoardBuilder.build(now: fire, reminders: chores, calendar: calendar).items(.overdue)
        guard !overdue.isEmpty else { return nil }
        let body: String
        switch level {
        case .details:
            var lines = overdue.prefix(maxChoreLines).map { chore in
                var line = BriefingBuilder.short(chore.title)
                if let person = chore.person, !person.isEmpty { line += " (\(BriefingBuilder.short(person)))" }
                return line
            }
            if overdue.count > maxChoreLines { lines.append("and \(overdue.count - maxChoreLines) more") }
            body = lines.joined(separator: "\n")
        case .summary, .off:
            body = overdue.count == 1 ? "1 chore overdue" : "\(overdue.count) chores overdue"
        }
        return Nudge(key: key, kind: .choresOverdue, fire: fire, title: "Chores overdue", body: body)
    }

    // MARK: Birthdays

    /// An event from a birthday calendar, or an all-day event with "birthday" in its title.
    public static func isBirthday(_ event: FamilyEvent, birthdayCalendarIDs: Set<String>) -> Bool {
        birthdayCalendarIDs.contains(event.calendarID) || (event.isAllDay && event.title.lowercased().contains("birthday"))
    }

    static func birthdayNudges(fire: Date, events: [FamilyEvent], birthdayCalendarIDs: Set<String>, level: BriefingLevel,
                               sent: [String: Date], calendar: Calendar) -> [Nudge] {
        let fireDay = calendar.startOfDay(for: fire)
        var nudges: [Nudge] = []
        for offset in 0...birthdayDaysAhead {
            guard let start = calendar.date(byAdding: .day, value: offset, to: fireDay),
                  let end = calendar.date(byAdding: .day, value: 1, to: start) else { continue }
            let onDay = events.filter { $0.start < end && $0.end > start }
            let birthdays = onDay.filter { isBirthday($0, birthdayCalendarIDs: birthdayCalendarIDs) }
            guard !birthdays.isEmpty, birthdays.count == onDay.count else { continue }
            for event in birthdays.sorted(by: { $0.id < $1.id }) {
                let key = key("birthday", event.id, stamp(start, calendar))
                guard sent[key] == nil else { continue }
                let when = offset == 0 ? "today" : "on \(dayName(start, calendar))"
                let body: String
                switch level {
                case .details:
                    body = "\(BriefingBuilder.short(event.title)) is \(when), with nothing else planned that day."
                case .summary, .off:
                    body = "A birthday \(when), with nothing else planned that day."
                }
                nudges.append(Nudge(key: key, kind: .birthday, fire: fire, title: "Birthday coming up", body: body))
            }
        }
        return Array(nudges.prefix(maxBirthdayNudges))
    }

    // MARK: Helpers

    /// A one-way hash, so the vault never holds the identifiers or names that went into it.
    static func key(_ parts: String...) -> String {
        let digest = SHA256.hash(data: Data(parts.joined(separator: "\u{1F}").utf8))
        return digest.prefix(16).map { byte in
            let hex = String(byte, radix: 16)
            return byte < 16 ? "0" + hex : hex
        }.joined()
    }

    static func stamp(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    static func dayName(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: date)
    }
}
