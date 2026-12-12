import Foundation

/// An event as Inglenook sees it, copied out of EventKit for the moment it's needed.
public struct FamilyEvent: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var calendarID: String
    public var calendarTitle: String
    public var location: String?
    public var notes: String?
    /// The family member this event belongs to, from the calendar's person tag.
    public var person: String?
    /// True for an invitation someone else organised, or an event in a subscribed calendar: its
    /// title, place and notes are another person's words.
    public var fromOthers: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, start, end, isAllDay, calendarID, calendarTitle, location, notes, person, fromOthers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        isAllDay = try c.decodeIfPresent(Bool.self, forKey: .isAllDay) ?? false
        calendarID = try c.decode(String.self, forKey: .calendarID)
        calendarTitle = try c.decodeIfPresent(String.self, forKey: .calendarTitle) ?? ""
        location = try c.decodeIfPresent(String.self, forKey: .location)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        person = try c.decodeIfPresent(String.self, forKey: .person)
        fromOthers = try c.decodeIfPresent(Bool.self, forKey: .fromOthers) ?? false
    }

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, calendarID: String,
                calendarTitle: String = "", location: String? = nil, notes: String? = nil, person: String? = nil,
                fromOthers: Bool = false) {
        self.fromOthers = fromOthers
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.location = location
        self.notes = notes
        self.person = person
    }

    public func contextItem(calendar: Calendar = .current) -> ContextItem {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = isAllDay ? "EEE d MMM" : "EEE d MMM HH:mm"
        var when = formatter.string(from: start)
        if !isAllDay {
            let endFormatter = DateFormatter()
            endFormatter.calendar = calendar
            endFormatter.timeZone = calendar.timeZone
            endFormatter.locale = Locale(identifier: "en_GB")
            endFormatter.dateFormat = calendar.isDate(start, inSameDayAs: end) ? "HH:mm" : "EEE d MMM HH:mm"
            when += " to " + endFormatter.string(from: end)
        } else {
            when += ", all day"
        }
        let detail = [person.map { "for \($0)" }, location, notes]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "; ")
        return ContextItem(id: id, source: .calendar, title: title, when: when, detail: detail.isEmpty ? nil : detail,
                           fromOthers: fromOthers)
    }
}

public struct Clash: Sendable, Hashable, Identifiable {
    public var person: String
    public var first: FamilyEvent
    public var second: FamilyEvent

    public var id: String { "\(person)|\(first.id)|\(second.id)" }
}

public enum ClashDetector {
    /// Pairs of timed events for the same person that overlap. All-day events and
    /// events with no person tag are left out: they rarely mean someone is double booked.
    public static func clashes(in events: [FamilyEvent]) -> [Clash] {
        let timed = events.filter { !$0.isAllDay && $0.person != nil && $0.end > $0.start }
        let byPerson = Dictionary(grouping: timed) { $0.person! }
        var result: [Clash] = []
        for person in byPerson.keys.sorted() {
            let list = byPerson[person]!.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
            for i in list.indices {
                for j in list.indices where j > i {
                    // Sorted by start, so once the next event starts after this one ends, stop.
                    if list[j].start >= list[i].end { break }
                    result.append(Clash(person: person, first: list[i], second: list[j]))
                }
            }
        }
        return result
    }
}
