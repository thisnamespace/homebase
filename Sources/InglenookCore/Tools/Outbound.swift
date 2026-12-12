import Foundation

// Actions that leave the house (roadmap 2.7). Inglenook never sends anything itself: it fills in
// iOS's own sheet, or opens Shortcuts by name, after the user's Confirm tap, and the message goes
// only when they tap Send there. Each draft lives in memory until its sheet closes and is never
// written to the vault (rule 6).

/// Splits a "to" argument into phone numbers, email addresses and anything else, such as a name.
public enum Recipients {
    public static func split(_ text: String?) -> [String] {
        (text ?? "").split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Digits with the usual separators, and between 3 and 15 digits, as in "+44 7700 900123".
    public static func isPhoneNumber(_ text: String) -> Bool {
        let allowed = Set("0123456789+-() ")
        let digits = text.filter(\.isNumber).count
        return !text.isEmpty && text.allSatisfy { allowed.contains($0) } && (3...15).contains(digits)
    }

    /// One "@", no spaces, and a dot in the part after it.
    public static func isEmailAddress(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !text.contains(where: \.isWhitespace) else { return false }
        let domain = parts[1]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".")
    }

    /// "Sam", "Sam and Alex", "Sam, Alex and Jo".
    public static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }
}

/// A message for the Messages sheet, from `messages.draft`.
public struct OutgoingMessage: Sendable, Hashable {
    public static let tool = "messages.draft"
    /// Who the brain named, as it named them, for the sentence on the card.
    public var named: [String]
    /// The phone numbers and email addresses among them, for the sheet's To field. A name such as
    /// "Sam" isn't a number, so the user picks Sam in the sheet.
    public var addresses: [String]
    public var body: String

    public init?(arguments: [String: String]) {
        let body = (arguments["body"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        named = Recipients.split(arguments["to"])
        addresses = named.filter { Recipients.isPhoneNumber($0) || Recipients.isEmailAddress($0) }
        self.body = body
    }

    /// The names that aren't addresses, for "Choose Sam in the message".
    public var namesToPick: [String] { named.filter { !addresses.contains($0) } }
}

/// An email for the Mail sheet, or a `mailto:` link on the Mac, from `mail.draft`.
public struct OutgoingEmail: Sendable, Hashable {
    public static let tool = "mail.draft"
    public var named: [String]
    /// The email addresses among them. Anything else is left for the user to fill in.
    public var addresses: [String]
    public var subject: String
    public var body: String

    public init?(arguments: [String: String]) {
        subject = (arguments["subject"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        body = (arguments["body"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subject.isEmpty || !body.isEmpty else { return nil }
        named = Recipients.split(arguments["to"])
        addresses = named.filter(Recipients.isEmailAddress)
    }

    /// For the Mac, where the system's mail app opens it with everything filled in.
    public var mailtoURL: URL? {
        var query: [String] = []
        if !subject.isEmpty { query.append("subject=" + Self.encode(subject)) }
        if !body.isEmpty { query.append("body=" + Self.encode(body)) }
        let to = addresses.map { Self.encode($0, keeping: "@+") }.joined(separator: ",")
        return URL(string: "mailto:" + to + (query.isEmpty ? "" : "?" + query.joined(separator: "&")))
    }

    static func encode(_ text: String, keeping extra: String = "") -> String {
        URLText.encode(text, keeping: extra)
    }
}

/// Opens a Shortcut by name, from `shortcuts.run`. Only a name on the user's list: Inglenook never
/// builds, downloads or changes a Shortcut (rule 5).
public enum ShortcutLink {
    public static let tool = "shortcuts.run"

    public static func url(name: String) -> URL? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return URL(string: "shortcuts://run-shortcut?name=" + URLText.encode(name))
    }
}

enum URLText {
    /// Percent-encodes everything except unreserved characters, so "&", "=", "+" and "#" in a
    /// subject or a name can't change the link.
    static func encode(_ text: String, keeping extra: String = "") -> String {
        let unreserved = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~" + extra
        return text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: unreserved)) ?? ""
    }
}

/// An event as an .ics file, for `calendar.invite`. It carries the title, the times and the place,
/// never the notes. The app writes it to a temporary folder and deletes it when the share sheet closes.
public enum InviteFile {
    public static let tool = "calendar.invite"

    public static func ics(for event: FamilyEvent, uid: String, now: Date, calendar: Calendar = .current) -> String {
        var lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Inglenook//Inglenook//EN",
            "METHOD:PUBLISH",
            "BEGIN:VEVENT",
            "UID:\(uid)",
            "DTSTAMP:\(utc(now))"
        ]
        if event.isAllDay {
            let start = calendar.startOfDay(for: event.start)
            // In an .ics file an all-day event ends at the start of the day after its last day.
            var end = calendar.startOfDay(for: event.end)
            if event.end > end { end = calendar.date(byAdding: .day, value: 1, to: end) ?? end }
            if end <= start { end = calendar.date(byAdding: .day, value: 1, to: start) ?? start }
            lines.append("DTSTART;VALUE=DATE:\(day(start, calendar))")
            lines.append("DTEND;VALUE=DATE:\(day(end, calendar))")
        } else {
            lines.append("DTSTART:\(utc(event.start))")
            lines.append("DTEND:\(utc(max(event.end, event.start)))")
        }
        lines.append("SUMMARY:\(escape(event.title))")
        if let location = event.location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty {
            lines.append("LOCATION:\(escape(location))")
        }
        lines += ["END:VEVENT", "END:VCALENDAR"]
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    /// "Swimming.ics", with anything a file name can't hold taken out.
    public static func fileName(for event: FamilyEvent) -> String {
        let bad = Set("/\\:*?\"<>|\n\r\t")
        let cleaned = String(event.title.filter { !bad.contains($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
        let name = cleaned.isEmpty ? "Event" : String(cleaned.prefix(60))
        return name + ".ics"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
    }

    /// Lines longer than 75 bytes continue on the next line after a space (RFC 5545, 3.1).
    static func fold(_ line: String) -> String {
        var result = "", count = 0
        for character in line {
            let size = String(character).utf8.count
            if count + size > 75 {
                result += "\r\n "
                count = 1
            }
            result.append(character)
            count += size
        }
        return result
    }

    static func utc(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }

    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// The plain sentence on the card for an action that leaves the device. Never a tool name.
public enum OutboundSentence {
    /// Nil for an action that stays on the device.
    /// - Parameter event: the event an invite is for, if Inglenook can read it.
    public static func describe(_ action: ProposedAction, event: FamilyEvent? = nil,
                                timeZone: TimeZone = .current) -> String? {
        let a = action.arguments
        switch action.tool {
        case OutgoingMessage.tool:
            let draft = OutgoingMessage(arguments: a)
            let body = preview(draft?.body ?? a["body"] ?? "")
            let to = draft?.named ?? []
            return to.isEmpty ? "Write a message: \(body)" : "Message \(Recipients.list(to)): \(body)"
        case OutgoingEmail.tool:
            let draft = OutgoingEmail(arguments: a)
            let about = preview(draft.map { $0.subject.isEmpty ? $0.body : $0.subject } ?? "")
            let to = draft?.named ?? []
            return to.isEmpty ? "Write an email: \(about)" : "Email \(Recipients.list(to)): \(about)"
        case InviteFile.tool:
            guard let event else { return "Share an event invite" }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_GB")
            formatter.timeZone = timeZone
            formatter.dateFormat = event.isAllDay ? "EEE d MMM" : "EEE d MMM 'at' HH:mm"
            return "Share the invite for \(event.title), \(formatter.string(from: event.start))"
        case ShortcutLink.tool:
            return "Run the Shortcut \u{201C}\(a["name"] ?? "?")\u{201D}"
        default:
            return nil
        }
    }

    /// The first line, cut to 80 characters.
    static func preview(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.count > 80 ? String(line.prefix(79)) + "\u{2026}" : line
    }
}
