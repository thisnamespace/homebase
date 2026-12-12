import Foundation

/// A kind of photo PhotoKit can tell from metadata alone, without looking at the photo.
public enum PhotoKind: String, CaseIterable, Sendable, Hashable, Comparable {
    case screenshot, selfie, live, portrait, panorama, burst
    /// Marks rather than types: a query asking for these wants all of them.
    case favourite, edited

    /// Types are alternatives ("screenshots and selfies" wants either); marks narrow the search.
    public var isMark: Bool { self == .favourite || self == .edited }

    /// The label a person or a brain sees.
    public var label: String {
        switch self {
        case .live: "live photo"
        default: rawValue
        }
    }

    public static func < (a: PhotoKind, b: PhotoKind) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// A word the person typed and the Vision labels it stands for. "sea" looks for `ocean` or `shore`.
public struct PhotoLabel: Sendable, Hashable {
    public let word: String
    public let identifiers: Set<String>

    public init(word: String, identifiers: Set<String>) {
        self.word = word
        self.identifiers = identifiers
    }
}

/// How far back the Find screen looks inside photos when the line names no dates. Looking inside means
/// reading a preview and running Vision on the device, so the person chooses how much.
public enum PhotoLookRange: String, CaseIterable, Sendable, Hashable, Identifiable {
    case week, month, threeMonths, year

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .week: "Last 7 days"
        case .month: "Last 30 days"
        case .threeMonths: "Last 3 months"
        case .year: "Last 12 months"
        }
    }

    public func interval(now: Date, calendar: Calendar) -> DateInterval {
        let start: Date? = switch self {
        case .week: calendar.date(byAdding: .day, value: -7, to: now)
        case .month: calendar.date(byAdding: .day, value: -30, to: now)
        case .threeMonths: calendar.date(byAdding: .month, value: -3, to: now)
        case .year: calendar.date(byAdding: .month, value: -12, to: now)
        }
        return DateInterval(start: start ?? now, end: now)
    }
}

/// What a typed line asks for: "screenshots last week", "dog", "photos from Saturday", "receipts saying
/// \"Harbour Café\"". Parsed by fixed rules, with no model, so it works with no brain (rule 12) and the
/// same line always means the same thing.
///
/// - Dates: today, yesterday, this or last week, month or year, the last N days, weeks or months, a
///   weekday (the most recent one, today included; "last Saturday" means before today), a month with or
///   without a year (the most recent one), or a year.
/// - Kinds from metadata: screenshots, selfies, live photos, portraits, panoramas, bursts, favourites, edited.
/// - Labels from a fixed list of everyday words, each standing for one or more Vision labels.
/// - Text: anything in quotes, anything after "saying" or "with the words", and any word left over. Looked
///   for in the text in a photo and, from iOS 27, its caption and keywords.
/// - "near" is noted but not looked up: Inglenook never turns a place name into coordinates (plan rule 7).
///   Near means near another photo, from a result.
public struct PhotoQuery: Sendable, Hashable {
    public var kinds: Set<PhotoKind> = []
    /// Created on or after `from` and before `until`.
    public var from: Date?
    public var until: Date?
    /// The words that set the dates, as typed: "last week".
    public var datePhrase: String?
    public var labels: [PhotoLabel] = []
    /// Words and quoted phrases to find in a photo's text. All must be there.
    public var text: [String] = []
    /// The line named a place. Inglenook doesn't look places up.
    public var mentionsPlace = false

    public init(kinds: Set<PhotoKind> = [], from: Date? = nil, until: Date? = nil, datePhrase: String? = nil,
                labels: [PhotoLabel] = [], text: [String] = [], mentionsPlace: Bool = false) {
        self.kinds = kinds
        self.from = from
        self.until = until
        self.datePhrase = datePhrase
        self.labels = labels
        self.text = text
        self.mentionsPlace = mentionsPlace
    }

    public var hasDates: Bool { from != nil || until != nil }

    /// True when answering means looking inside photos with Vision, not just reading metadata.
    public var needsLooking: Bool { !labels.isEmpty || !text.isEmpty }

    public var isEmpty: Bool { kinds.isEmpty && !hasDates && labels.isEmpty && text.isEmpty }

    /// The query without its text: what a brain may ask for. Labels, kinds and dates stay.
    public var withoutText: PhotoQuery {
        var copy = self
        copy.text = []
        return copy
    }

    // MARK: Matching

    /// The metadata test: dates, types and marks.
    public func matches(created: Date?, kinds photoKinds: Set<PhotoKind>) -> Bool {
        if hasDates {
            guard let created else { return false }
            if let from, created < from { return false }
            if let until, created >= until { return false }
        }
        let types = kinds.filter { !$0.isMark }
        if !types.isEmpty && types.isDisjoint(with: photoKinds) { return false }
        return kinds.filter(\.isMark).isSubset(of: photoKinds)
    }

    /// The labels the photo has that the query asked for, by the word typed. Nil when a word has no match.
    /// - Parameter seen: Vision's labels for the photo, and on iOS 27 its keywords, lowercased.
    public func matchedLabels(_ seen: Set<String>) -> [String]? {
        var matched: [String] = []
        for label in labels {
            guard !label.identifiers.isDisjoint(with: seen) || seen.contains(label.word) else { return nil }
            matched.append(label.word)
        }
        return matched
    }

    /// True when every word and phrase is in the text, ignoring case and accents.
    public func matchesText(_ found: String) -> Bool {
        let haystack = Self.fold(found)
        return text.allSatisfy { haystack.contains(Self.fold($0)) }
    }

    /// The dates to look inside: the line's own, else the range the person chose.
    public func lookInterval(_ range: PhotoLookRange, now: Date, calendar: Calendar) -> DateInterval {
        guard hasDates else { return range.interval(now: now, calendar: calendar) }
        let start = from ?? .distantPast
        return DateInterval(start: start, end: max(start, until ?? now))
    }

    /// What Inglenook understood, for the person to check: "screenshots, last week, dog, “invoice”".
    public var summary: String {
        var parts: [String] = []
        let types = kinds.filter { !$0.isMark }.sorted().map { $0.label + "s" }
        if !types.isEmpty { parts.append(types.joined(separator: " or ")) }
        parts += kinds.filter(\.isMark).sorted().map { $0 == .favourite ? "favourites" : "edited" }
        if let datePhrase { parts.append(datePhrase) }
        parts += labels.map(\.word)
        parts += text.map { "“\($0)”" }
        return parts.joined(separator: ", ")
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

// MARK: Parsing

extension PhotoQuery {
    public static func parse(_ line: String, now: Date, calendar: Calendar = .current) -> PhotoQuery {
        var query = PhotoQuery()
        var rest = line

        // Quoted phrases are text, word for word.
        for (open, close) in [("\"", "\""), ("“", "”")] {
            while let start = rest.range(of: open),
                  let end = rest.range(of: close, range: start.upperBound..<rest.endIndex) {
                let phrase = rest[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespaces)
                if !phrase.isEmpty { query.text.append(phrase) }
                rest.removeSubrange(start.lowerBound..<end.upperBound)
                rest.insert(" ", at: start.lowerBound)
            }
        }

        let words = tokens(rest)
        var used = [Bool](repeating: false, count: words.count)

        if let found = dates(in: words, now: now, calendar: calendar) {
            query.from = found.interval.start
            query.until = found.interval.end
            query.datePhrase = words[found.range].joined(separator: " ")
            for index in found.range { used[index] = true }
        }

        // "saying ...", "with the words ...": the rest of the line is text.
        if let marker = textMarker(in: words, used: used) {
            let after = marker.upperBound..<words.count
            query.text += after.filter { !used[$0] }.map { words[$0] }
            for index in marker.lowerBound..<words.count { used[index] = true }
        }

        var index = 0
        while index < words.count {
            defer { index += 1 }
            guard !used[index] else { continue }
            let word = words[index]

            if index + 1 < words.count, !used[index + 1],
               let label = labelWords["\(word) \(words[index + 1])"] {
                query.labels.append(PhotoLabel(word: "\(word) \(words[index + 1])", identifiers: label))
                used[index + 1] = true
                continue
            }
            if word == "live", index + 1 < words.count, ["photo", "photos"].contains(words[index + 1]) {
                query.kinds.insert(.live)
                used[index + 1] = true
                continue
            }
            if let kind = kindWords[word] {
                query.kinds.insert(kind)
                continue
            }
            if let found = label(for: word) {
                if !query.labels.contains(where: { $0.word == found.word }) {
                    query.labels.append(PhotoLabel(word: found.word, identifiers: found.identifiers))
                }
                continue
            }
            if word == "near" || word == "nearby" {
                // The place after it is never looked up: drop the words up to the next known one.
                query.mentionsPlace = true
                while index + 1 < words.count, !used[index + 1], isPlaceWord(words[index + 1]) {
                    index += 1
                    used[index] = true
                }
                continue
            }
            if stopWords.contains(word) { continue }
            query.text.append(word)
        }
        return query
    }

    /// Lowercased words, with punctuation other than apostrophes and hyphens taken out.
    static func tokens(_ text: String) -> [String] {
        let kept = text.lowercased().map { character -> Character in
            character.isLetter || character.isNumber || character == "'" || character == "’" || character == "-" ? character : " "
        }
        return String(kept).split(separator: " ").map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "'’-")) }
            .filter { !$0.isEmpty }
    }

    private static func isPlaceWord(_ word: String) -> Bool {
        kindWords[word] == nil && label(for: word) == nil && !stopWords.contains(word)
            && weekday(word) == nil && month(word) == nil && !["last", "this", "today", "yesterday"].contains(word)
    }

    private static func textMarker(in words: [String], used: [Bool]) -> Range<Int>? {
        let markers: [[String]] = [
            ["with", "the", "words"], ["with", "the", "word"], ["with", "words"], ["with", "word"],
            ["with", "text"], ["that", "says"], ["that", "say"], ["saying"], ["says"], ["containing"]
        ]
        for start in words.indices where !used[start] {
            for marker in markers where start + marker.count <= words.count {
                if Array(words[start..<start + marker.count]) == marker { return start..<start + marker.count }
            }
        }
        return nil
    }

    // MARK: Dates

    private static func dates(in words: [String], now: Date, calendar: Calendar) -> (interval: DateInterval, range: Range<Int>)? {
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        func period(_ unit: Calendar.Component, back: Int) -> DateInterval? {
            guard let current = calendar.dateInterval(of: unit, for: now) else { return nil }
            guard back > 0 else { return current }
            guard let earlier = calendar.date(byAdding: unit, value: -back, to: current.start) else { return nil }
            return calendar.dateInterval(of: unit, for: earlier)
        }

        for (index, word) in words.enumerated() {
            let next = index + 1 < words.count ? words[index + 1] : nil
            let afterNext = index + 2 < words.count ? words[index + 2] : nil

            switch word {
            case "today":
                return (DateInterval(start: today, end: day(1)), index..<index + 1)
            case "yesterday":
                return (DateInterval(start: day(-1), end: today), index..<index + 1)
            case "this", "last", "past":
                if let next, let unit = periodUnit(next) {
                    if word == "past", let start = calendar.date(byAdding: unit, value: -1, to: now) {
                        return (DateInterval(start: start, end: now), index..<index + 2)
                    }
                    if word != "past", let interval = period(unit, back: word == "last" ? 1 : 0) {
                        return (interval, index..<index + 2)
                    }
                }
                if word != "this", let next, let count = number(next), let afterNext, let unit = rollingUnit(afterNext),
                   let start = calendar.date(byAdding: unit, value: -count, to: now) {
                    return (DateInterval(start: start, end: now), index..<index + 3)
                }
                if word == "last", let next, let weekday = weekday(next) {
                    let interval = mostRecent(weekday: weekday, today: today, includingToday: false, calendar: calendar)
                    return (interval, index..<index + 2)
                }
            default:
                break
            }
            if let weekday = weekday(word) {
                return (mostRecent(weekday: weekday, today: today, includingToday: true, calendar: calendar), index..<index + 1)
            }
            if let month = month(word) {
                let year = next.flatMap(year)
                if let interval = monthInterval(month, year: year, now: now, calendar: calendar) {
                    return (interval, index..<index + (year == nil ? 1 : 2))
                }
            }
            if let year = year(word),
               let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
               let interval = calendar.dateInterval(of: .year, for: start) {
                return (interval, index..<index + 1)
            }
        }
        return nil
    }

    private static func periodUnit(_ word: String) -> Calendar.Component? {
        switch word {
        case "week": .weekOfYear
        case "month": .month
        case "year": .year
        default: nil
        }
    }

    private static func rollingUnit(_ word: String) -> Calendar.Component? {
        switch word {
        case "day", "days": .day
        case "week", "weeks": .weekOfYear
        case "month", "months": .month
        case "year", "years": .year
        default: nil
        }
    }

    private static func number(_ word: String) -> Int? {
        if let value = Int(word), value > 0, value < 1000 { return value }
        let names = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        return names.firstIndex(of: word).map { $0 + 1 }
    }

    /// Sunday is 1, as `Calendar` counts.
    private static func weekday(_ word: String) -> Int? {
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let index = names.firstIndex(of: word) { return index + 1 }
        if word.hasSuffix("s"), let index = names.firstIndex(of: String(word.dropLast())) { return index + 1 }
        return nil
    }

    private static func month(_ word: String) -> Int? {
        let names = ["january", "february", "march", "april", "may", "june", "july", "august", "september",
                     "october", "november", "december"]
        if let index = names.firstIndex(of: word) { return index + 1 }
        let short = ["jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec"]
        let shortMonths = [1, 2, 3, 4, 6, 7, 8, 9, 9, 10, 11, 12]
        return short.firstIndex(of: word).map { shortMonths[$0] }
    }

    private static func year(_ word: String) -> Int? {
        guard word.count == 4, let value = Int(word), (1900...2199).contains(value) else { return nil }
        return value
    }

    private static func mostRecent(weekday: Int, today: Date, includingToday: Bool, calendar: Calendar) -> DateInterval {
        var back = (calendar.component(.weekday, from: today) - weekday + 7) % 7
        if back == 0 && !includingToday { back = 7 }
        let start = calendar.date(byAdding: .day, value: -back, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return DateInterval(start: start, end: end)
    }

    /// The month in the year given, else the most recent one: "March" in February means last March.
    private static func monthInterval(_ month: Int, year: Int?, now: Date, calendar: Calendar) -> DateInterval? {
        var chosen = year ?? calendar.component(.year, from: now)
        if year == nil, month > calendar.component(.month, from: now) { chosen -= 1 }
        guard let start = calendar.date(from: DateComponents(year: chosen, month: month, day: 1)) else { return nil }
        return calendar.dateInterval(of: .month, for: start)
    }

    // MARK: Words

    static let kindWords: [String: PhotoKind] = [
        "screenshot": .screenshot, "screenshots": .screenshot,
        "selfie": .selfie, "selfies": .selfie,
        "portrait": .portrait, "portraits": .portrait,
        "panorama": .panorama, "panoramas": .panorama, "pano": .panorama, "panos": .panorama,
        "burst": .burst, "bursts": .burst,
        "favourite": .favourite, "favourites": .favourite, "favorite": .favourite, "favorites": .favourite,
        "fave": .favourite, "faves": .favourite,
        "edited": .edited
    ]

    static let stopWords: Set<String> = [
        "photo", "photos", "picture", "pictures", "pic", "pics", "image", "images", "shot", "shots", "snap", "snaps",
        "of", "from", "on", "in", "at", "to", "for", "by", "with", "and", "or", "the", "a", "an", "my", "our", "your",
        "me", "us", "i", "we", "it", "them", "they", "show", "find", "look", "up", "all", "any", "some", "every", "taken", "took", "that",
        "which", "was", "were", "is", "are", "there", "please", "one", "ones", "where", "when", "this", "last", "past"
    ]

    /// The fixed list of everyday words and the Vision labels each stands for. Every identifier is in
    /// `ClassifyImageRequest().supportedIdentifiers` (checked on the iOS 27.2 SDK, 10 Dec 2026).
    static let labelWords: [String: Set<String>] = [
        "dog": ["dog"], "puppy": ["dog"], "cat": ["cat", "kitten"], "kitten": ["kitten", "cat"],
        "pet": ["dog", "cat", "rabbit"], "rabbit": ["rabbit"], "horse": ["horse"], "bird": ["bird"],
        "fish": ["fish"], "sheep": ["sheep"], "cow": ["cow"], "animal": ["animal"], "butterfly": ["butterfly"],
        "insect": ["insect"],
        "beach": ["beach", "shore", "sand"], "sea": ["ocean", "shore"], "seaside": ["beach", "shore"],
        "ocean": ["ocean"], "sand": ["sand"], "lake": ["lake"], "river": ["river"], "waterfall": ["waterfall"],
        "mountain": ["mountain"], "hills": ["mountain"], "forest": ["forest"], "woods": ["forest"],
        "tree": ["tree"], "flower": ["flower"], "plant": ["plant"], "garden": ["garden"], "grass": ["grass"],
        "park": ["park"], "playground": ["playground"], "snow": ["snow", "snowman"], "snowman": ["snowman"],
        "sky": ["sky"], "sunset": ["sunset_sunrise"], "sunrise": ["sunset_sunrise"], "rainbow": ["rainbow"],
        "stars": ["night_sky"], "night sky": ["night_sky"], "desert": ["desert"], "pier": ["pier"],
        "harbour": ["harbour"], "harbor": ["harbour"], "lighthouse": ["lighthouse"], "castle": ["castle"],
        "bridge": ["bridge"], "building": ["building"], "city": ["cityscape"], "museum": ["museum"], "zoo": ["zoo"],
        "camping": ["camping", "tent"], "tent": ["tent"], "hiking": ["hiking"], "walk": ["hiking"],
        "food": ["food"], "meal": ["food"], "dinner": ["food"], "lunch": ["food"], "breakfast": ["food"],
        "cake": ["cake", "birthday_cake"], "birthday": ["birthday_cake"], "birthday cake": ["birthday_cake"],
        "pizza": ["pizza"], "pasta": ["pasta"], "sushi": ["sushi"], "burger": ["hamburger"], "sandwich": ["sandwich"],
        "salad": ["salad"], "bread": ["bread"], "cookie": ["cookie"], "biscuit": ["cookie"], "chocolate": ["chocolate"],
        "ice cream": ["ice_cream"], "dessert": ["dessert"], "fruit": ["fruit"], "vegetable": ["vegetable"],
        "veg": ["vegetable"], "coffee": ["coffee"], "wine": ["wine"],
        "christmas": ["christmas_tree"], "christmas tree": ["christmas_tree"], "fireworks": ["fireworks"],
        "balloon": ["balloon"], "present": ["gift"], "gift": ["gift"], "candle": ["candle"], "pumpkin": ["pumpkin"],
        "halloween": ["pumpkin"], "wedding": ["wedding"], "concert": ["concert"], "music": ["music"],
        "guitar": ["guitar"], "piano": ["piano"],
        "baby": ["baby"], "child": ["child"], "children": ["child"], "kid": ["child"], "kids": ["child"],
        "people": ["people"], "toy": ["toy"], "pram": ["stroller"], "pushchair": ["stroller"],
        "buggy": ["stroller"], "stroller": ["stroller"], "car seat": ["car_seat"],
        "car": ["car"], "bike": ["bicycle"], "bicycle": ["bicycle"], "scooter": ["scooter"],
        "motorbike": ["motorcycle"], "motorcycle": ["motorcycle"], "bus": ["bus"], "train": ["train"],
        "plane": ["aircraft", "airplane"], "aeroplane": ["aircraft", "airplane"], "boat": ["boat"],
        "football": ["football", "soccer"], "soccer": ["soccer"], "tennis": ["tennis"], "basketball": ["basketball"],
        "swimming": ["swimming", "pool"], "pool": ["pool"], "skiing": ["skiing"], "sport": ["sport"],
        "kitchen": ["kitchen"], "bedroom": ["bedroom"], "bathroom": ["bathroom"], "living room": ["living_room"],
        "document": ["document"], "receipt": ["receipt"], "whiteboard": ["whiteboard"], "map": ["map"],
        "book": ["book"], "hat": ["hat"], "shoes": ["shoes"], "umbrella": ["umbrella"]
    ]

    /// The label for a word, trying it without a plural ending too. Returns the singular word.
    static func label(for word: String) -> (word: String, identifiers: Set<String>)? {
        if let identifiers = labelWords[word] { return (word, identifiers) }
        for ending in ["s", "es"] where word.hasSuffix(ending) {
            let single = String(word.dropLast(ending.count))
            if let identifiers = labelWords[single] { return (single, identifiers) }
        }
        if word.hasSuffix("ies"), let identifiers = labelWords[String(word.dropLast(3)) + "y"] {
            return (String(word.dropLast(3)) + "y", identifiers)
        }
        return nil
    }
}

// MARK: Results

/// One photo a search found: what may be shown or told. Never pixels, places or text from the photo.
public struct FoundPhoto: Sendable, Hashable, Identifiable {
    public let id: String
    public let created: Date?
    public let kinds: Set<PhotoKind>
    /// The label words from the query this photo matched.
    public let labels: [String]

    public init(id: String, created: Date?, kinds: Set<PhotoKind> = [], labels: [String] = []) {
        self.id = id
        self.created = created
        self.kinds = kinds
        self.labels = labels
    }

    /// "screenshot, favourite, dog".
    public var labelText: String {
        (kinds.sorted().map(\.label) + labels).joined(separator: ", ")
    }
}

/// Where a photo was taken. Read on the device to find photos near another photo, never shown, never
/// sent and never turned into a place name.
public struct PhotoPlace: Sendable, Hashable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Within a kilometre counts as near.
    public static let nearMetres = 1_000.0

    /// Distance over the earth's surface, in metres.
    public func metres(to other: PhotoPlace) -> Double {
        let radius = 6_371_000.0
        let lat1 = latitude * .pi / 180, lat2 = other.latitude * .pi / 180
        let dLat = lat2 - lat1, dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * atan2(a.squareRoot(), (1 - a).squareRoot())
    }

    public func isNear(_ other: PhotoPlace, within metres: Double = nearMetres) -> Bool {
        self.metres(to: other) <= metres
    }
}

/// The answer to `photos.find`, for any brain: ids, dates and labels only.
public enum PhotoFindReply {
    /// A brain's search looks inside at most this many photos, from the last 30 days unless it names dates.
    public static let brainLookLimit = 300
    public static let brainRange = PhotoLookRange.month

    public static func text(_ photos: [FoundPhoto], query: PhotoQuery, limit: Int = 50, timeZone: TimeZone = .current) -> String {
        var notes: [String] = []
        if !query.text.isEmpty {
            notes.append("Inglenook doesn't search the text in photos for a brain, so it left out: \(query.text.joined(separator: ", ")).")
        }
        if query.mentionsPlace {
            notes.append("Inglenook doesn't look up places.")
        }
        let tail = notes.isEmpty ? "" : "\n" + notes.joined(separator: " ")
        guard !photos.isEmpty else { return "Found no photos." + tail }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = timeZone
        let lines = photos.prefix(limit).map { photo in
            let date = photo.created.map { formatter.string(from: $0) } ?? "no date"
            return ([photo.id, date] + (photo.labelText.isEmpty ? [] : [photo.labelText])).joined(separator: ", ")
        }
        let more = photos.count > limit ? "\n…and \(photos.count - limit) more" : ""
        return "Found \(photos.count) \(photos.count == 1 ? "photo" : "photos"):\n" + lines.joined(separator: "\n") + more + tail
    }
}
