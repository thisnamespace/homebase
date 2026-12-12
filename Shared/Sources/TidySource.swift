import EventKit
import Foundation
import InglenookCore

/// Calendar and reminder clean-up through EventKit. Everything read here is copied to plain values,
/// held by the Tidy screen while it is open, and never stored (rule 6). Deletes are only called after
/// `ActionValidator`, and each batch is saved with a single `commit()`.
extension DeviceSources {
    /// Reads calendars, events 12 months either side of now, lists and every reminder.
    func tidyLibrary(now: Date = Date()) async -> TidyLibrary {
        var library = TidyLibrary()
        if calendarAllowed {
            let window = TidyWindow.range(now: now)
            library.calendars = store.calendars(for: .event).map(Self.facts)
            library.defaultCalendarID = store.defaultCalendarForNewEvents?.calendarIdentifier
            library.events = store.events(matching: store.predicateForEvents(withStart: window.start, end: window.end, calendars: nil))
                .map { event in
                    TidyEvent(id: event.eventIdentifier ?? event.calendarItemIdentifier, title: event.title ?? "",
                              start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                              calendarID: event.calendar.calendarIdentifier,
                              isRecurring: event.hasRecurrenceRules || event.isDetached)
                }
        }
        if remindersAllowed {
            library.lists = store.calendars(for: .reminder).map(Self.facts)
            library.defaultListID = store.defaultCalendarForNewReminders()?.calendarIdentifier
            library.reminders = await allReminders()
        }
        return library
    }

    private func allReminders() async -> [TidyReminder] {
        let predicate = store.predicateForReminders(in: nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                // Copied to plain values here, so no EventKit object crosses to another thread.
                let reminders = (found ?? []).map { item in
                    TidyReminder(id: item.calendarItemIdentifier, title: item.title ?? "", listID: item.calendar.calendarIdentifier,
                                 isCompleted: item.isCompleted, completed: item.completionDate,
                                 isRecurring: item.hasRecurrenceRules)
                }
                continuation.resume(returning: reminders)
            }
        }
    }

    private static func facts(_ calendar: EKCalendar) -> TidyCalendar {
        TidyCalendar(id: calendar.calendarIdentifier, title: calendar.title,
                     accountID: calendar.source?.sourceIdentifier ?? "", accountTitle: calendar.source?.title ?? "",
                     allowsChanges: calendar.allowsContentModifications, isImmutable: calendar.isImmutable,
                     isSubscribed: calendar.isSubscribed || calendar.type == .subscription,
                     isBirthday: calendar.type == .birthday)
    }

    // MARK: Deletes. Only after ActionValidator and the person's tap.

    func deleteEvents(_ ids: [String]) async throws -> String {
        guard calendarAllowed else { throw DeviceSourceError.notAllowed("your calendars") }
        let library = await tidyLibrary()
        let checked = TidyRules.checkEventDelete(ids, events: library.events, calendars: library.calendars)
        var removed = 0
        do {
            for id in checked.allowed {
                guard let event = store.event(withIdentifier: id) else { continue }
                try store.remove(event, span: .thisEvent, commit: false)
                removed += 1
            }
            try store.commit()
        } catch {
            store.reset()
            throw error
        }
        return "Deleted " + TidyRules.count(removed, "event", "events")
            + Self.heldBack(checked.heldBack + checked.allowed.count - removed)
    }

    func deleteReminders(_ ids: [String]) async throws -> String {
        guard remindersAllowed else { throw DeviceSourceError.notAllowed("your reminders") }
        let library = await tidyLibrary()
        let checked = TidyRules.checkReminderDelete(ids, reminders: library.reminders, lists: library.lists)
        var removed = 0
        do {
            for id in checked.allowed {
                guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { continue }
                try store.remove(reminder, commit: false)
                removed += 1
            }
            try store.commit()
        } catch {
            store.reset()
            throw error
        }
        return "Deleted " + TidyRules.count(removed, "reminder", "reminders")
            + Self.heldBack(checked.heldBack + checked.allowed.count - removed)
    }

    /// Removes calendars or lists the Tidy scan offers, and nothing else. A subscribed calendar iOS won't
    /// let go of is named in the reply, and the Tidy screen shows the Settings steps for it.
    func removeCalendars(_ ids: [String], lists: Bool) async throws -> String {
        let type: EKEntityType = lists ? .reminder : .event
        let allowed = type == .event ? calendarAllowed : remindersAllowed
        guard allowed else { throw DeviceSourceError.notAllowed(type == .event ? "your calendars" : "your reminders") }
        let library = await tidyLibrary()
        let findings = TidyRules.findings(in: library, now: Date())
        let offered = type == .event ? findings.staleCalendars : findings.emptyLists
        let checked = TidyRules.checkRemoval(ids, offered: offered)

        var tried: [EKCalendar] = []
        var refused: [String] = []
        do {
            for id in checked.allowed {
                guard let calendar = store.calendar(withIdentifier: id) else { continue }
                do {
                    try store.removeCalendar(calendar, commit: false)
                    tried.append(calendar)
                } catch {
                    refused.append(calendar.title)
                }
            }
            try store.commit()
        } catch {
            store.reset()
            let subscribed = tried.contains { $0.isSubscribed || $0.type == .subscription }
            throw DeviceSourceError.invalid("iOS didn't delete them: \(error.localizedDescription)"
                                            + (subscribed ? " " + Self.subscribedCalendarSteps : ""))
        }
        // iOS may accept the change and keep the calendar, so check what is really gone.
        let stillThere = tried.filter { store.calendar(withIdentifier: $0.calendarIdentifier) != nil }.map(\.title)
        refused += stillThere
        let removed = tried.count - stillThere.count
        let noun = type == .event ? ("calendar", "calendars") : ("list", "lists")
        var message = "Deleted " + TidyRules.count(removed, noun.0, noun.1)
            + Self.heldBack(checked.heldBack + checked.allowed.count - removed - refused.count)
        if !refused.isEmpty {
            message += " iOS kept \(refused.joined(separator: ", ")). " + Self.subscribedCalendarSteps
        }
        return message
    }

    private static func heldBack(_ count: Int) -> String {
        count > 0 ? ". Left \(count) alone: they repeat, are read only, have changed or are no longer there." : "."
    }

    /// How to remove a subscribed calendar by hand, when iOS won't let Inglenook.
    static var subscribedCalendarSteps: String {
        #if os(iOS)
        "To remove a subscribed calendar, open Settings, then Apps, Calendar, Calendar Accounts, Subscribed Calendars, choose it and tap Delete Account. If it isn't listed there, open the Calendar app, tap Calendars, tap the info button next to it, then Delete Calendar."
        #else
        "To remove a subscribed calendar, open the Calendar app, Control-click it in the sidebar and choose Unsubscribe."
        #endif
    }
}
