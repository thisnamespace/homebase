import EventKit
import Foundation
import HomebaseCore

// This folder is compiled into the app and the widget. Keep it to Foundation, EventKit and
// HomebaseCore: no vault, no keys, no UI.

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
                person: personTags[event.calendar.calendarIdentifier])
        }
    }
}

/// The one small file Homebase keeps outside its encrypted vault, so the widget and Siri know
/// what they may show while Homebase is locked. It never holds events, and it is deleted
/// whenever the briefing is off.
enum LockScreenStore {
    static let appGroup = "group.com.thisnamespace.homebase"

    static var fileURL: URL {
        #if os(iOS)
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return shared.appendingPathComponent("lockscreen.json")
        }
        #endif
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Homebase", isDirectory: true).appendingPathComponent("lockscreen.json")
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
