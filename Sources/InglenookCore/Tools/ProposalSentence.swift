import Foundation

/// The words on a card under "Waiting for you" for a change to something that already exists.
/// The Confirm tap is what rule 4 rests on, so the card names what it would change: "Delete an
/// event" tells the user nothing about which one.
public enum ProposalSentence {
    /// How many titles a card lists before "and 3 more".
    public static let maxTitles = 5
    public static let maxTitleLength = 60

    /// "Delete event: Swimming", or "Delete 3 events: Swimming, Dentist and Party".
    /// - Parameters:
    ///   - verb: "Delete" or "Tick off".
    ///   - titles: the titles Inglenook read for the ids the proposal named, in order.
    public static func naming(_ verb: String, _ titles: [String], singular: String, plural: String) -> String {
        let titles = titles.map(clean)
        guard titles.count != 1 else { return "\(verb) \(singular): \(titles[0])" }
        var shown = Array(titles.prefix(maxTitles))
        if titles.count > maxTitles { shown.append("\(titles.count - maxTitles) more") }
        return "\(verb) \(titles.count) \(plural): \(Recipients.list(shown))"
    }

    /// One line, cut to `maxTitleLength`, so a title can't push the card's own words off it or
    /// pass itself off as a second line.
    public static func clean(_ title: String) -> String {
        let line = title.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return "Untitled" }
        return line.count > maxTitleLength ? String(line.prefix(maxTitleLength - 1)) + "\u{2026}" : line
    }
}
