import Foundation

/// One message in a conversation with Inglenook.
public struct ConversationTurn: Sendable, Equatable {
    public enum Role: String, Sendable { case user, assistant }

    public var role: Role
    /// For the user, the question as asked, without the context block. For Inglenook, its reply.
    public var text: String

    public init(role: Role, text: String) {
        self.role = role
        self.text = text
    }

    /// What the brain sees for this turn. Inglenook's earlier replies are shown in the JSON shape the
    /// brain is asked to answer in, so it keeps answering in that shape.
    public var promptText: String {
        guard role == .assistant else { return text }
        let data = try? JSONSerialization.data(withJSONObject: ["reply": text], options: [.sortedKeys])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? text
    }
}

/// A conversation held in memory while Inglenook is unlocked. Never written to the vault (rule 6):
/// Inglenook's replies are made of calendar and reminder contents.
///
/// It belongs to the brain and the access settings it started with. If either changes, the earlier
/// turns are dropped, so a reply worked out under one brain's view never reaches another brain.
public struct Conversation: Sendable, Equatable {
    /// Earlier turns sent with each question. Apple's on-device model has a small context window.
    public static let maxTurns = 20
    public static let maxOnDeviceTurns = 6

    public private(set) var turns: [ConversationTurn] = []
    public private(set) var brain: BrainKind?
    public private(set) var policy: AccessPolicy?

    public init() {}

    /// The earlier turns to send with the next question, or none if the brain or access changed.
    public func history(brain: BrainKind, policy: AccessPolicy) -> [ConversationTurn] {
        guard self.brain == brain, self.policy == policy else { return [] }
        let limit = brain == .onDevice ? Self.maxOnDeviceTurns : Self.maxTurns
        return Array(turns.suffix(limit))
    }

    /// Records a question and its reply. Starts afresh if the brain or access changed since the last turn.
    public mutating func record(question: String, reply: String, brain: BrainKind, policy: AccessPolicy) {
        if self.brain != brain || self.policy != policy {
            turns = []
            self.brain = brain
            self.policy = policy
        }
        turns.append(ConversationTurn(role: .user, text: question))
        turns.append(ConversationTurn(role: .assistant, text: reply))
    }

    public mutating func clear() {
        self = Conversation()
    }
}
