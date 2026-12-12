import Foundation

/// Why Apple's on-device model can or can't answer right now.
/// The app maps Apple's own availability value onto this, so the wording is tested here.
public enum OnDeviceStatus: String, Sendable, Equatable, CaseIterable {
    case ready
    /// The phone is too old, or iOS is older than 26.
    case deviceNotEligible
    /// The phone could run it, but Apple Intelligence is off in Settings.
    case switchedOff
    /// Apple Intelligence is on and the model is still downloading or loading.
    case notReady
    case unknown

    /// True when waiting or a change in Settings would fix it. The phone itself is fine.
    public var fixableOnThisDevice: Bool {
        self == .switchedOff || self == .notReady
    }

    public var message: String {
        switch self {
        case .ready:
            return "Apple's model on this device. Free, and nothing leaves the device."
        case .deviceNotEligible:
            return "This device can't run Apple's on-device model. That needs an iPhone 15 Pro or newer on iOS 26, with Apple Intelligence switched on. Inglenook works without it: add events by hand, or choose another brain in Settings."
        case .switchedOff:
            return "This device can run Apple's on-device model, but Apple Intelligence is switched off. Turn it on in the Settings app under Apple Intelligence & Siri, then come back. Until then you can add events by hand."
        case .notReady:
            return "Apple's on-device model isn't ready yet. iOS is still downloading or loading it, which can take a while on Wi-Fi after Apple Intelligence is first switched on. Until then you can add events by hand."
        case .unknown:
            return "Apple's on-device model isn't available right now. Inglenook works without it: add events by hand, or choose another brain in Settings."
        }
    }
}

/// How much of the family's data fits in one question to one of Apple's models.
/// Used for the on-device model and for Private Cloud Compute, which reports a far larger window.
public enum OnDeviceBudget {
    /// The window Apple documented for the first on-device model, in tokens.
    public static let baselineContextSize = 4096
    /// What Inglenook has always sent to a model with that window.
    public static let baselineItems = 40

    /// Scales the number of events, reminders and facts with the model's window.
    /// On iOS 27 an iPhone 17 Pro reports about 8,192 tokens, so it gets twice as many as a 4,096 phone.
    /// Kept between 20 and 120 so an odd reading can't starve or flood the prompt.
    public static func itemLimit(contextSize: Int?) -> Int {
        guard let contextSize, contextSize > 0 else { return baselineItems }
        let scaled = contextSize * baselineItems / baselineContextSize
        return min(120, max(20, scaled))
    }
}
