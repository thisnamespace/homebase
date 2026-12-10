import Foundation
import Testing
@testable import HomebaseCore

/// Step 3.2: old screenshots and burst extras, decided over plain values. Every photo here is invented.
@Suite("Photo clean-up")
struct PhotoCleanupTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 15 Mar 2027, 12:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_805_112_000)

    static func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    static func shot(_ id: String, daysAgo days: Double, favourite: Bool = false, hidden: Bool = false,
                     edited: Bool = false, onDevice: Bool = true) -> PhotoFacts {
        PhotoFacts(id: id, created: daysAgo(days), isScreenshot: true, isFavourite: favourite, isHidden: hidden,
                   isEdited: edited, isOnDevice: onDevice)
    }

    static func burst(_ id: String, _ burstID: String, second: Double, userPick: Bool = false, autoPick: Bool = false,
                      favourite: Bool = false, hidden: Bool = false, edited: Bool = false, onDevice: Bool = true) -> PhotoFacts {
        PhotoFacts(id: id, created: daysAgo(3).addingTimeInterval(second), isFavourite: favourite, isHidden: hidden,
                   isEdited: edited, burstID: burstID, isBurstUserPick: userPick, isBurstAutoPick: autoPick,
                   isOnDevice: onDevice)
    }

    func findings(_ photos: [PhotoFacts]) -> PhotoCleanupFindings {
        PhotoCleanupRules.findings(in: photos, now: Self.now, calendar: Self.utc)
    }

    // MARK: Screenshots

    @Test func screenshotsOver30DaysOldAreOffered() {
        let result = findings([
            Self.shot("s-old", daysAgo: 45),
            Self.shot("s-31", daysAgo: 31),
            Self.shot("s-29", daysAgo: 29),
            Self.shot("s-new", daysAgo: 2),
            PhotoFacts(id: "camera", created: Self.daysAgo(400))
        ])
        #expect(result.oldScreenshots.map(\.id) == ["s-old", "s-31"])
    }

    @Test func undatedScreenshotsStay() {
        let undated = PhotoFacts(id: "s-undated", created: nil, isScreenshot: true)
        #expect(findings([undated]).oldScreenshots.isEmpty)
    }

    @Test func favouriteHiddenAndEditedScreenshotsStay() {
        let result = findings([
            Self.shot("s-favourite", daysAgo: 90, favourite: true),
            Self.shot("s-hidden", daysAgo: 90, hidden: true),
            Self.shot("s-marked-up", daysAgo: 90, edited: true),
            Self.shot("s-plain", daysAgo: 90)
        ])
        #expect(result.oldScreenshots.map(\.id) == ["s-plain"])
    }

    @Test func screenshotsOnlyInICloudAreCountedAndSkipped() {
        let result = findings([
            Self.shot("s-here", daysAgo: 60),
            Self.shot("s-cloud-1", daysAgo: 60, onDevice: false),
            Self.shot("s-cloud-2", daysAgo: 70, onDevice: false)
        ])
        #expect(result.oldScreenshots.map(\.id) == ["s-here"])
        #expect(result.skippedInICloud == 2)
    }

    // MARK: Bursts

    @Test func aBurstKeepsThePersonsPick() throws {
        let result = findings([
            Self.burst("b1", "burst-A", second: 0, autoPick: true),
            Self.burst("b2", "burst-A", second: 0.1, userPick: true),
            Self.burst("b3", "burst-A", second: 0.2),
            Self.burst("b4", "burst-A", second: 0.3)
        ])
        let burst = try #require(result.bursts.first)
        #expect(burst.kept.map(\.id) == ["b2"])
        #expect(burst.extras.map(\.id) == ["b1", "b3", "b4"])
    }

    @Test func withNoPickABurstKeepsItsFavouriteOrEditedPhotos() throws {
        let result = findings([
            Self.burst("b1", "burst-B", second: 0, autoPick: true),
            Self.burst("b2", "burst-B", second: 0.1, favourite: true),
            Self.burst("b3", "burst-B", second: 0.2, edited: true),
            Self.burst("b4", "burst-B", second: 0.3)
        ])
        let burst = try #require(result.bursts.first)
        #expect(burst.kept.map(\.id) == ["b2", "b3"])
        #expect(burst.extras.map(\.id) == ["b1", "b4"])
    }

    @Test func otherwiseItKeepsTheCamerasPickThenTheFirst() {
        let camera = [Self.burst("b1", "C", second: 0), Self.burst("b2", "C", second: 0.1, autoPick: true)]
        #expect(PhotoCleanupRules.keepers(of: camera).map(\.id) == ["b2"])
        let plain = [Self.burst("b2", "D", second: 0.1), Self.burst("b1", "D", second: 0)]
        #expect(PhotoCleanupRules.keepers(of: plain).map(\.id) == ["b1"])
    }

    @Test(arguments: 1...6)
    func neverAWholeBurst(size: Int) {
        let members = (0..<size).map { Self.burst("b\($0)", "burst-E", second: Double($0) / 10) }
        let result = findings(members)
        #expect(result.burstExtras.count == size - 1)
        #expect(Set(result.burstExtras.map(\.id)).count < size)
    }

    @Test func aBurstWithOnePhotoVisibleOffersNothing() {
        // Limited access: the person shared one photo of the burst with Homebase.
        #expect(findings([Self.burst("b1", "burst-F", second: 0)]).bursts.isEmpty)
    }

    @Test func hiddenBurstPhotosAreNeverOffered() {
        let result = findings([
            Self.burst("b1", "burst-G", second: 0, userPick: true),
            Self.burst("b2", "burst-G", second: 0.1, hidden: true),
            Self.burst("b3", "burst-G", second: 0.2)
        ])
        #expect(result.burstExtras.map(\.id) == ["b3"])
    }

    @Test func burstExtrasOnlyInICloudAreSkipped() {
        let result = findings([
            Self.burst("b1", "burst-H", second: 0, userPick: true),
            Self.burst("b2", "burst-H", second: 0.1, onDevice: false),
            Self.burst("b3", "burst-H", second: 0.2)
        ])
        #expect(result.burstExtras.map(\.id) == ["b3"])
        #expect(result.skippedInICloud == 1)
    }

    @Test func burstsStaySeparate() {
        let result = findings([
            Self.burst("a1", "burst-I", second: 0, userPick: true),
            Self.burst("a2", "burst-I", second: 0.1),
            Self.burst("j1", "burst-J", second: 5, userPick: true),
            Self.burst("j2", "burst-J", second: 5.1),
            Self.burst("j3", "burst-J", second: 5.2)
        ])
        #expect(result.bursts.map(\.burstID) == ["burst-I", "burst-J"])
        #expect(result.burstExtras.count == 3)
    }

    // MARK: Deletes, from the screen or a brain

    @Test func aDeleteNeverTakesAFavouriteOrHiddenPhoto() {
        let library = [
            Self.shot("s1", daysAgo: 60),
            Self.shot("s2", daysAgo: 60, favourite: true),
            Self.shot("s3", daysAgo: 60, hidden: true)
        ]
        let check = PhotoCleanupRules.checkDelete(["s1", "s2", "s3"], library: library)
        #expect(check.allowed == ["s1"])
        #expect(check.heldBack == 2)
    }

    @Test func aDeleteNeverTakesAWholeBurst() {
        let library = [
            Self.burst("b1", "burst-K", second: 0),
            Self.burst("b2", "burst-K", second: 0.1, autoPick: true),
            Self.burst("b3", "burst-K", second: 0.2)
        ]
        let check = PhotoCleanupRules.checkDelete(["b1", "b2", "b3"], library: library)
        #expect(check.allowed == ["b1", "b3"])
        #expect(check.heldBack == 1)

        let some = PhotoCleanupRules.checkDelete(["b1", "b3"], library: library)
        #expect(some.allowed == ["b1", "b3"])
        #expect(some.heldBack == 0)
    }

    @Test func aDeleteSkipsPhotosThatAreGone() {
        let check = PhotoCleanupRules.checkDelete(["s1", "missing", "s1"], library: [Self.shot("s1", daysAgo: 60)])
        #expect(check.allowed == ["s1"])
        #expect(check.heldBack == 1)
    }

    // MARK: Wording

    @Test func wordingSaysWhereThePhotosGoAndNothingAboutSpace() {
        #expect(PhotoCleanupRules.moveLabel(12) == "Move 12 photos to Recently Deleted")
        #expect(PhotoCleanupRules.moveLabel(1) == "Move 1 photo to Recently Deleted")
        for text in [PhotoCleanupRules.moveLabel(3), PhotoCleanupRules.movedMessage(3)] {
            for claim in ["GB", "MB", "space", "storage", "free"] {
                #expect(!text.localizedCaseInsensitiveContains(claim))
            }
        }
    }

    @Test func findGivesIdsDatesAndLabelsOnly() {
        let result = findings([
            Self.shot("s-old", daysAgo: 45),
            Self.burst("b1", "burst-L", second: 0, userPick: true),
            Self.burst("b2", "burst-L", second: 0.1)
        ])
        let both = PhotoCleanupRules.findReply(result, query: "anything I can clear out")
        #expect(both == "Found 2 photos:\ns-old, 2027-01-29, old screenshot\nb2, 2027-03-12, burst extra")
        #expect(PhotoCleanupRules.findReply(result, query: "old screenshots") == "Found 1 photo:\ns-old, 2027-01-29, old screenshot")
        #expect(PhotoCleanupRules.findReply(result, query: "burst extras") == "Found 1 photo:\nb2, 2027-03-12, burst extra")
        #expect(PhotoCleanupRules.findReply(PhotoCleanupFindings(), query: "") == "Found no old screenshots or burst extras.")
    }

    // MARK: The connection

    @Test func photosCanNowBeSwitchedOnButStillStartOff() {
        let manifest = ConnectorManifest.manifest(for: .photos)
        #expect(manifest.status == .ready)
        #expect(Vault.fresh.policy.grant(for: .photos) == .off)
    }

    @Test func thePickerStopsAtTheCap() {
        let photos = ConnectorManifest.manifest(for: .photos)
        #expect(photos.cloudVisibilityChoices == [.none, .summary])
        #expect(photos.cloudVisibilityChoices.map(photos.label(for:)) == ["Nothing", "Dates, counts and labels"])

        let calendars = ConnectorManifest.manifest(for: .calendar)
        #expect(calendars.cloudVisibilityChoices == CloudVisibility.allCases)
        #expect(calendars.label(for: .summary) == "Titles and times")
    }
}
