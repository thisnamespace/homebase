import EventKit
import Foundation
import InglenookCore

enum DeviceSourceError: LocalizedError {
    case notAllowed(String)
    case badArgument(String)
    case notFound
    case readOnly
    case remindersReadOnly
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .notAllowed(let what): "iOS hasn't given Inglenook access to \(what). You can change this in the Settings app."
        case .badArgument(let what): "The brain sent an unusable \(what)."
        case .notFound: "That item no longer exists."
        case .readOnly: "Calendars are set to read only in Inglenook. Change it in Settings, Connections, to add events."
        case .remindersReadOnly: "Reminders aren't set to read and write in Inglenook. Change it in Settings, Connections."
        case .invalid(let why): why
        }
    }
}

/// Calendars and reminders, read live from EventKit on the device. Nothing here is stored by Inglenook.
@MainActor
final class DeviceSources {
    let store = EKEventStore()

    var calendarAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var remindersAllowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func requestAccess(for id: ConnectorID) async -> Bool {
        do {
            switch id {
            case .calendar: return try await store.requestFullAccessToEvents()
            case .reminders: return try await store.requestFullAccessToReminders()
            default: return true
            }
        } catch {
            return false
        }
    }

    struct CalendarInfo: Identifiable, Hashable {
        let id: String
        let title: String
        let account: String
    }

    func calendars() -> [CalendarInfo] {
        var result: [CalendarInfo] = []
        if calendarAllowed {
            result += store.calendars(for: .event).map {
                CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title)
            }
        }
        if remindersAllowed {
            result += store.calendars(for: .reminder).map {
                CalendarInfo(id: $0.calendarIdentifier, title: "\($0.title) (reminders)", account: $0.source.title)
            }
        }
        return result.sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// The device's birthday calendars, from Contacts. Only their identifiers, for birthday nudges.
    func birthdayCalendarIDs() -> Set<String> {
        guard calendarAllowed else { return [] }
        return Set(store.calendars(for: .event).filter { $0.type == .birthday }.map(\.calendarIdentifier))
    }

    func events(from start: Date, to end: Date, personTags: [String: String]) -> [FamilyEvent] {
        CalendarReader.events(store: store, from: start, to: end, personTags: personTags)
    }

    /// One event by id, read live for an invite. Nil when it's gone or Calendars aren't allowed.
    /// Notes are left out: an invite never carries them.
    func event(id: String, personTags: [String: String]) -> FamilyEvent? {
        guard calendarAllowed, let event = store.event(withIdentifier: id) else { return nil }
        return FamilyEvent(
            id: event.eventIdentifier ?? id, title: event.title ?? "Untitled",
            start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
            calendarID: event.calendar.calendarIdentifier, calendarTitle: event.calendar.title,
            location: event.location, person: personTags[event.calendar.calendarIdentifier],
            fromOthers: CalendarReader.isFromOthers(event))
    }

    // Titles for the card under "Waiting for you", read live so it names what it would change.

    func eventTitle(id: String) -> String? {
        guard calendarAllowed, let event = store.event(withIdentifier: id) else { return nil }
        return event.title ?? "Untitled"
    }

    func reminderTitle(id: String) -> String? {
        guard remindersAllowed, let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return nil }
        return reminder.title ?? "Untitled"
    }

    /// A calendar's or a reminder list's title.
    func collectionTitle(id: String, list: Bool) -> String? {
        guard list ? remindersAllowed : calendarAllowed, let calendar = store.calendar(withIdentifier: id),
              calendar.allowedEntityTypes.contains(list ? .reminder : .event) else { return nil }
        return calendar.title
    }

    /// - Parameter sharedWithOthers: lists the user says people outside the family add to.
    func openReminders(personTags: [String: String], sharedWithOthers: Set<String> = []) async -> [ContextItem] {
        guard remindersAllowed else { return [] }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_GB")
                formatter.dateFormat = "EEE d MMM HH:mm"
                let items = (reminders ?? []).prefix(100).map { reminder -> ContextItem in
                    let due = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                    var detail = "list: \(reminder.calendar.title)"
                    if let person = personTags[reminder.calendar.calendarIdentifier] { detail += "; for \(person)" }
                    return ContextItem(
                        id: reminder.calendarItemIdentifier,
                        source: .reminders,
                        title: reminder.title ?? "Untitled",
                        when: due.map { "due " + formatter.string(from: $0) },
                        detail: detail,
                        fromOthers: sharedWithOthers.contains(reminder.calendar.calendarIdentifier))
                }
                continuation.resume(returning: Array(items))
            }
        }
    }

    // MARK: Actions. Only called after ActionValidator and, where set, the user's Confirm tap.

    /// Returns what was done and the new event's id, so "Allow and tell me" can undo it.
    func createEvent(_ arguments: [String: String], personTags: [String: String]) throws -> (message: String, id: String?) {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let title = arguments["title"], !title.isEmpty else { throw DeviceSourceError.badArgument("title") }
        guard let start = Self.date(arguments["start"]) else { throw DeviceSourceError.badArgument("start time") }
        let end = Self.date(arguments["end"]) ?? start.addingTimeInterval(3600)

        let event = EKEvent(eventStore: store)
        event.title = title
        // From a capture: a day with no time, and a link that was never fetched.
        event.isAllDay = arguments["allDay"] == "true"
        event.startDate = start
        event.endDate = event.isAllDay ? max(end, start) : max(end, start.addingTimeInterval(60))
        if let notes = arguments["notes"], !notes.isEmpty { event.notes = notes }
        event.calendar = calendar(forPerson: arguments["person"], personTags: personTags, type: .event)
            ?? store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent, commit: true)
        return ("Added \(title) to \(event.calendar.title)", event.eventIdentifier)
    }

    /// Undoes an event Inglenook added a moment ago.
    func removeEvent(id: String) throws {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let event = store.event(withIdentifier: id) else { throw DeviceSourceError.notFound }
        try store.remove(event, span: .thisEvent, commit: true)
    }

    func deleteEvent(_ arguments: [String: String]) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let id = arguments["eventID"], let event = store.event(withIdentifier: id) else { throw DeviceSourceError.notFound }
        let title = event.title ?? "the event"
        try store.remove(event, span: .thisEvent, commit: true)
        return "Deleted \(title)"
    }

    /// Returns what was done and the new reminder's id, so "Allow and tell me" can undo it.
    func createReminder(_ arguments: [String: String]) throws -> (message: String, id: String) {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let title = arguments["title"], !title.isEmpty else { throw DeviceSourceError.badArgument("title") }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        if let listName = arguments["list"],
           let list = store.calendars(for: .reminder).first(where: { $0.title.caseInsensitiveCompare(listName) == .orderedSame }) {
            reminder.calendar = list
        } else {
            reminder.calendar = store.defaultCalendarForNewReminders()
        }
        if let due = Self.date(arguments["due"]) {
            let fields: Set<Calendar.Component> = arguments["allDay"] == "true"
                ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
            reminder.dueDateComponents = Calendar.current.dateComponents(fields, from: due)
        }
        try store.save(reminder, commit: true)
        return ("Added reminder: \(title)", reminder.calendarItemIdentifier)
    }

    func completeReminder(_ arguments: [String: String]) throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let id = arguments["reminderID"], let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw DeviceSourceError.notFound
        }
        reminder.isCompleted = true
        try store.save(reminder, commit: true)
        return "Ticked off \(reminder.title ?? "the reminder")"
    }

    // MARK: Adding by hand. The user's own action, so there is no brain and nothing to confirm.

    func writableEventCalendars() -> [CalendarInfo] {
        guard calendarAllowed else { return [] }
        return store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// The calendar tagged for this person, or the device's default.
    func eventCalendarID(forPerson person: String?, personTags: [String: String]) -> String? {
        calendar(forPerson: person, personTags: personTags, type: .event)?.calendarIdentifier
            ?? store.defaultCalendarForNewEvents?.calendarIdentifier
    }

    /// A new event, or a change to the one with `id`. A change to a repeating event changes only
    /// that one occurrence, and only in a calendar that can be changed.
    func saveEvent(_ draft: EventDraft, calendarID: String?, id: String? = nil) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }
        let chosen = calendarID.flatMap { store.calendar(withIdentifier: $0) }
        guard let calendar = (chosen?.allowsContentModifications == true ? chosen : nil) ?? store.defaultCalendarForNewEvents else {
            throw DeviceSourceError.notFound
        }
        let event: EKEvent
        if let id {
            guard let existing = store.event(withIdentifier: id), existing.calendar.allowsContentModifications else {
                throw DeviceSourceError.notFound
            }
            event = existing
        } else {
            event = EKEvent(eventStore: store)
        }
        event.title = draft.cleanTitle
        event.isAllDay = draft.isAllDay
        event.startDate = draft.start
        event.endDate = draft.isAllDay ? max(draft.end, draft.start) : max(draft.end, draft.start.addingTimeInterval(60))
        event.calendar = calendar
        try store.save(event, span: .thisEvent, commit: true)
        return id == nil ? "Added \(draft.cleanTitle) to \(calendar.title)" : "Saved \(draft.cleanTitle)"
    }

    /// The calendars whose events Inglenook may change or delete.
    func writableEventCalendarIDs() -> Set<String> {
        Set(writableEventCalendars().map(\.id))
    }

    // MARK: Reminders and chores by hand. Also the user's own action.

    /// Open reminders, and those ticked off since the start of today. Read live, never stored.
    func reminders(personTags: [String: String], now: Date = Date()) async -> [FamilyReminder] {
        guard remindersAllowed else { return [] }
        return await ReminderReader.current(store: store, personTags: personTags, now: now)
    }

    private static func rule(for kind: ReminderRepeat) -> EKRecurrenceRule? {
        switch kind {
        case .never, .other: nil
        case .daily: EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekly: EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)
        case .fortnightly: EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: nil)
        case .monthly: EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: nil)
        case .yearly: EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: nil)
        }
    }

    func writableReminderLists() -> [CalendarInfo] {
        guard remindersAllowed else { return [] }
        return store.calendars(for: .reminder)
            .filter(\.allowsContentModifications)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }

    /// The list tagged for this person, or the device's default list.
    func reminderListID(forPerson person: String?, personTags: [String: String]) -> String? {
        guard remindersAllowed else { return nil }
        return calendar(forPerson: person, personTags: personTags, type: .reminder)?.calendarIdentifier
            ?? store.defaultCalendarForNewReminders()?.calendarIdentifier
    }

    /// Adds a reminder, or changes the one with `id`.
    func saveReminder(_ draft: ReminderDraft, listID: String?, id: String? = nil) throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }

        let reminder: EKReminder
        if let id {
            guard let existing = store.calendarItem(withIdentifier: id) as? EKReminder else { throw DeviceSourceError.notFound }
            reminder = existing
        } else {
            reminder = EKReminder(eventStore: store)
        }
        let chosen = listID.flatMap { store.calendar(withIdentifier: $0) }
        if let list = chosen, list.allowsContentModifications {
            reminder.calendar = list
        } else if reminder.calendar == nil {
            guard let list = store.defaultCalendarForNewReminders() else { throw DeviceSourceError.notFound }
            reminder.calendar = list
        }

        reminder.title = draft.cleanTitle
        if let due = draft.due {
            let fields: Set<Calendar.Component> = draft.dueHasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            reminder.dueDateComponents = Calendar.current.dateComponents(fields, from: due)
        } else {
            reminder.dueDateComponents = nil
        }
        // A rule Inglenook can't describe is kept unless the user picked a different one.
        if draft.repeats != .other {
            reminder.recurrenceRules = Self.rule(for: draft.repeats).map { [$0] }
        }
        try store.save(reminder, commit: true)
        return (id == nil ? "Added " : "Changed ") + draft.cleanTitle
    }

    func setReminder(id: String, done: Bool) throws {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw DeviceSourceError.notFound }
        reminder.isCompleted = done
        try store.save(reminder, commit: true)
    }

    func deleteReminder(id: String) throws {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw DeviceSourceError.notFound }
        try store.remove(reminder, commit: true)
    }

    private func calendar(forPerson person: String?, personTags: [String: String], type: EKEntityType) -> EKCalendar? {
        guard let person, !person.isEmpty else { return nil }
        let ids = personTags.filter { $0.value.caseInsensitiveCompare(person) == .orderedSame }.map(\.key)
        return store.calendars(for: type).first { ids.contains($0.calendarIdentifier) && $0.allowsContentModifications }
    }

    /// Accepts "2026-12-09T17:00:00Z", "2026-12-09T17:00:00+00:00" or "2026-12-09T17:00" in local time.
    static func date(_ text: String?) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let full = ISO8601DateFormatter()
        if let date = full.date(from: text) { return date }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let date = local.date(from: text) { return date }
        }
        return nil
    }
}
