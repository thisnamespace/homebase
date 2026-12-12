import Foundation

/// What the user agreed to before the first send to a brain off the device: Apple's guideline
/// 5.1.2(i), and gap 1 in docs/privacy-tiers.md. The user's own key doesn't change the need.
/// It keeps what they were shown, so a wider share later asks again. No text, no names.
public struct CloudConsent: Codable, Sendable, Equatable {
    public let brain: BrainKind
    /// Where the data went: a provider's host, the Ollama computer, or Private Cloud Compute.
    public let destination: String
    /// Each source the brain could see at that moment, at the level it could see it.
    public let sources: [ConnectorID: CloudVisibility]
    public let agreedAt: Date

    public init(brain: BrainKind, destination: String, sources: [ConnectorID: CloudVisibility], agreedAt: Date) {
        self.brain = brain
        self.destination = destination
        self.sources = sources
        self.agreedAt = agreedAt
    }
}

/// The consent sheet's contents, worked out from the settings in force when it is shown.
public struct ConsentSummary: Sendable, Equatable {
    public struct Share: Sendable, Equatable, Identifiable {
        public let source: ConnectorID
        public let name: String
        public let visibility: CloudVisibility
        public var id: ConnectorID { source }
    }

    public let brain: BrainKind
    /// The company or machine that receives the data, as people would say it: "Anthropic".
    public let recipient: String
    public let destination: String
    /// Every source at more than Nothing, in the Connections screen's order. Empty means only
    /// what you type goes.
    public let shares: [Share]
    /// What the recipient says it keeps, from docs/privacy-tiers.md.
    public let keeps: [String]
}

public enum ConsentBook {
    /// The sheet for the brain in these settings. Nil for Apple's on-device model, which sends nothing.
    public static func summary(policy: AccessPolicy, settings: BrainSettings) -> ConsentSummary? {
        let kind = settings.kind
        guard kind.leavesDevice else { return nil }
        let shares = ConnectorManifest.all.compactMap { manifest -> ConsentSummary.Share? in
            let visibility = policy.cloudVisibility(for: manifest.id, yourKey: kind.usesYourKey)
            guard visibility > .none else { return nil }
            return ConsentSummary.Share(source: manifest.id, name: manifest.name, visibility: visibility)
        }
        return ConsentSummary(brain: kind, recipient: recipient(kind), destination: destination(settings),
                              shares: shares, keeps: keeps(kind))
    }

    /// True when a send to this brain must wait for the sheet: nothing agreed for it yet, a
    /// different host, or a source it would now see more of than was agreed.
    public static func needsConsent(policy: AccessPolicy, settings: BrainSettings, consents: [CloudConsent]) -> Bool {
        guard let summary = summary(policy: policy, settings: settings) else { return false }
        guard let agreed = consents.first(where: { $0.brain == summary.brain }),
              agreed.destination == summary.destination else { return true }
        return summary.shares.contains { $0.visibility > (agreed.sources[$0.source] ?? .none) }
    }

    /// The record kept once the user taps Agree on this summary.
    public static func consent(to summary: ConsentSummary, at date: Date) -> CloudConsent {
        CloudConsent(brain: summary.brain, destination: summary.destination,
                     sources: Dictionary(uniqueKeysWithValues: summary.shares.map { ($0.source, $0.visibility) }),
                     agreedAt: date)
    }

    /// One line for Ask's footer on what the provider keeps (gap 6 in docs/privacy-tiers.md).
    /// Apple's line is already in the footer, and the on-device brain sends nothing.
    public static func keepsInBrief(_ kind: BrainKind) -> String? {
        switch kind {
        case .onDevice, .privateCloud: nil
        case .claude: "Anthropic says it deletes it within 30 days, or 90 if flagged, and doesn't train on it."
        case .openAI: "OpenAI says it keeps it for up to 30 days for abuse checks, and doesn't train on it."
        case .gemini: "On Google's free tier, Google may use it and people may read it. With billing set up, it isn't used to improve Google's products."
        case .ollama: "What it keeps is up to the computer it runs on."
        }
    }

    /// Shown before a Gemini key is saved (gap 3 in docs/privacy-tiers.md).
    public static let geminiFreeTierWarning = "On Google's free tier, Google may use your questions and answers to improve its products, and people at Google may read them. Set up billing on your Google account before you use Gemini with family data."

    static func destination(_ settings: BrainSettings) -> String {
        settings.hosts.first ?? (settings.kind == .privateCloud ? BrainKind.privateCloudDestination : settings.kind.name)
    }

    static func recipient(_ kind: BrainKind) -> String {
        switch kind {
        case .onDevice, .privateCloud: "Apple"
        case .claude: "Anthropic"
        case .openAI: "OpenAI"
        case .gemini: "Google"
        case .ollama: "Your Ollama computer"
        }
    }

    /// Checked against docs/privacy-tiers.md, 11 Dec 2026. Each provider's own terms decide.
    static func keeps(_ kind: BrainKind) -> [String] {
        switch kind {
        case .onDevice:
            []
        case .privateCloud:
            ["Apple says your data is used only for your request, isn't stored, and isn't accessible to Apple.",
             "Outside researchers can inspect the software on Apple's servers."]
        case .claude:
            ["Anthropic deletes what you send through its API within 30 days, and doesn't train on it without your permission.",
             "It keeps it for up to 90 days if a question may break its usage policy."]
        case .openAI:
            ["OpenAI doesn't train on what you send through its API unless you opt in.",
             "It keeps logs for abuse monitoring for up to 30 days."]
        case .gemini:
            ["With billing set up, Google doesn't use what you send to improve its products.",
             "On the free tier it may, and people at Google may read it."]
        case .ollama:
            ["It runs on a computer on your network, so what it keeps is up to that computer."]
        }
    }
}
