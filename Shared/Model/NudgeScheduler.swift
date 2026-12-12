import Foundation
import InglenookCore
import UserNotifications

/// Schedules nudges as local notifications, as `BriefingScheduler` does for the morning
/// briefing. No push server: `NudgeBuilder` works them out on the device while Inglenook is
/// unlocked, and iOS holds them until the morning notification time.
enum NudgeScheduler {
    static let prefix = "nudge-"

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
    }

    /// Replaces every scheduled nudge. Returns the keys of those iOS accepted, so a nudge
    /// that couldn't be scheduled isn't remembered as sent.
    static func reschedule(_ nudges: [Nudge], now: Date = Date(), calendar: Calendar = .current) async -> Set<String> {
        await cancelAll()
        return await add(nudges, now: now, calendar: calendar)
    }

    /// Adds nudges and leaves those already scheduled alone, for the background check.
    /// Returns the keys iOS accepted.
    static func add(_ nudges: [Nudge], now: Date = Date(), calendar: Calendar = .current) async -> Set<String> {
        guard !nudges.isEmpty else { return [] }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return [] }

        var added: Set<String> = []
        for nudge in nudges where nudge.fire > now {
            let content = UNMutableNotificationContent()
            content.title = nudge.title
            content.body = nudge.body
            content.sound = .default
            content.threadIdentifier = prefix + nudge.kind.rawValue
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nudge.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: prefix + nudge.key, content: content, trigger: trigger))
                added.insert(nudge.key)
            } catch {
                continue
            }
        }
        return added
    }
}
