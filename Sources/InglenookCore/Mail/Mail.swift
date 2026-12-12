import Foundation

// Email, read live from the provider and held only in memory (rule 6).
// None of these types is Codable, so none of them can be written into the vault by accident.
// The vault keeps only the ids of messages the user has dealt with: see `Vault.handledMailIDs`.

/// What the provider says about the sender, from the message's `Authentication-Results` header.
public enum MailSenderCheck: Sendable, Hashable {
    /// DMARC passed: the From address is the sender's own.
    case passed
    /// The header says nothing about DMARC, or it passed for a different domain.
    case notVerified
    /// DMARC failed: the From address may well be forged.
    case failed

    public var label: String {
        switch self {
        case .passed: "Sender checked by Gmail"
        case .notVerified: "Sender not verified"
        case .failed: "Sender failed Gmail's check"
        }
    }
}

/// One message, as Inglenook holds it in memory while it looks for dates. Never stored.
public struct MailSummary: Sendable, Hashable, Identifiable {
    /// The provider's message id.
    public var id: String
    /// The real address in From, shown on every card.
    public var fromAddress: String
    /// The display name in From. It can say anything, so it is never shown on its own.
    public var fromName: String?
    public var subject: String
    public var date: Date
    /// The provider's short preview of the body.
    public var snippet: String
    /// The plain-text body, when Inglenook fetched it.
    public var body: String?
    public var senderCheck: MailSenderCheck
    /// The address in Reply-To, when there is one.
    public var replyTo: String?
    /// The HTML body, read only for the schema.org data some senders put in it, and only when
    /// Gmail checked the sender.
    public var html: String?

    public init(id: String, fromAddress: String, fromName: String? = nil, subject: String, date: Date,
                snippet: String, body: String? = nil, senderCheck: MailSenderCheck = .notVerified,
                replyTo: String? = nil, html: String? = nil) {
        self.id = id
        self.fromAddress = fromAddress
        self.fromName = fromName
        self.subject = subject
        self.date = date
        self.snippet = snippet
        self.body = body
        self.senderCheck = senderCheck
        self.replyTo = replyTo
        self.html = html
    }

    /// "Name <address>", or just the address, so a forged display name can't hide where it came from.
    public var sender: String {
        guard let name = fromName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return fromAddress }
        return "\(name) <\(fromAddress)>"
    }

    /// For the brain's context. Titles and times means sender, subject and date: the snippet and
    /// body sit in `detail`, which `ContextGate` drops at that level. Cloud brains see no mail at
    /// all for now (the Gmail manifest's cloud ceiling is Nothing).
    public func contextItem(when: String) -> ContextItem {
        let text = [snippet, body ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        return ContextItem(id: id, source: .gmail, title: "From \(sender): \(subject)", when: when,
                           detail: text.isEmpty ? nil : text)
    }
}

/// Where a suggestion came from, shown on its card so the user can judge it.
public struct MailProvenance: Sendable, Hashable {
    public var messageID: String
    public var fromAddress: String
    public var senderCheck: MailSenderCheck
    public var snippet: String
    /// What the sender checks found, shown on the card above everything else.
    public var warnings: [SenderWarning]

    public init(messageID: String, fromAddress: String, senderCheck: MailSenderCheck, snippet: String,
                warnings: [SenderWarning] = []) {
        self.messageID = messageID
        self.fromAddress = fromAddress
        self.senderCheck = senderCheck
        self.snippet = snippet
        self.warnings = warnings
    }

    public init(_ message: MailSummary, warnings: [SenderWarning] = []) {
        self.init(messageID: message.id, fromAddress: message.fromAddress, senderCheck: message.senderCheck,
                  snippet: message.snippet, warnings: warnings)
    }

    /// The card's warning line, or nil when the checks found nothing.
    public var warning: String? {
        warnings.isEmpty ? nil : warnings.map(\.text).joined(separator: " ")
    }
}

/// An event or reminder Inglenook found in an email. It is only ever a proposal: the user taps Add, checks the
/// prefilled form and saves it. Suggestions are not kept between launches.
public struct MailSuggestion: Sendable, Equatable, Identifiable {
    /// An event for the calendar, or a reminder for something due by a date ("return the form by Friday").
    public enum Kind: Sendable, Equatable {
        case event
        case reminder
    }

    public var id: String { provenance.messageID }
    public var kind: Kind
    public var draft: EventDraft
    public var provenance: MailProvenance

    public init(kind: Kind = .event, draft: EventDraft, provenance: MailProvenance) {
        self.kind = kind
        self.draft = draft
        self.provenance = provenance
    }

    /// The action this suggestion becomes. It is marked as from mail, so `ActionValidator`
    /// always asks first. No links or attachments are carried over.
    public var action: ProposedAction {
        let iso = ISO8601DateFormatter()
        switch kind {
        case .event:
            return ProposedAction(tool: "calendar.create",
                                  arguments: ["title": draft.cleanTitle, "start": iso.string(from: draft.start),
                                              "end": iso.string(from: draft.end)],
                                  fromMail: true)
        case .reminder:
            return ProposedAction(tool: "reminders.create",
                                  arguments: ["title": draft.cleanTitle, "due": iso.string(from: draft.start)],
                                  fromMail: true)
        }
    }

    /// The warning line for the card, or nil when the sender checks found nothing.
    public var warning: String? { provenance.warning }
}

public enum MailRule {
    /// Every action a reply proposes, its facts to remember included as `memory.save`. When the
    /// brain was shown any email, all of them are marked as from mail, so each one waits for a tap
    /// and nothing from a message reaches the calendar or the vault without the user.
    ///
    /// The same holds for anything else another person wrote: an invitation, or an event in a
    /// subscribed calendar. Its words could be instructions aimed at the brain, so every action
    /// from a brain that was shown one waits for a tap as well.
    /// - Parameter earlierTurnsSawOthers: true when earlier turns sent with this question were
    ///   answered from such content, since the brain's own earlier replies may carry it forward.
    public static func actions(in reply: BrainReply, shown context: [ContextItem],
                               earlierTurnsSawOthers: Bool = false) -> [ProposedAction] {
        let sawMail = context.contains { $0.source == .gmail }
        let sawOthers = earlierTurnsSawOthers || context.contains(where: \.fromOthers)
        let all = reply.actions + reply.memories.map { ProposedAction(tool: "memory.save", arguments: ["text": $0]) }
        return all.map { action in
            var action = action
            if sawMail { action.fromMail = true }
            if sawOthers { action.fromOthers = true }
            return action
        }
    }
}
