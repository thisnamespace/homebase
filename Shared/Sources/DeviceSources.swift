import EventKit
import Foundation
import HomebaseCore

enum DeviceSourceError: LocalizedError {
    case notAllowed(String)
    case badArgument(String)
    case notFound
    case readOnly
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .notAllowed(let what): "iOS hasn't given Homebase access to \(what). You can change this in the Settings app."
        case .badArgument(let what): "The brain sent an unusable \(what)."
        case .notFound: "That item no longer exists."
        case .readOnly: "Calendars are set to read only in Homebase. Change it in Settings, Connections, to add events."
        case .invalid(let why): why
        }
    }
}

/// Calendars and reminders, read live from EventKit on the device. Nothing here is stored by Homebase.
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

    func events(from start: Date, to end: Date, personTags: [String: String]) -> [FamilyEvent] {
        CalendarReader.events(store: store, from: start, to: end, personTags: personTags)
    }

    func openReminders(personTags: [String: String]) async -> [ContextItem] {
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
                        detail: detail)
                }
                continuation.resume(returning: Array(items))
            }
        }
    }

    // MARK: Actions. Only called after ActionValidator and, where set, the user's Confirm tap.

    func createEvent(_ arguments: [String: String], personTags: [String: String]) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let title = arguments["title"], !title.isEmpty else { throw DeviceSourceError.badArgument("title") }
        guard let start = Self.date(arguments["start"]) else { throw DeviceSourceError.badArgument("start time") }
        let end = Self.date(arguments["end"]) ?? start.addingTimeInterval(3600)

        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = max(end, start.addingTimeInterval(60))
        event.calendar = calendar(forPerson: arguments["person"], personTags: personTags, type: .event)
            ?? store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent, commit: true)
        return "Added \(title) to \(event.calendar.title)"
    }

    func deleteEvent(_ arguments: [String: String]) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        guard let id = arguments["eventID"], let event = store.event(withIdentifier: id) else { throw DeviceSourceError.notFound }
        let title = event.title ?? "the event"
        try store.remove(event, span: .thisEvent, commit: true)
        return "Deleted \(title)"
    }

    func createReminder(_ arguments: [String: String]) throws -> String {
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
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        }
        try store.save(reminder, commit: true)
        return "Added reminder: \(title)"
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

    func saveEvent(_ draft: EventDraft, calendarID: String?) throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        if let problem = draft.problems.first { throw DeviceSourceError.invalid(problem) }
        let chosen = calendarID.flatMap { store.calendar(withIdentifier: $0) }
        guard let calendar = (chosen?.allowsContentModifications == true ? chosen : nil) ?? store.defaultCalendarForNewEvents else {
            throw DeviceSourceError.notFound
        }
        let event = EKEvent(eventStore: store)
        event.title = draft.cleanTitle
        event.isAllDay = draft.isAllDay
        event.startDate = draft.start
        event.endDate = draft.isAllDay ? max(draft.end, draft.start) : max(draft.end, draft.start.addingTimeInterval(60))
        event.calendar = calendar
        try store.save(event, span: .thisEvent, commit: true)
        return "Added \(draft.cleanTitle) to \(calendar.title)"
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
