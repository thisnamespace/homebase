import Foundation

/// How often a reminder comes round again. A chore is a reminder that repeats.
public enum ReminderRepeat: String, Codable, Sendable, CaseIterable {
    case never, daily, weekly, fortnightly, monthly, yearly
    /// A rule Inglenook doesn't offer itself, such as "the first Monday of the month". Kept as it is.
    case other

    public var label: String {
        switch self {
        case .never: "Never"
        case .daily: "Every day"
        case .weekly: "Every week"
        case .fortnightly: "Every 2 weeks"
        case .monthly: "Every month"
        case .yearly: "Every year"
        case .other: "Repeats"
        }
    }

    /// The choices the form offers.
    public static let choices: [ReminderRepeat] = [.never, .daily, .weekly, .fortnightly, .monthly, .yearly]
}

/// A reminder as Inglenook sees it, copied out of the device's Reminders for the moment it's
/// needed. Inglenook never stores these.
public struct FamilyReminder: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var due: Date?
    /// False when the reminder is due on a day with no time.
    public var dueHasTime: Bool
    public var listID: String
    public var listTitle: String
    /// The family member this belongs to, from the list's person tag.
    public var person: String?
    public var repeats: ReminderRepeat
    public var isDone: Bool
    public var completed: Date?

    public init(id: String, title: String, due: Date? = nil, dueHasTime: Bool = false, listID: String,
                listTitle: String = "", person: String? = nil, repeats: ReminderRepeat = .never,
                isDone: Bool = false, completed: Date? = nil) {
        self.id = id
        self.title = title
        self.due = due
        self.dueHasTime = dueHasTime
        self.listID = listID
        self.listTitle = listTitle
        self.person = person
        self.repeats = repeats
        self.isDone = isDone
        self.completed = completed
    }

    public var isChore: Bool { repeats != .never }
}

/// A reminder the user is adding or changing by hand. No AI is involved anywhere in this file.
public struct ReminderDraft: Sendable, Equatable {
    public static let maxTitleLength = 120

    public var title: String
    public var due: Date?
    public var dueHasTime: Bool
    public var repeats: ReminderRepeat

    public init(title: String, due: Date? = nil, dueHasTime: Bool = false, repeats: ReminderRepeat = .never) {
        self.title = title
        self.due = due
        self.dueHasTime = dueHasTime
        self.repeats = repeats
    }

    /// One line, trimmed and capped.
    public var cleanTitle: String {
        let oneLine = title.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return String(oneLine.prefix(ReminderDraft.maxTitleLength))
    }

    /// Reasons it can't be saved yet. Empty means it can.
    public var problems: [String] {
        var problems: [String] = []
        if cleanTitle.isEmpty { problems.append("Give it a title.") }
        if repeats != .never && due == nil { problems.append("Something that repeats needs a first date.") }
        return problems
    }
}

/// The To do screen: open reminders sorted into sections, then what was ticked off today.
public struct ToDoBoard: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case overdue, today, week, later, undated, done

        public var title: String {
            switch self {
            case .overdue: "Overdue"
            case .today: "Today"
            case .week: "Next 7 days"
            case .later: "Later"
            case .undated: "No date"
            case .done: "Done today"
            }
        }
    }

    public struct Section: Sendable, Equatable, Identifiable {
        public var kind: Kind
        public var items: [FamilyReminder]
        public var id: String { kind.rawValue }
    }

    /// Only sections with something in them, in the order of `Kind.allCases`.
    public var sections: [Section]

    public func items(_ kind: Kind) -> [FamilyReminder] {
        sections.first { $0.kind == kind }?.items ?? []
    }

    public var openCount: Int { sections.filter { $0.kind != .done }.reduce(0) { $0 + $1.items.count } }
    public var overdueCount: Int { items(.overdue).count }
}

public enum ToDoBoardBuilder {
    /// The name used for lists that aren't tagged with a family member.
    public static let everyone = "Everyone"

    /// - Parameter person: a family member's name to show only theirs, `everyone` for untagged
    ///   lists only, or nil for the lot.
    public static func build(now: Date, reminders: [FamilyReminder], person: String? = nil, calendar: Calendar) -> ToDoBoard {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let weekEnd = calendar.date(byAdding: .day, value: 8, to: today) ?? now

        let mine = reminders.filter { reminder in
            guard let person else { return true }
            if person == everyone { return reminder.person == nil }
            return reminder.person?.caseInsensitiveCompare(person) == .orderedSame
        }

        var groups: [ToDoBoard.Kind: [FamilyReminder]] = [:]
        for reminder in mine {
            // No section means hidden: something ticked off before today.
            guard let kind = section(for: reminder, now: now, today: today, tomorrow: tomorrow, weekEnd: weekEnd) else { continue }
            groups[kind, default: []].append(reminder)
        }
        let sections = ToDoBoard.Kind.allCases.compactMap { kind -> ToDoBoard.Section? in
            guard let items = groups[kind], !items.isEmpty else { return nil }
            return ToDoBoard.Section(kind: kind, items: kind == .done ? newestFirst(items) : inOrder(items))
        }
        return ToDoBoard(sections: sections)
    }

    static func section(for reminder: FamilyReminder, now: Date, today: Date, tomorrow: Date, weekEnd: Date) -> ToDoBoard.Kind? {
        if reminder.isDone {
            guard let completed = reminder.completed, completed >= today else { return nil }
            return .done
        }
        guard let due = reminder.due else { return .undated }
        // With a time it is late once that time passes; with only a day, once the day is over.
        if due < today || (reminder.dueHasTime && due < now) { return .overdue }
        if due < tomorrow { return .today }
        if due < weekEnd { return .week }
        return .later
    }

    static func inOrder(_ items: [FamilyReminder]) -> [FamilyReminder] {
        items.sorted {
            ($0.due ?? .distantFuture, $0.title.lowercased(), $0.id) < ($1.due ?? .distantFuture, $1.title.lowercased(), $1.id)
        }
    }

    static func newestFirst(_ items: [FamilyReminder]) -> [FamilyReminder] {
        items.sorted { ($0.completed ?? .distantPast, $0.id) > ($1.completed ?? .distantPast, $1.id) }
    }

    /// "Today", "Today 17:00", "Tomorrow", "Yesterday", or "Fri 11 Dec", with the time when it has one.
    public static func dueLabel(for reminder: FamilyReminder, now: Date, calendar: Calendar) -> String? {
        guard let due = reminder.due else { return nil }
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: due)
        let apart = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        var text: String
        switch apart {
        case 0: text = "Today"
        case 1: text = "Tomorrow"
        case -1: text = "Yesterday"
        default:
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_GB")
            formatter.dateFormat = calendar.component(.year, from: due) == calendar.component(.year, from: now) ? "EEE d MMM" : "EEE d MMM yyyy"
            text = formatter.string(from: due)
        }
        if reminder.dueHasTime { text += " " + BriefingBuilder.time(due, calendar) }
        return text
    }

    /// The people to offer as a filter: family members who have something, then `everyone`
    /// when an untagged list has something. Empty when a filter would be pointless.
    public static func filters(people: [String], reminders: [FamilyReminder]) -> [String] {
        let tagged = Set(reminders.compactMap { $0.person?.lowercased() })
        var names = people.filter { tagged.contains($0.lowercased()) }
        if reminders.contains(where: { $0.person == nil }) { names.append(everyone) }
        return names.count > 1 ? names : []
    }
}
