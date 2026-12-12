import EventKit
import Foundation
import InglenookCore

// This folder is compiled into the app and the widget. Keep it to Foundation, EventKit and
// InglenookCore: no vault, no keys, no UI.

/// Reads events live from the device's calendars.
enum CalendarReader {
    static var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    static func events(store: EKEventStore, from start: Date, to end: Date, personTags: [String: String]) -> [FamilyEvent] {
        guard allowed else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).map { event in
            FamilyEvent(
                id: event.eventIdentifier ?? event.calendarItemIdentifier,
                title: event.title ?? "Untitled",
                start: event.startDate,
                end: event.endDate,
                isAllDay: event.isAllDay,
                calendarID: event.calendar.calendarIdentifier,
                calendarTitle: event.calendar.title,
                location: event.location,
                notes: event.notes,
                person: personTags[event.calendar.calendarIdentifier],
                fromOthers: isFromOthers(event))
        }
    }

    /// True for an invitation someone else organised, or an event in a calendar the family only
    /// subscribes to. Its title, place and notes are that person's words, so a brain shown one
    /// has its actions wait for a tap (rule 4). An event a family member added to a shared
    /// calendar has no organiser, and counts as the family's own.
    static func isFromOthers(_ event: EKEvent) -> Bool {
        if let organizer = event.organizer, !organizer.isCurrentUser { return true }
        guard let calendar = event.calendar else { return false }
        return calendar.isSubscribed || calendar.type == .subscription
    }
}

/// Reads reminders live from the device's Reminders. Never stored.
enum ReminderReader {
    static var allowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// Open reminders, and those ticked off since the start of today.
    static func current(store: EKEventStore, personTags: [String: String], now: Date = Date()) async -> [FamilyReminder] {
        guard allowed else { return [] }
        let today = Calendar.current.startOfDay(for: now)
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let done = store.predicateForCompletedReminders(withCompletionDateStarting: today, ending: nil, calendars: nil)
        async let first = fetch(open, store: store, personTags: personTags)
        async let second = fetch(done, store: store, personTags: personTags)
        return await first + second
    }

    private static func fetch(_ predicate: NSPredicate, store: EKEventStore, personTags: [String: String]) async -> [FamilyReminder] {
        await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                // Copied to plain values here, so no EventKit object crosses to another thread.
                let reminders = (found ?? []).prefix(500).map { reminder(from: $0, personTags: personTags) }
                continuation.resume(returning: Array(reminders))
            }
        }
    }

    static func reminder(from item: EKReminder, personTags: [String: String]) -> FamilyReminder {
        let parts = item.dueDateComponents
        return FamilyReminder(
            id: item.calendarItemIdentifier,
            title: item.title ?? "Untitled",
            due: parts.flatMap { Calendar.current.date(from: $0) },
            dueHasTime: parts?.hour != nil,
            listID: item.calendar.calendarIdentifier,
            listTitle: item.calendar.title,
            person: personTags[item.calendar.calendarIdentifier],
            repeats: repeatKind(of: item.recurrenceRules?.first),
            isDone: item.isCompleted,
            completed: item.completionDate)
    }

    static func repeatKind(of rule: EKRecurrenceRule?) -> ReminderRepeat {
        guard let rule else { return .never }
        // Anything narrower than "every N" is shown as "Repeats" and left as it is.
        let plain = (rule.daysOfTheWeek?.count ?? 0) <= 1 && (rule.daysOfTheMonth?.count ?? 0) <= 1
            && rule.setPositions == nil && rule.monthsOfTheYear == nil && rule.weeksOfTheYear == nil
        switch (rule.frequency, rule.interval) {
        case (.daily, 1): return .daily
        case (.weekly, 1) where plain: return .weekly
        case (.weekly, 2) where plain: return .fortnightly
        case (.monthly, 1) where plain: return .monthly
        case (.yearly, 1) where plain: return .yearly
        default: return .other
        }
    }
}

/// The one small file Inglenook keeps outside its encrypted vault, so the widget and Siri know
/// what they may show while Inglenook is locked. It never holds events, and it is deleted
/// whenever the briefing is off.
enum LockScreenStore {
    static let appGroup = "group.com.thisnamespace.inglenook"

    static var fileURL: URL {
        #if os(iOS)
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return shared.appendingPathComponent("lockscreen.json")
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Inglenook", isDirectory: true).appendingPathComponent("lockscreen.json")
    }

    static func load() -> LockScreenSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let settings = try? JSONDecoder().decode(LockScreenSettings.self, from: data) else { return .off }
        return settings
    }

    static func save(_ settings: LockScreenSettings) {
        let url = fileURL
        guard settings.level != .off else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(settings) else { return }
        #if os(iOS)
        // Readable after the phone's first unlock, so the widget can refresh in the background.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url, options: [.atomic])
        #endif
    }
}

enum BriefingReader {
    /// Today's briefing at the level the user allowed outside the lock, or nil when it's off
    /// or iOS hasn't given calendar access.
    static func today(settings: LockScreenSettings, now: Date = Date()) -> Briefing? {
        guard settings.level != .off, CalendarReader.allowed else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? now
        let events = CalendarReader.events(store: EKEventStore(), from: start, to: end, personTags: settings.personTags)
        return BriefingBuilder.build(for: now, events: events, level: settings.level, calendar: calendar)
    }
}

extension BriefingReader {
    /// What's left to do, at the level the user allowed outside the lock. Nil when the briefing
    /// is off, Reminders are off in Inglenook, or iOS hasn't given access.
    static func leftToDo(settings: LockScreenSettings, now: Date = Date()) async -> Briefing? {
        guard settings.level != .off, settings.remindersReadable, ReminderReader.allowed else { return nil }
        let reminders = await ReminderReader.current(store: EKEventStore(), personTags: settings.personTags, now: now)
        return ToDoBriefingBuilder.build(now: now, reminders: reminders, level: settings.level, calendar: .current)
    }
}

/// What the widget needs for one refresh: today's and tomorrow's events, read once.
struct WidgetSnapshot {
    let events: [FamilyEvent]
    /// Calendar identifier to the colour the user gave that calendar in Apple's Calendar app.
    /// Empty at counts only, where no event is drawn.
    let colours: [String: CGColor]
}

extension BriefingReader {
    /// Nil when the briefing is off or iOS hasn't given calendar access.
    static func widgetSnapshot(settings: LockScreenSettings, now: Date = Date()) -> WidgetSnapshot? {
        guard settings.level != .off, CalendarReader.allowed else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 2, to: start) ?? now
        let store = EKEventStore()
        let events = CalendarReader.events(store: store, from: start, to: end, personTags: settings.personTags)
        var colours: [String: CGColor] = [:]
        if settings.level == .details {
            for source in store.calendars(for: .event) {
                colours[source.calendarIdentifier] = source.cgColor
            }
        }
        return WidgetSnapshot(events: events, colours: colours)
    }
}
