import Foundation

/// What the home screen widget shows: today's date and all-day events on the left, and on the
/// right the rest of today, or tomorrow once today's timed events are over. Plain code, no AI.
///
/// At `.summary` the two item lists are always empty, so a view can't show a title or a name
/// by mistake: the counts are all there is.
public struct WidgetBoard: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        /// "15:00 – 16:00", "Until 09:30", "From 22:00" or "All day".
        public var time: String
        public var person: String?
        public var calendarID: String
        public var isAllDay: Bool
        /// True when the same person has another listed event at the same time.
        public var clashes: Bool

        public init(id: String, title: String, time: String, person: String? = nil, calendarID: String = "",
                    isAllDay: Bool = false, clashes: Bool = false) {
            self.id = id
            self.title = title
            self.time = time
            self.person = person
            self.calendarID = calendarID
            self.isAllDay = isAllDay
            self.clashes = clashes
        }
    }

    /// `.summary` or `.details`. A board is never built at `.off`.
    public var level: BriefingLevel
    /// Today, such as "Tuesday".
    public var weekday: String
    /// Today's day of the month, such as "8".
    public var dayNumber: String
    /// True when the right-hand side is about tomorrow.
    public var showsTomorrow: Bool
    /// Events on the day the right-hand side is about.
    public var eventCount: Int
    /// Clashes among the events still to come on that day.
    public var clashCount: Int
    /// "Now until 18:00", "Next at 17:00" or, for tomorrow, "First at 09:05".
    public var nextNote: String?
    /// Set when there is nothing left to list: "Nothing on today", "Nothing else today"
    /// or "No more events today".
    public var emptyNote: String?
    /// Today's all-day events. Empty at `.summary`.
    public var allDay: [Item]
    /// The right-hand list, in order. Empty at `.summary`.
    public var listed: [Item]
    /// Events left out of `listed` because of the cap.
    public var more: Int

    public init(level: BriefingLevel, weekday: String, dayNumber: String, showsTomorrow: Bool = false, eventCount: Int = 0,
                clashCount: Int = 0, nextNote: String? = nil, emptyNote: String? = nil, allDay: [Item] = [],
                listed: [Item] = [], more: Int = 0) {
        self.level = level
        self.weekday = weekday
        self.dayNumber = dayNumber
        self.showsTomorrow = showsTomorrow
        self.eventCount = eventCount
        self.clashCount = clashCount
        self.nextNote = nextNote
        self.emptyNote = emptyNote
        self.allDay = allDay
        self.listed = listed
        self.more = more
    }
}

public enum WidgetBoardBuilder {
    public static let maxListed = 8
    public static let maxAllDay = 4

    /// The board at `now`, or nil when the level is off. `events` should cover today and tomorrow.
    public static func build(now: Date, events: [FamilyEvent], level: BriefingLevel, calendar: Calendar) -> WidgetBoard? {
        guard level != .off else { return nil }
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let dayAfter = calendar.date(byAdding: .day, value: 2, to: today) else { return nil }

        let todays = inOrder(events.filter { $0.start < tomorrow && $0.end > today })
        let tomorrows = inOrder(events.filter { $0.start < dayAfter && $0.end > tomorrow })
        // Timed events that haven't finished yet.
        let remaining = todays.filter { !$0.isAllDay && $0.end > now }
        // Like Apple's Calendar widget: once today is done, look ahead to tomorrow.
        let showsTomorrow = remaining.isEmpty && !tomorrows.isEmpty

        let dayStart = showsTomorrow ? tomorrow : today
        let dayEnd = showsTomorrow ? dayAfter : tomorrow
        let listedEvents = showsTomorrow ? tomorrows : remaining
        let clashes = ClashDetector.clashes(in: listedEvents)
        let clashing = Set(clashes.flatMap { [$0.first.id, $0.second.id] })

        let timed = listedEvents.filter { !$0.isAllDay }
        var nextNote: String?
        if showsTomorrow {
            if let first = timed.first(where: { $0.start >= dayStart }) {
                nextNote = "First at \(BriefingBuilder.time(first.start, calendar))"
            }
        } else if let current = timed.first(where: { $0.start <= now }) {
            nextNote = "Now until \(BriefingBuilder.time(current.end, calendar))"
        } else if let next = timed.first {
            nextNote = "Next at \(BriefingBuilder.time(next.start, calendar))"
        }

        var emptyNote: String?
        if listedEvents.isEmpty {
            if todays.isEmpty {
                emptyNote = "Nothing on today"
            } else if todays.allSatisfy(\.isAllDay) {
                emptyNote = "Nothing else today"
            } else {
                emptyNote = "No more events today"
            }
        }

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE"

        var board = WidgetBoard(
            level: level,
            weekday: formatter.string(from: today),
            dayNumber: String(calendar.component(.day, from: today)),
            showsTomorrow: showsTomorrow,
            eventCount: (showsTomorrow ? tomorrows : todays).count,
            clashCount: clashes.count,
            nextNote: nextNote,
            emptyNote: emptyNote)

        // Titles and names leave this function only at `.details`.
        if level == .details {
            board.allDay = todays.filter(\.isAllDay).prefix(maxAllDay).map {
                item($0, dayStart: today, dayEnd: tomorrow, clashing: [], calendar: calendar)
            }
            board.listed = listedEvents.prefix(maxListed).map {
                item($0, dayStart: dayStart, dayEnd: dayEnd, clashing: clashing, calendar: calendar)
            }
            board.more = max(0, listedEvents.count - maxListed)
        }
        return board
    }

    /// When the board will next change by itself: each time a timed event today finishes.
    /// The widget asks for these so a finished event drops off without a reload.
    public static func changeDates(now: Date, until: Date, events: [FamilyEvent], calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return [] }
        let ends = events
            .filter { !$0.isAllDay && $0.start < tomorrow && $0.end > now && $0.end <= until }
            .map(\.end)
        return Array(Set(ends)).sorted()
    }

    static func inOrder(_ events: [FamilyEvent]) -> [FamilyEvent] {
        events.sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.id) }
    }

    static func item(_ event: FamilyEvent, dayStart: Date, dayEnd: Date, clashing: Set<String>, calendar: Calendar) -> WidgetBoard.Item {
        let time: String
        if event.isAllDay || (event.start <= dayStart && event.end >= dayEnd) {
            time = "All day"
        } else if event.start < dayStart {
            time = "Until \(BriefingBuilder.time(event.end, calendar))"
        } else if event.end > dayEnd {
            time = "From \(BriefingBuilder.time(event.start, calendar))"
        } else {
            time = "\(BriefingBuilder.time(event.start, calendar)) – \(BriefingBuilder.time(event.end, calendar))"
        }
        let person = event.person.map(BriefingBuilder.short).flatMap { $0.isEmpty ? nil : $0 }
        return WidgetBoard.Item(
            id: event.id,
            title: BriefingBuilder.short(event.title),
            time: time,
            person: person,
            calendarID: event.calendarID,
            isAllDay: event.isAllDay,
            clashes: clashing.contains(event.id))
    }
}
