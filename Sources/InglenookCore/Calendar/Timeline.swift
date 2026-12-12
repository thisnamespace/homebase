import Foundation

/// Today as a timeline: where the line for now goes among the day's events, and how long until
/// each one starts. Plain code, no brain (rule 12). Roadmap 8.7, from docs/plans/extra-support.md.
public enum DayTimeline {
    /// Where the now line goes in a day's events, in the order shown: after all-day events and
    /// everything that has started, before the first event still to come. Nil on any other day.
    public static func nowIndex(_ events: [FamilyEvent], day: Date, now: Date, calendar: Calendar) -> Int? {
        guard calendar.isDate(day, inSameDayAs: now) else { return nil }
        return events.firstIndex { !$0.isAllDay && $0.start > now } ?? events.count
    }

    /// "In 25 minutes", "In 1 hour 5 minutes", or "On now". Nil for all-day events, events that
    /// have ended, and those on a later day, where the time alone says enough.
    public static func countdown(_ event: FamilyEvent, now: Date, calendar: Calendar) -> String? {
        guard !event.isAllDay, calendar.isDate(event.start, inSameDayAs: now) else { return nil }
        if event.start <= now { return event.end > now ? "On now" : nil }
        // Rounded up, so an event 30 seconds away says 1 minute, not 0.
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        return "In " + duration(minutes)
    }

    /// "1 minute", "25 minutes", "1 hour", "2 hours 10 minutes".
    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        func unit(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        if hours == 0 { return unit(rest, "minute") }
        return rest == 0 ? unit(hours, "hour") : unit(hours, "hour") + " " + unit(rest, "minute")
    }
}
