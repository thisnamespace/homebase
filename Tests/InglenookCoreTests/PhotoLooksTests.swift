import Foundation
import Testing
@testable import InglenookCore

/// Step 3.3: near-duplicates and blurry shots, decided over invented feature prints and tiny
/// synthetic images. No photo here is real.
@Suite("Near-duplicates and blur")
struct PhotoLooksTests {
    /// 2 Mar 2027, 10:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_803_981_600)

    static func photo(_ id: String, minute: Double, favourite: Bool = false, hidden: Bool = false,
                      edited: Bool = false, screenshot: Bool = false, burstID: String? = nil,
                      userPick: Bool = false, onDevice: Bool = true) -> PhotoFacts {
        PhotoFacts(id: id, created: start.addingTimeInterval(minute * 60), isScreenshot: screenshot,
                   isFavourite: favourite, isHidden: hidden, isEdited: edited, burstID: burstID,
                   isBurstUserPick: userPick, isOnDevice: onDevice)
    }

    /// An invented feature print: a unit vector pointing mostly along `axis`, nudged by `nudge`.
    static func print(axis: Int, nudge: Float = 0) -> [Float] {
        var vector = [Float](repeating: 0, count: 8)
        vector[axis] = 1
        vector[(axis + 1) % 8] = nudge
        let length = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return vector.map { $0 / length }
    }

    static func look(_ id: String, axis: Int = 0, nudge: Float = 0, sharpness: Double = 400) -> PhotoLook {
        PhotoLook(id: id, featurePrint: print(axis: axis, nudge: nudge), sharpness: sharpness)
    }

    static func looks(_ items: [PhotoLook]) -> [String: PhotoLook] {
        Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    }

    func findings(_ photos: [PhotoFacts], _ looks: [PhotoLook]) -> PhotoLookFindings {
        PhotoLookRules.findings(groups: PhotoLookRules.groupsToCompare(photos), looks: Self.looks(looks))
    }

    // MARK: Time groups

    @Test func aGapOfMoreThanTenMinutesStartsANewGroup() {
        let groups = PhotoLookRules.timeGroups([
            Self.photo("c", minute: 19),
            Self.photo("a", minute: 0),
            Self.photo("b", minute: 9),
            Self.photo("d", minute: 29.5),
            Self.photo("e", minute: 120)
        ])
        #expect(groups.map { $0.map(\.id) } == [["a", "b", "c"], ["d"], ["e"]])
    }

    @Test func exactlyTenMinutesStaysInTheGroup() {
        let groups = PhotoLookRules.timeGroups([Self.photo("a", minute: 0), Self.photo("b", minute: 10)])
        #expect(groups.count == 1)
    }

    @Test func undatedScreenshotsAndHiddenPhotosAreLeftOut() {
        let undated = PhotoFacts(id: "undated", created: nil)
        let groups = PhotoLookRules.timeGroups([
            undated,
            Self.photo("a", minute: 0),
            Self.photo("shot", minute: 1, screenshot: true),
            Self.photo("secret", minute: 2, hidden: true),
            Self.photo("a", minute: 0)
        ])
        #expect(groups.map { $0.map(\.id) } == [["a"]])
    }

    @Test func onlyGroupsOfTwoOrMoreAreCompared() {
        let groups = PhotoLookRules.groupsToCompare([
            Self.photo("alone", minute: 0),
            Self.photo("a", minute: 60), Self.photo("b", minute: 61)
        ])
        #expect(groups.map { $0.map(\.id) } == [["a", "b"]])
    }

    // MARK: Distance

    @Test func distanceIsEuclidean() throws {
        #expect(PhotoLookRules.distance([0, 0, 0], [0, 0, 0]) == 0)
        let gap = try #require(PhotoLookRules.distance([0, 3, 0], [4, 0, 0]))
        #expect(abs(gap - 5) < 0.0001)
        let orthogonal = try #require(PhotoLookRules.distance(Self.print(axis: 0), Self.print(axis: 3)))
        #expect(abs(orthogonal - Float(2).squareRoot()) < 0.0001)
    }

    @Test func printsThatDontMatchCantBeCompared() {
        #expect(PhotoLookRules.distance([], []) == nil)
        #expect(PhotoLookRules.distance([1, 2], [1, 2, 3]) == nil)
    }

    // MARK: Sharpness

    /// A tiny synthetic image: a black and white checkerboard of 2-pixel squares.
    static func checkerboard(_ size: Int) -> [UInt8] {
        (0..<size * size).map { index in
            let x = index % size, y = index / size
            return (x / 2 + y / 2) % 2 == 0 ? 0 : 255
        }
    }

    /// The same image smoothed with a 3 by 3 box blur, as an out-of-focus shot would be.
    static func blurred(_ grey: [UInt8], size: Int, passes: Int) -> [UInt8] {
        var image = grey
        for _ in 0..<passes {
            var next = image
            for y in 0..<size {
                for x in 0..<size {
                    var sum = 0, count = 0
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let nx = x + dx, ny = y + dy
                            guard nx >= 0, ny >= 0, nx < size, ny < size else { continue }
                            sum += Int(image[ny * size + nx])
                            count += 1
                        }
                    }
                    next[y * size + x] = UInt8(sum / count)
                }
            }
            image = next
        }
        return image
    }

    @Test func sharpEdgesScoreHigherThanBlurredOnes() {
        let sharp = Self.checkerboard(16)
        let soft = Self.blurred(sharp, size: 16, passes: 1)
        let softer = Self.blurred(sharp, size: 16, passes: 3)
        let a = PhotoLookRules.sharpness(grey: sharp, width: 16, height: 16)
        let b = PhotoLookRules.sharpness(grey: soft, width: 16, height: 16)
        let c = PhotoLookRules.sharpness(grey: softer, width: 16, height: 16)
        #expect(a > b)
        #expect(b > c)
        #expect(a > PhotoLookRules.blurThreshold)
        #expect(c < PhotoLookRules.blurThreshold)
    }

    @Test func aFlatImageScoresZero() {
        #expect(PhotoLookRules.sharpness(grey: [UInt8](repeating: 128, count: 25), width: 5, height: 5) == 0)
    }

    @Test func tooSmallOrShortBuffersScoreZero() {
        #expect(PhotoLookRules.sharpness(grey: [0, 255, 0, 255], width: 2, height: 2) == 0)
        #expect(PhotoLookRules.sharpness(grey: [0, 255, 0], width: 3, height: 3) == 0)
    }

    // MARK: Near-duplicates

    @Test func fiveNearIdenticalShotsKeepTheSharpest() throws {
        let photos = (0..<5).map { Self.photo("p\($0)", minute: Double($0) * 0.2) }
        let looks = [
            Self.look("p0", nudge: 0.05, sharpness: 300),
            Self.look("p1", nudge: 0.10, sharpness: 900),
            Self.look("p2", nudge: 0.02, sharpness: 500),
            Self.look("p3", nudge: 0.08, sharpness: 200),
            Self.look("p4", nudge: 0.00, sharpness: 450)
        ]
        let result = findings(photos, looks)
        let group = try #require(result.nearDuplicates.first)
        #expect(result.nearDuplicates.count == 1)
        #expect(group.kept.map(\.id) == ["p1"])
        #expect(group.extras.map(\.id) == ["p0", "p2", "p3", "p4"])
        #expect(result.blurry.isEmpty)
    }

    @Test func differentScenesInOneGroupStaySeparate() {
        let photos = [Self.photo("dog", minute: 0), Self.photo("cake", minute: 1), Self.photo("sea", minute: 2)]
        let result = findings(photos, [Self.look("dog", axis: 0), Self.look("cake", axis: 3), Self.look("sea", axis: 6)])
        #expect(result.isEmpty)
    }

    @Test func lookalikesFarApartInTimeAreNotCompared() {
        let photos = [Self.photo("morning", minute: 0), Self.photo("evening", minute: 600)]
        #expect(findings(photos, [Self.look("morning"), Self.look("evening")]).isEmpty)
    }

    @Test func theBurstPickIsKeptBeforeTheSharpest() throws {
        let photos = [
            Self.photo("sharp", minute: 0),
            Self.photo("pick", minute: 1, burstID: "burst-A", userPick: true)
        ]
        let result = findings(photos, [Self.look("sharp", sharpness: 900), Self.look("pick", nudge: 0.05, sharpness: 100)])
        let group = try #require(result.nearDuplicates.first)
        #expect(group.kept.map(\.id) == ["pick"])
        #expect(group.extras.map(\.id) == ["sharp"])
    }

    @Test func aFavouriteOrEditedPhotoIsKeptBeforeTheSharpest() throws {
        for (id, photo) in [("fav", Self.photo("fav", minute: 1, favourite: true)),
                            ("edit", Self.photo("edit", minute: 1, edited: true))] {
            let photos = [Self.photo("sharp", minute: 0), photo]
            let result = findings(photos, [Self.look("sharp", sharpness: 900), Self.look(id, nudge: 0.05, sharpness: 100)])
            let group = try #require(result.nearDuplicates.first)
            #expect(group.kept.map(\.id) == [id])
            #expect(group.extras.map(\.id) == ["sharp"])
        }
    }

    @Test func favouritesEditedAndBurstPhotosAreNeverOffered() {
        let photos = [
            Self.photo("best", minute: 0),
            Self.photo("fav", minute: 1, favourite: true),
            Self.photo("edit", minute: 2, edited: true),
            Self.photo("burst", minute: 3, burstID: "burst-B")
        ]
        let looks = [
            Self.look("best", sharpness: 900),
            Self.look("fav", nudge: 0.01, sharpness: 10),
            Self.look("edit", nudge: 0.02, sharpness: 10),
            Self.look("burst", nudge: 0.03, sharpness: 10)
        ]
        // The burst photo ranks first, so the plain one is the only near-duplicate offered.
        let result = findings(photos, looks)
        #expect(result.offeredIDs == ["best"])
        #expect(result.blurry.isEmpty)
    }

    @Test func photosWithNoLookAreNeverOffered() {
        // "cloud" is only in iCloud, so the app measured nothing for it.
        let photos = [Self.photo("here", minute: 0), Self.photo("cloud", minute: 1, onDevice: false)]
        let result = findings(photos, [Self.look("here", sharpness: 400)])
        #expect(result.isEmpty)
        #expect(!findings(photos, [Self.look("here", sharpness: 5)]).offeredIDs.contains("cloud"))
    }

    @Test(arguments: 2...6)
    func neverAWholeGroup(size: Int) {
        let photos = (0..<size).map { Self.photo("p\($0)", minute: Double($0)) }
        // All alike and all blurred: the worst case.
        let looks = (0..<size).map { Self.look("p\($0)", nudge: Float($0) / 100, sharpness: Double($0)) }
        let result = findings(photos, looks)
        #expect(result.offeredIDs.count == size - 1)
        #expect(!result.offeredIDs.contains("p\(size - 1)"))
    }

    // MARK: Blur

    @Test func aBlurredShotAmongSharpOnesIsOffered() {
        let photos = [Self.photo("tree", minute: 0), Self.photo("smudge", minute: 1), Self.photo("cat", minute: 2)]
        let result = findings(photos, [
            Self.look("tree", axis: 0, sharpness: 400),
            Self.look("smudge", axis: 3, sharpness: 12),
            Self.look("cat", axis: 6, sharpness: 300)
        ])
        #expect(result.blurry.map(\.id) == ["smudge"])
        #expect(result.nearDuplicates.isEmpty)
    }

    @Test func whenEverythingIsBlurredTheBestStays() {
        let photos = [Self.photo("a", minute: 0), Self.photo("b", minute: 1)]
        let result = findings(photos, [Self.look("a", axis: 0, sharpness: 10), Self.look("b", axis: 4, sharpness: 30)])
        #expect(result.blurry.map(\.id) == ["a"])
    }

    @Test func aNearDuplicateIsNotOfferedTwice() {
        let photos = [Self.photo("keep", minute: 0), Self.photo("copy", minute: 1)]
        let result = findings(photos, [Self.look("keep", sharpness: 400), Self.look("copy", nudge: 0.05, sharpness: 5)])
        #expect(result.duplicateExtras.map(\.id) == ["copy"])
        #expect(result.blurry.isEmpty)
    }

    // MARK: After a move, and wording

    @Test func removingGoneDropsEmptyGroups() {
        let photos = [Self.photo("keep", minute: 0), Self.photo("copy", minute: 1), Self.photo("blur", minute: 2)]
        let result = findings(photos, [
            Self.look("keep", sharpness: 400), Self.look("copy", nudge: 0.05), Self.look("blur", axis: 4, sharpness: 1)
        ])
        #expect(result.offeredIDs == ["copy", "blur"])
        let after = result.removing(["copy", "blur"])
        #expect(after.isEmpty)
    }

    @Test func theSummarySaysHowManyAndHowLong() {
        #expect(PhotoScanSummary(photos: 1_204, compared: 310, seconds: 41.6).text == "Scanned 1204 photos in 42 seconds.")
        #expect(PhotoScanSummary(photos: 1, compared: 0, seconds: 0.2).text == "Scanned 1 photo in under a second.")
        #expect(PhotoScanSummary(photos: 6, compared: 6, seconds: 1.2).text == "Scanned 6 photos in 1 second.")
    }
}
