import Foundation

/// Where a fact Inglenook learns came from (rule 6). Each has its own switch in Settings,
/// What Inglenook knows.
public enum LearningSource: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    /// The brain, answering your questions in Ask.
    case ask
    case skills
    case email
    /// An answer you pasted back from the Claude app.
    case claudeApp
    /// AI apps using Inglenook as a connector on the Mac.
    case macApps
    case family
    case capture

    /// Who a fact was learned from, given who proposed it. An email wins over everything else.
    public init(proposer: Proposer, fromMail: Bool) {
        if fromMail { self = .email; return }
        switch proposer {
        case .onDeviceBrain, .cloudBrain: self = .ask
        case .skill: self = .skills
        case .macApp: self = .macApps
        case .family: self = .family
        case .capture: self = .capture
        case .pastedAnswer: self = .claudeApp
        }
    }

    public var name: String {
        switch self {
        case .ask: "Questions in Ask"
        case .skills: "Skills"
        case .email: "Email"
        case .claudeApp: "Answers pasted from the Claude app"
        case .macApps: "AI apps on this Mac"
        case .family: "Family phones"
        case .capture: "Capture"
        }
    }

    /// Lower case, for "Learned from …".
    public var phrase: String {
        switch self {
        case .ask: "a question in Ask"
        case .skills: "a skill"
        case .email: "an email"
        case .claudeApp: "an answer pasted from the Claude app"
        case .macApps: "an AI app on this Mac"
        case .family: "a family member's phone"
        case .capture: "a capture"
        }
    }

    /// Only your own questions may learn without asking. Everything else is someone else's words
    /// or a proposal that always waits (rules 4 and 8), so its choices stop at Ask me.
    public var mayLearnWithoutAsking: Bool { self == .ask }

    public var modes: [LearningMode] {
        mayLearnWithoutAsking ? LearningMode.allCases : [.off, .askMe]
    }
}

public enum LearningMode: String, Codable, Sendable, CaseIterable, Hashable {
    case off
    case askMe
    /// Saves the fact, then shows it in Ask with Undo.
    case learnAndShow

    public var label: String {
        switch self {
        case .off: "Off"
        case .askMe: "Ask me"
        case .learnAndShow: "Learn and show me"
        }
    }
}

/// The learning switches. Every source starts at Ask me (rule 6).
public struct LearningSettings: Codable, Sendable, Hashable {
    private var modes: [LearningSource: LearningMode]

    public init(_ modes: [LearningSource: LearningMode] = [:]) {
        self.modes = [:]
        for (source, mode) in modes { set(mode, for: source) }
    }

    public static let standard = LearningSettings()

    public func mode(for source: LearningSource) -> LearningMode {
        modes[source] ?? .askMe
    }

    /// A choice a source can't have is kept as Ask me, never as something looser.
    public mutating func set(_ mode: LearningMode, for source: LearningSource) {
        modes[source] = source.modes.contains(mode) ? mode : .askMe
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: String].self)
        self.init()
        for (key, value) in raw {
            guard let source = LearningSource(rawValue: key) else { continue }
            set(LearningMode(rawValue: value) ?? .askMe, for: source)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: modes.map { ($0.key.rawValue, $0.value.rawValue) }))
    }
}
