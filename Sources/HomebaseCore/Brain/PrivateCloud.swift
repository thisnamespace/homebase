import Foundation

/// Why Apple's Private Cloud Compute model can or can't answer right now.
/// The app maps Apple's own availability and errors onto this, so the wording is tested here.
public enum PrivateCloudStatus: String, Sendable, Equatable, CaseIterable {
    case ready
    /// iOS or macOS is older than 27, where Apple's framework has no Private Cloud Compute model.
    case needsNewerSystem
    /// The device doesn't support Apple Intelligence.
    case deviceNotEligible
    /// Apple Intelligence is still getting ready, or it's off. Apple doesn't say which.
    case notReady
    /// Today's allowance is used up. Apple sets it, and it is higher with iCloud+.
    case dailyLimitReached
    /// The device is online, but it can't reach Private Cloud Compute.
    case networkFailure
    /// Apple's service can't take the request right now.
    case serviceUnavailable
    /// Anything else, including this copy of Inglenook not having Apple's permission yet.
    case unknown

    /// True when waiting, or a change in Settings, should fix it.
    public var fixableByWaiting: Bool {
        [.notReady, .dailyLimitReached, .networkFailure, .serviceUnavailable].contains(self)
    }

    public var message: String {
        switch self {
        case .ready:
            return "Apple's larger model, on Apple's Private Cloud Compute servers. Free to use within Apple's daily allowance. Your question and only the sources you share with cloud brains are sent, and Apple says nothing is stored."
        case .needsNewerSystem:
            return "Private Cloud Compute needs iOS 27 or macOS 27. Choose another brain in Settings until this device is updated."
        case .deviceNotEligible:
            return "This device doesn't support Apple Intelligence, so it can't use Private Cloud Compute. Choose another brain in Settings."
        case .notReady:
            return "Private Cloud Compute isn't ready yet. Check that Apple Intelligence is on in the Settings app under Apple Intelligence & Siri, then try again in a little while."
        case .dailyLimitReached:
            return "You've used today's Private Cloud Compute allowance. It resets tomorrow; until then, choose another brain in Settings or add events by hand."
        case .networkFailure:
            return "Couldn't reach Private Cloud Compute. Check the connection and try again."
        case .serviceUnavailable:
            return "Private Cloud Compute is busy or unavailable right now. Try again shortly."
        case .unknown:
            return "Private Cloud Compute isn't available to Inglenook right now. This copy may not have Apple's permission to use it yet. Choose another brain in Settings."
        }
    }

    /// The daily-limit message with the time it resets, when Apple gives one.
    public static func dailyLimitMessage(resetsAt reset: Date?, now: Date, calendar: Calendar = .current) -> String {
        guard let reset, reset > now else { return PrivateCloudStatus.dailyLimitReached.message }
        let time = reset.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone))
        let day = calendar.isDate(reset, inSameDayAs: now) ? "today at \(time)"
            : calendar.isDate(reset, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: now) ?? now) ? "tomorrow at \(time)"
            : reset.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: calendar.timeZone))
        return "You've used today's Private Cloud Compute allowance. It resets \(day); until then, choose another brain in Settings or add events by hand."
    }
}
