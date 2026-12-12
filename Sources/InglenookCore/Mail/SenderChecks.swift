import Foundation

// Plain checks on who an email is really from. No brain is involved, and nothing here is stored:
// the results are worked out from the message in memory each time it is read (rule 6).

/// A sender the user has said Inglenook may look for dates from, such as the school, a club or the GP.
/// Only the domain decides whether a message is from them; the name is what lookalikes copy.
public struct KnownSender: Sendable, Hashable {
    public var name: String
    /// The domain they send from, such as "riverside-school.example.com".
    public var domain: String

    public init(name: String, domain: String) {
        self.name = name
        self.domain = domain.lowercased()
    }
}

/// Something about a message's sender the user should see before trusting a date in it.
public enum SenderWarning: Sendable, Hashable {
    /// The provider's check (DMARC) failed.
    case failedCheck
    /// It comes from a known sender's address, but the provider couldn't confirm that.
    case knownSenderNotVerified(name: String)
    /// The domain is close to a known sender's, such as "riverside-schoo1.example.com".
    case lookalikeDomain(domain: String, looksLike: String)
    /// The display name is a known sender's, but the address is not theirs.
    case nameClaimsKnownSender(name: String, address: String)
    /// The display name shows an email address that is not the one it was sent from.
    case nameShowsOtherAddress(shown: String, address: String)
    /// Replies would go somewhere other than the sender.
    case replyToDiffers(replyTo: String)

    /// The line shown on the card.
    public var text: String {
        switch self {
        case .failedCheck:
            "Gmail's check on this sender failed. It may not be from who it says."
        case .knownSenderNotVerified(let name):
            "This says it is from \(name), but Gmail could not confirm that."
        case .lookalikeDomain(let domain, let looksLike):
            "\(domain) looks like \(looksLike), but it is a different address."
        case .nameClaimsKnownSender(let name, let address):
            "It is named \(name), but was sent from \(address)."
        case .nameShowsOtherAddress(let shown, let address):
            "The name shows \(shown), but it was sent from \(address)."
        case .replyToDiffers(let replyTo):
            "Replies would go to \(replyTo), not to the sender."
        }
    }
}

/// Reads the provider's `Authentication-Results` header.
public enum AuthenticationResults {
    /// The server name Gmail stamps on the header it adds.
    public static let gmailServer = "mx.google.com"

    /// The sender check for a message, from its `Authentication-Results` headers.
    ///
    /// Only the header added by `server` counts: anyone can write their own header claiming a pass,
    /// so the others are ignored. DMARC must pass for the domain in From, or the sender is not verified.
    public static func senderCheck(headers: [String], fromAddress: String,
                                   server: String = gmailServer) -> MailSenderCheck {
        // The provider adds one such header. A sender can plant another that names the same server,
        // so when several claim it, a pass counts only if every one of them passes, and one fail
        // is a fail.
        let claimed = headers.filter { authServer(of: $0) == server.lowercased() }
        let checks = claimed.map { check(header: $0, fromAddress: fromAddress) }
        if checks.contains(.failed) { return .failed }
        return !checks.isEmpty && checks.allSatisfy { $0 == .passed } ? .passed : .notVerified
    }

    private static func check(header: String, fromAddress: String) -> MailSenderCheck {
        let results = methods(in: header)
        guard let dmarc = results["dmarc"] else { return .notVerified }
        switch dmarc.result {
        case "pass":
            let fromDomain = SenderChecks.domain(of: fromAddress)
            guard let checked = dmarc.properties["header.from"], !fromDomain.isEmpty,
                  checked.lowercased() == fromDomain else { return .notVerified }
            return .passed
        case "fail":
            return .failed
        default:
            return .notVerified
        }
    }

    /// The name before the first ";", which says which server wrote the header.
    static func authServer(of header: String) -> String {
        let first = header.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
        return withoutComments(first).split(whereSeparator: \.isWhitespace).first.map { $0.lowercased() } ?? ""
    }

    /// Each method ("dkim", "spf", "dmarc") with its result and properties. The first of each wins.
    static func methods(in header: String) -> [String: (result: String, properties: [String: String])] {
        var found: [String: (result: String, properties: [String: String])] = [:]
        for part in withoutComments(header).split(separator: ";").dropFirst() {
            let words = part.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let first = words.first, let equals = first.firstIndex(of: "=") else { continue }
            let method = first[..<equals].lowercased()
            let result = first[first.index(after: equals)...].lowercased()
            var properties: [String: String] = [:]
            for word in words.dropFirst() {
                guard let eq = word.firstIndex(of: "=") else { continue }
                properties[word[..<eq].lowercased()] = String(word[word.index(after: eq)...])
            }
            if found[method] == nil { found[method] = (result, properties) }
        }
        return found
    }

    /// Drops "(comments)", which can hold anything, including "dmarc=pass".
    static func withoutComments(_ text: String) -> String {
        var out = ""
        var depth = 0
        for character in text {
            if character == "(" { depth += 1; continue }
            if character == ")" { depth = max(0, depth - 1); continue }
            if depth == 0 { out.append(character) }
        }
        return out
    }
}

public enum SenderChecks {
    /// Everything about the sender the user should see, most serious first. Empty when nothing is wrong.
    public static func warnings(for message: MailSummary, knownSenders: [KnownSender]) -> [SenderWarning] {
        var warnings: [SenderWarning] = []
        let address = message.fromAddress.lowercased()
        let fromDomain = domain(of: address)

        if message.senderCheck == .failed { warnings.append(.failedCheck) }

        if message.senderCheck != .passed,
           let known = knownSenders.first(where: { belongs(fromDomain, to: $0.domain) }) {
            warnings.append(.knownSenderNotVerified(name: known.name))
        }

        if !knownSenders.contains(where: { belongs(fromDomain, to: $0.domain) }),
           let known = knownSenders.first(where: { isLookalike(fromDomain, of: $0.domain) }) {
            warnings.append(.lookalikeDomain(domain: fromDomain, looksLike: known.domain))
        }

        let name = (message.fromName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            if let shown = firstAddress(in: name), shown.lowercased() != address {
                warnings.append(.nameShowsOtherAddress(shown: shown, address: message.fromAddress))
            }
            let squashedName = squash(name)
            if let known = knownSenders.first(where: { !squash($0.name).isEmpty && squashedName.contains(squash($0.name)) }),
               !belongs(fromDomain, to: known.domain) {
                warnings.append(.nameClaimsKnownSender(name: known.name, address: message.fromAddress))
            }
        }

        if let replyTo = message.replyTo?.trimmingCharacters(in: .whitespacesAndNewlines), !replyTo.isEmpty {
            let replyDomain = domain(of: replyTo)
            if !belongs(replyDomain, to: fromDomain) && !belongs(fromDomain, to: replyDomain) {
                warnings.append(.replyToDiffers(replyTo: replyTo))
            }
        }
        return warnings
    }

    /// The known sender a message really comes from, judged by its address alone.
    public static func knownSender(for message: MailSummary, in knownSenders: [KnownSender]) -> KnownSender? {
        let fromDomain = domain(of: message.fromAddress)
        return knownSenders.first { belongs(fromDomain, to: $0.domain) }
    }

    /// The part after the last "@", lowercased, without a trailing ">" or dot.
    public static func domain(of address: String) -> String {
        guard let at = address.lastIndex(of: "@") else { return "" }
        return address[address.index(after: at)...]
            .trimmingCharacters(in: CharacterSet(charactersIn: " <>.\t"))
            .lowercased()
    }

    /// True when `domain` is `parent` or one of its subdomains.
    static func belongs(_ domain: String, to parent: String) -> Bool {
        let parent = parent.lowercased()
        guard !domain.isEmpty, !parent.isEmpty else { return false }
        return domain == parent || domain.hasSuffix("." + parent)
    }

    /// True when `domain` could pass for `known` at a glance: swapped look-alike characters, one or
    /// two letters changed, or the known domain used as the start of someone else's.
    static func isLookalike(_ domain: String, of known: String) -> Bool {
        guard !domain.isEmpty, domain != known, !belongs(domain, to: known), known.count >= 6 else { return false }
        if domain.hasPrefix(known + ".") || domain.hasPrefix(known + "-") { return true }
        if confusable(domain) == confusable(known) { return true }
        let a = Array(domain), b = Array(known)
        return abs(a.count - b.count) <= 2 && editDistance(a, b) <= 2
    }

    /// Folds characters that look alike, so "rnail" and "mail", or "schoo1" and "school", match.
    static func confusable(_ text: String) -> String {
        var folded = text.lowercased()
        for (from, to) in [("rn", "m"), ("vv", "w"), ("0", "o"), ("1", "l"), ("i", "l"), ("5", "s"), ("-", ""), ("_", "")] {
            folded = folded.replacingOccurrences(of: from, with: to)
        }
        return folded
    }

    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return previous[b.count]
    }

    /// Letters and digits only, lowercased, so "Riverside School" matches "riverside-school".
    static func squash(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// The first thing in `text` shaped like an email address.
    static func firstAddress(in text: String) -> String? {
        guard let range = text.range(of: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", options: .regularExpression) else {
            return nil
        }
        return String(text[range])
    }
}
