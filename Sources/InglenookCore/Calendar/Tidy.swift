import Foundation

// Calendar and reminder clean-up. Plain values, so the rules are tested without EventKit and the
// core still builds on Linux. The app copies these out of EventKit for one scan and keeps them in
// memory while the Tidy screen is open; nothing here is written to the vault (rule 6).

/// A calendar or a reminder list, as the Tidy rules see it.
public struct TidyCalendar: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    /// The account it belongs to: iCloud, Google, On My iPhone, Subscribed Calendars.
    public let accountID: String
    public let accountTitle: String
    /// EventKit's `allowsContentModifications`.
    public let allowsChanges: Bool
    public let isImmutable: Bool
    /// A calendar subscribed to from a web address, such as public holidays or a school's term dates.
    public let isSubscribed: Bool
    public let isBirthday: Bool

    public init(id: String, title: String, accountID: String = "", accountTitle: String = "", allowsChanges: Bool = true,
                isImmutable: Bool = false, isSubscribed: Bool = false, isBirthday: Bool = false) {
        self.id = id
        self.title = title
        self.accountID = accountID
        self.accountTitle = accountTitle
        self.allowsChanges = allowsChanges
        self.isImmutable = isImmutable
        self.isSubscribed = isSubscribed
        self.isBirthday = isBirthday
    }

    /// Events or reminders in it may be deleted. Never in a read-only, subscribed, birthday or immutable calendar.
    public var mayChangeContents: Bool { allowsChanges && !isImmutable && !isSubscribed && !isBirthday }
}

public struct TidyEvent: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    public let calendarID: String
    /// Repeats, or is one changed occurrence of an event that repeats. Left alone in the first version.
    public let isRecurring: Bool

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarID: String,
                isRecurring: Bool = false) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.isRecurring = isRecurring
    }
}

public struct TidyReminder: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let listID: String
    public let isCompleted: Bool
    public let completed: Date?
    public let isRecurring: Bool

    public init(id: String, title: String, listID: String, isCompleted: Bool = false, completed: Date? = nil,
                isRecurring: Bool = false) {
        self.id = id
        self.title = title
        self.listID = listID
        self.isCompleted = isCompleted
        self.completed = completed
        self.isRecurring = isRecurring
    }
}

/// Copies of one event: the one kept, and those that may go.
public struct DuplicateEventSet: Sendable, Hashable, Identifiable {
    public let kept: TidyEvent
    public let extras: [TidyEvent]
    public var id: String { kept.id }
}

/// Events at exactly the same times with the same title, once case, accents, punctuation and spacing
/// are set aside. Only copies in calendars Inglenook may change are offered, and one of those is always
/// kept. Recurring events are left out.
public enum DuplicateEvents {
    public static func find(_ events: [TidyEvent], calendars: [TidyCalendar]) -> [DuplicateEventSet] {
        let writable = Set(calendars.filter(\.mayChangeContents).map(\.id))
        let candidates = unique(events).filter { !$0.isRecurring && writable.contains($0.calendarID) }
        let groups = Dictionary(grouping: candidates, by: key)
        return groups.values
            .filter { $0.count > 1 }
            .map { members in
                let ordered = members.sorted { ($0.calendarID, $0.id) < ($1.calendarID, $1.id) }
                return DuplicateEventSet(kept: ordered[0], extras: Array(ordered.dropFirst()))
            }
            .sorted { ($0.kept.start, $0.kept.id) < ($1.kept.start, $1.kept.id) }
    }

    /// "  Swimming  – Ella!" and "swimming ella" match. "Swimming" and "Swimming lesson" don't.
    public static func normalise(_ title: String) -> String {
        // Standard library only, so it reads the same on Linux: split accents off, drop them, keep letters and digits.
        let scalars = title.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }
            .map { $0.properties.isAlphabetic || $0.properties.numericType != nil ? Character($0) : " " }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }

    struct Key: Hashable {
        let title: String
        let start: Int64
        let end: Int64
        let isAllDay: Bool
    }

    static func key(_ event: TidyEvent) -> Key {
        Key(title: normalise(event.title), start: seconds(event.start), end: seconds(event.end), isAllDay: event.isAllDay)
    }

    private static func seconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSinceReferenceDate.rounded()) }
}

/// The scan window: 12 months either side of now. EventKit reads at most four years per query.
public enum TidyWindow {
    public static let months = 12

    public static func range(now: Date, calendar: Calendar = .current) -> (start: Date, end: Date) {
        let start = calendar.date(byAdding: .month, value: -months, to: now) ?? now
        let end = calendar.date(byAdding: .month, value: months, to: now) ?? now
        return (start, end)
    }
}

/// Calendars with nothing in them 12 months either side of now. Never a birthday calendar, a read-only
/// one that isn't subscribed, the default calendar for new events, or the last calendar in an account
/// (iOS refuses that one: error 72). A subscribed calendar is offered; whether iOS lets an app remove it
/// is found out on the phone, and the Tidy screen shows the Settings steps if it doesn't.
public enum StaleCalendars {
    /// - Parameter events: every event in the window, from every calendar.
    public static func find(_ calendars: [TidyCalendar], events: [TidyEvent], defaultCalendarID: String?,
                            now: Date, calendar: Calendar = .current) -> [TidyCalendar] {
        let window = TidyWindow.range(now: now, calendar: calendar)
        let busy = Set(events.filter { $0.end >= window.start && $0.start <= window.end }.map(\.calendarID))
        return removable(calendars, defaultID: defaultCalendarID).filter { !busy.contains($0.id) }
    }

    /// The calendars or lists a tidy may remove at all, whatever is in them.
    static func removable(_ calendars: [TidyCalendar], defaultID: String?) -> [TidyCalendar] {
        let all = unique(calendars)
        let perAccount = Dictionary(grouping: all.filter(\.mayChangeContents), by: \.accountID).mapValues(\.count)
        return all
            .filter { item in
                guard !item.isBirthday, item.id != defaultID else { return false }
                if item.isSubscribed { return true }
                return item.mayChangeContents && (perAccount[item.accountID] ?? 0) > 1
            }
            .sorted { ($0.accountTitle, $0.title, $0.id) < ($1.accountTitle, $1.title, $1.id) }
    }
}

/// Reminders ticked off more than 12 months ago, in lists Inglenook may change. Repeating ones are left out.
public enum OldCompletedReminders {
    public static let months = 12

    public static func find(_ reminders: [TidyReminder], lists: [TidyCalendar], now: Date,
                            calendar: Calendar = .current) -> [TidyReminder] {
        let cutoff = calendar.date(byAdding: .month, value: -months, to: now) ?? now
        let writable = Set(lists.filter(\.mayChangeContents).map(\.id))
        return unique(reminders)
            .filter { $0.isCompleted && !$0.isRecurring && writable.contains($0.listID) && ($0.completed.map { $0 < cutoff } ?? false) }
            .sorted { ($0.completed ?? .distantPast, $0.id) < ($1.completed ?? .distantPast, $1.id) }
    }
}

/// Reminder lists with nothing in them, open or ticked off. Never the default list or an account's last one.
public enum EmptyLists {
    /// - Parameter reminders: every reminder on the device, open and completed.
    public static func find(_ lists: [TidyCalendar], reminders: [TidyReminder], defaultListID: String?) -> [TidyCalendar] {
        let used = Set(reminders.map(\.listID))
        return StaleCalendars.removable(lists, defaultID: defaultListID).filter { !$0.isSubscribed && !used.contains($0.id) }
    }
}

/// How many there are, shown before and after a tidy.
public struct TidyCounts: Sendable, Hashable {
    /// Events 12 months either side of now.
    public var events: Int
    public var calendars: Int
    public var completedReminders: Int
    public var lists: Int

    public init(events: Int = 0, calendars: Int = 0, completedReminders: Int = 0, lists: Int = 0) {
        self.events = events
        self.calendars = calendars
        self.completedReminders = completedReminders
        self.lists = lists
    }
}

/// Everything the device's calendars and reminders hold, as plain values for one scan.
public struct TidyLibrary: Sendable, Hashable {
    public var calendars: [TidyCalendar]
    /// Events 12 months either side of the scan.
    public var events: [TidyEvent]
    public var lists: [TidyCalendar]
    /// Every reminder, open and completed.
    public var reminders: [TidyReminder]
    public var defaultCalendarID: String?
    public var defaultListID: String?

    public init(calendars: [TidyCalendar] = [], events: [TidyEvent] = [], lists: [TidyCalendar] = [],
                reminders: [TidyReminder] = [], defaultCalendarID: String? = nil, defaultListID: String? = nil) {
        self.calendars = calendars
        self.events = events
        self.lists = lists
        self.reminders = reminders
        self.defaultCalendarID = defaultCalendarID
        self.defaultListID = defaultListID
    }

    public var counts: TidyCounts {
        TidyCounts(events: events.count, calendars: calendars.count,
                   completedReminders: reminders.filter(\.isCompleted).count, lists: lists.count)
    }
}

/// What a scan found. Held in memory while the Tidy screen is open.
public struct TidyFindings: Sendable, Hashable {
    public var duplicates: [DuplicateEventSet] = []
    public var staleCalendars: [TidyCalendar] = []
    public var oldReminders: [TidyReminder] = []
    public var emptyLists: [TidyCalendar] = []
    public var counts = TidyCounts()

    public init(duplicates: [DuplicateEventSet] = [], staleCalendars: [TidyCalendar] = [], oldReminders: [TidyReminder] = [],
                emptyLists: [TidyCalendar] = [], counts: TidyCounts = TidyCounts()) {
        self.duplicates = duplicates
        self.staleCalendars = staleCalendars
        self.oldReminders = oldReminders
        self.emptyLists = emptyLists
        self.counts = counts
    }

    public var duplicateExtras: [TidyEvent] { duplicates.flatMap(\.extras) }
    public var isEmpty: Bool { duplicates.isEmpty && staleCalendars.isEmpty && oldReminders.isEmpty && emptyLists.isEmpty }
}

public enum TidyRules {
    public static func findings(in library: TidyLibrary, now: Date, calendar: Calendar = .current) -> TidyFindings {
        TidyFindings(
            duplicates: DuplicateEvents.find(library.events, calendars: library.calendars),
            staleCalendars: StaleCalendars.find(library.calendars, events: library.events,
                                                defaultCalendarID: library.defaultCalendarID, now: now, calendar: calendar),
            oldReminders: OldCompletedReminders.find(library.reminders, lists: library.lists, now: now, calendar: calendar),
            emptyLists: EmptyLists.find(library.lists, reminders: library.reminders, defaultListID: library.defaultListID),
            counts: library.counts)
    }

    /// Checks `calendar.deleteMany`, from the Tidy screen or a brain: only events in calendars Inglenook may
    /// change, and none that repeat. Returns the ids that may go, in the order asked, and how many were held back.
    public static func checkEventDelete(_ requested: [String], events: [TidyEvent],
                                        calendars: [TidyCalendar]) -> (allowed: [String], heldBack: Int) {
        let writable = Set(calendars.filter(\.mayChangeContents).map(\.id))
        let byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return check(requested) { id in
            byID[id].map { !$0.isRecurring && writable.contains($0.calendarID) } ?? false
        }
    }

    /// Checks `reminders.deleteMany`: only reminders in lists Inglenook may change, and none that repeat.
    public static func checkReminderDelete(_ requested: [String], reminders: [TidyReminder],
                                           lists: [TidyCalendar]) -> (allowed: [String], heldBack: Int) {
        let writable = Set(lists.filter(\.mayChangeContents).map(\.id))
        let byID = Dictionary(reminders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return check(requested) { id in
            byID[id].map { !$0.isRecurring && writable.contains($0.listID) } ?? false
        }
    }

    /// Checks `calendar.deleteCalendars` and `reminders.deleteLists`: only what this scan offers, so a calendar
    /// with events in it, or a list with reminders in it, is never removed.
    public static func checkRemoval(_ requested: [String], offered: [TidyCalendar]) -> (allowed: [String], heldBack: Int) {
        let ids = Set(offered.map(\.id))
        return check(requested) { ids.contains($0) }
    }

    private static func check(_ requested: [String], allows: (String) -> Bool) -> (allowed: [String], heldBack: Int) {
        var asked: [String] = []
        for id in requested where !asked.contains(id) { asked.append(id) }
        let allowed = asked.filter(allows)
        return (allowed, asked.count - allowed.count)
    }

    public static func count(_ count: Int, _ one: String, _ many: String) -> String {
        "\(count) \(count == 1 ? one : many)"
    }

    /// Splits "a, b,c" into ids, as the brain sends them.
    public static func ids(_ text: String?) -> [String] {
        (text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

private func unique<T: Identifiable>(_ items: [T]) -> [T] where T.ID == String {
    var seen = Set<String>()
    return items.filter { seen.insert($0.id).inserted }
}
