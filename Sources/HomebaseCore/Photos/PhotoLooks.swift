import Foundation

/// What the app measured from one photo's small preview: a Vision feature print and a sharpness score.
/// Held in memory for one scan, never written to the vault (rule 6), and never sent to a brain.
public struct PhotoLook: Sendable, Hashable {
    public let id: String
    public let featurePrint: [Float]
    public let sharpness: Double

    public init(id: String, featurePrint: [Float], sharpness: Double) {
        self.id = id
        self.featurePrint = featurePrint
        self.sharpness = sharpness
    }
}

/// Photos that look the same: the one kept, and the near-duplicates that can go.
public struct SimilarShots: Sendable, Hashable, Identifiable {
    public let kept: [PhotoFacts]
    public let extras: [PhotoFacts]
    public var id: String { kept.first?.id ?? extras.first?.id ?? "" }

    public init(kept: [PhotoFacts], extras: [PhotoFacts]) {
        self.kept = kept
        self.extras = extras
    }
}

/// How long a scan took. The only thing about a scan that may be kept, and today it isn't.
public struct PhotoScanSummary: Sendable, Hashable {
    /// Every photo the scan went through.
    public let photos: Int
    /// The photos taken close to another one, whose previews were compared.
    public let compared: Int
    public let seconds: Double

    public init(photos: Int, compared: Int, seconds: Double) {
        self.photos = photos
        self.compared = compared
        self.seconds = seconds
    }

    public var text: String {
        let whole = Int(seconds.rounded())
        let time = whole < 1 ? "under a second" : "\(whole) \(whole == 1 ? "second" : "seconds")"
        return "Scanned \(photos) \(photos == 1 ? "photo" : "photos") in \(time)."
    }
}

/// What the look scan found. Held in memory while the Clean up screen is open.
public struct PhotoLookFindings: Sendable, Hashable {
    public var nearDuplicates: [SimilarShots] = []
    public var blurry: [PhotoFacts] = []

    public init(nearDuplicates: [SimilarShots] = [], blurry: [PhotoFacts] = []) {
        self.nearDuplicates = nearDuplicates
        self.blurry = blurry
    }

    public var duplicateExtras: [PhotoFacts] { nearDuplicates.flatMap(\.extras) }
    public var offeredIDs: Set<String> { Set(duplicateExtras.map(\.id) + blurry.map(\.id)) }
    public var isEmpty: Bool { nearDuplicates.isEmpty && blurry.isEmpty }

    /// The same findings without photos that are gone, for after a move.
    public func removing(_ gone: Set<String>) -> PhotoLookFindings {
        let groups = nearDuplicates.compactMap { group -> SimilarShots? in
            let extras = group.extras.filter { !gone.contains($0.id) }
            return extras.isEmpty ? nil : SimilarShots(kept: group.kept, extras: extras)
        }
        return PhotoLookFindings(nearDuplicates: groups, blurry: blurry.filter { !gone.contains($0.id) })
    }
}

/// Near-duplicates and blurry shots, decided over plain values so the rules are tested without
/// Vision or PhotoKit and the core still builds on Linux.
///
/// - Photos are grouped by time first: a gap of more than 10 minutes starts a new group. Only photos
///   in a group of two or more are compared, so the app reads previews of those alone.
/// - Inside a group, the best photo is kept and the ones whose feature prints sit within
///   `duplicateDistance` of it are offered as near-duplicates.
/// - Best: the burst pick, then a favourite or edited photo, then the sharpest.
/// - A blurry shot is one whose sharpness falls under `blurThreshold`.
/// - Never a whole group, never a favourite, a hidden or an edited photo, and never a burst photo
///   (bursts have their own section).
public enum PhotoLookRules {
    /// A gap longer than this starts a new time group.
    public static let groupGap: TimeInterval = 10 * 60
    /// Feature-print distance at or under which two photos count as near-duplicates.
    public static let duplicateDistance: Float = 0.35
    /// Sharpness under this counts as blurry. A first value, to be tuned on a phone.
    public static let blurThreshold: Double = 50

    /// Photos in time order, split where more than `gap` passes between one and the next.
    /// Undated photos, screenshots and hidden photos are left out.
    public static func timeGroups(_ photos: [PhotoFacts], gap: TimeInterval = groupGap) -> [[PhotoFacts]] {
        var seen = Set<String>()
        let dated = photos
            .filter { $0.created != nil && !$0.isScreenshot && !$0.isHidden && seen.insert($0.id).inserted }
            .sorted { ($0.created!, $0.id) < ($1.created!, $1.id) }
        var groups: [[PhotoFacts]] = []
        var last: Date?
        for photo in dated {
            let created = photo.created!
            if let last, created.timeIntervalSince(last) <= gap {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
            }
            last = created
        }
        return groups
    }

    /// The groups worth reading previews for: two photos or more.
    public static func groupsToCompare(_ photos: [PhotoFacts], gap: TimeInterval = groupGap) -> [[PhotoFacts]] {
        timeGroups(photos, gap: gap).filter { $0.count > 1 }
    }

    /// Euclidean distance between two feature prints, as Vision measures it. Nil when they can't be
    /// compared: empty, or of different lengths.
    public static func distance(_ a: [Float], _ b: [Float]) -> Float? {
        guard !a.isEmpty, a.count == b.count else { return nil }
        var sum: Float = 0
        for index in a.indices {
            let difference = a[index] - b[index]
            sum += difference * difference
        }
        return sum.squareRoot()
    }

    /// Sharpness of a greyscale image, one byte a pixel, row by row: the variance of its Laplacian.
    /// Sharp edges give a high score, a blurred or flat image a low one. Zero when the image is
    /// smaller than 3 by 3 or the buffer is short.
    public static func sharpness(grey: [UInt8], width: Int, height: Int) -> Double {
        guard width >= 3, height >= 3, grey.count >= width * height else { return 0 }
        var sum = 0.0
        var sumOfSquares = 0.0
        var count = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let centre = Int(grey[y * width + x])
                let neighbours = Int(grey[(y - 1) * width + x]) + Int(grey[(y + 1) * width + x])
                    + Int(grey[y * width + x - 1]) + Int(grey[y * width + x + 1])
                let value = Double(neighbours - 4 * centre)
                sum += value
                sumOfSquares += value * value
                count += 1
            }
        }
        let mean = sum / count
        return max(0, sumOfSquares / count - mean * mean)
    }

    /// Photos the rules never offer here: favourites, hidden, edited and burst photos.
    static func mayOffer(_ photo: PhotoFacts) -> Bool {
        !photo.isProtected && !photo.isEdited && photo.burstID == nil && photo.isOnDevice
    }

    /// Best first: the burst pick, then a favourite or edited photo, then the sharpest, then the earliest.
    public static func bestFirst(_ photos: [PhotoFacts], looks: [String: PhotoLook]) -> [PhotoFacts] {
        func tier(_ photo: PhotoFacts) -> Int {
            if photo.isBurstUserPick { return 0 }
            if photo.isBurstAutoPick || photo.burstID != nil { return 1 }
            if photo.isFavourite || photo.isEdited || photo.isHidden { return 2 }
            return 3
        }
        return photos.sorted { a, b in
            if tier(a) != tier(b) { return tier(a) < tier(b) }
            let sharpA = looks[a.id]?.sharpness ?? -1
            let sharpB = looks[b.id]?.sharpness ?? -1
            if sharpA != sharpB { return sharpA > sharpB }
            return (a.created ?? .distantPast, a.id) < (b.created ?? .distantPast, b.id)
        }
    }

    /// Near-duplicates and blurry shots in the given groups, from what the app measured.
    /// A photo with no look (only in iCloud, or its preview couldn't be read) is never offered, but
    /// still counts as part of its group.
    public static func findings(groups: [[PhotoFacts]], looks: [String: PhotoLook],
                                duplicateDistance: Float = duplicateDistance,
                                blurThreshold: Double = blurThreshold) -> PhotoLookFindings {
        var result = PhotoLookFindings()
        for group in groups where group.count > 1 {
            let measured = bestFirst(group.filter { looks[$0.id] != nil }, looks: looks)

            // Each photo not yet placed starts a set with the best one left as its anchor; the others
            // within reach of that anchor join it. Every extra looks like the photo that is kept.
            var placed = Set<String>()
            var anchorsWithExtras = Set<String>()
            var offered = Set<String>()
            for anchor in measured where !placed.contains(anchor.id) {
                placed.insert(anchor.id)
                guard let anchorPrint = looks[anchor.id]?.featurePrint else { continue }
                var kept = [anchor]
                var extras: [PhotoFacts] = []
                for other in measured where !placed.contains(other.id) {
                    guard let print = looks[other.id]?.featurePrint,
                          let gap = distance(anchorPrint, print), gap <= duplicateDistance else { continue }
                    placed.insert(other.id)
                    if mayOffer(other) { extras.append(other) } else { kept.append(other) }
                }
                if !extras.isEmpty {
                    anchorsWithExtras.insert(anchor.id)
                    extras.forEach { offered.insert($0.id) }
                    result.nearDuplicates.append(SimilarShots(kept: sortedByDate(kept), extras: sortedByDate(extras)))
                }
            }

            var blurry = measured.filter {
                mayOffer($0) && !offered.contains($0.id) && !anchorsWithExtras.contains($0.id)
                    && (looks[$0.id]?.sharpness ?? .infinity) < blurThreshold
            }
            // Never a whole group: if everything in it would go, the best blurry shot stays.
            if offered.count + blurry.count >= group.count, let best = bestFirst(blurry, looks: looks).first {
                blurry.removeAll { $0.id == best.id }
            }
            result.blurry += sortedByDate(blurry)
        }
        return result
    }

    private static func sortedByDate(_ photos: [PhotoFacts]) -> [PhotoFacts] {
        photos.sorted { ($0.created ?? .distantPast, $0.id) < ($1.created ?? .distantPast, $1.id) }
    }
}
