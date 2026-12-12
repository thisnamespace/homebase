#if os(iOS)
import BackgroundTasks
import EventKit
import Foundation
import InglenookCore

/// Catches a clash added while Inglenook hasn't been opened. iOS runs this as a background app
/// refresh, when it chooses. Like the widget, it reads only the calendar, live, and the small
/// `LockScreenSettings` file: it never opens the vault, runs a skill or asks a brain, and its
/// nudge is worded at the briefing level. It runs only while the briefing and new-clash nudges
/// are both on, which is when that file holds the keys of clashes already seen.
enum BackgroundNudges {
    /// Also listed under `BGTaskSchedulerPermittedIdentifiers` in project.yml.
    static let identifier = "com.thisnamespace.inglenook.nudges"
    /// The soonest iOS may run the next check. iOS decides when it actually runs.
    static let interval: TimeInterval = 60 * 60

    /// Asks iOS for the next check, or cancels it when nudges from the background aren't wanted.
    static func schedule(settings: LockScreenSettings = LockScreenStore.load()) {
        let scheduler = BGTaskScheduler.shared
        guard settings.level != .off, settings.clashNudges != nil else {
            scheduler.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        // Fails in the Simulator, which doesn't run background tasks, and with Background App
        // Refresh off. Either way there is simply no check until Inglenook is next opened.
        scheduler.submitTaskRequest(request) { _ in }
    }

    static func run(now: Date = Date()) async {
        let settings = LockScreenStore.load()
        schedule(settings: settings)
        guard CalendarReader.allowed else { return }
        let calendar = Calendar.current
        // The same 7 days the app reads, so both see the same clashes.
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let events = CalendarReader.events(store: EKEventStore(), from: start, to: end, personTags: settings.personTags)
        guard let plan = NudgeBuilder.background(now: now, lockScreen: settings, events: events, calendar: calendar) else { return }

        let added = await NudgeScheduler.add(plan.nudges, now: now, calendar: calendar)
        var history = plan.history
        // A nudge iOS didn't take, such as with notifications off, isn't remembered as sent.
        history.scheduled = history.scheduled.filter { $0.value <= now || added.contains($0.key) }

        // Read again just before writing, in case Inglenook changed the file meanwhile. If the
        // briefing or the switch went off, there is nothing to keep.
        var latest = LockScreenStore.load()
        guard latest.level != .off, latest.clashNudges != nil, latest.clashNudges != history else { return }
        latest.clashNudges = history
        LockScreenStore.save(latest)
    }
}
#endif
