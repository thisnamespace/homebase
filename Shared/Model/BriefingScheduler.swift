import Foundation
import InglenookCore
import UserNotifications

/// Schedules the morning briefing as local notifications. No push server: each one is worked
/// out on the device while Inglenook is open, for the next 7 mornings, and held by iOS until
/// its time. A briefing can be stale if the calendar changed since Inglenook was last opened.
enum BriefingScheduler {
    static let prefix = "briefing-"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
    }

    /// Replaces every scheduled briefing. With the level off, it only removes them.
    static func reschedule(level: BriefingLevel, hour: Int, minute: Int, events: [FamilyEvent],
                           now: Date = Date(), calendar: Calendar = .current) async {
        await cancelAll()
        guard level != .off else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }

        let today = calendar.startOfDay(for: now)
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  fire > now,
                  let briefing = BriefingBuilder.build(for: day, events: events, level: level, calendar: calendar) else { continue }
            let content = UNMutableNotificationContent()
            content.title = briefing.title
            content.body = briefing.body
            content.sound = .default
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + String(offset), content: content, trigger: trigger))
        }
    }
}
