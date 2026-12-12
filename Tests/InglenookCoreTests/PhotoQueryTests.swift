import Foundation
import Testing
@testable import InglenookCore

/// Step 3.4: a typed line turned into a photo search, over plain values. Every phrase and photo is invented.
@Suite("Photo look-up")
struct PhotoQueryTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Monday 15 Mar 2027, 12:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_805_112_000)

    static func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func parse(_ line: String) -> PhotoQuery { PhotoQuery.parse(line, now: Self.now, calendar: Self.utc) }

    func dates(_ line: String) -> (Date?, Date?) {
        let query = parse(line)
        return (query.from, query.until)
    }

    // MARK: Dates

    @Test func screenshotsLastWeek() {
        let query = parse("screenshots last week")
        #expect(query.kinds == [.screenshot])
        #expect(query.from == Self.day(2027, 3, 8))
        #expect(query.until == Self.day(2027, 3, 15))
        #expect(query.datePhrase == "last week")
        #expect(query.labels.isEmpty && query.text.isEmpty)
        #expect(!query.needsLooking)
        #expect(query.summary == "screenshots, last week")
    }

    @Test func aWeekdayIsTheMostRecentOne() {
        #expect(dates("photos from Saturday") == (Self.day(2027, 3, 13), Self.day(2027, 3, 14)))
        #expect(dates("pictures on monday") == (Self.day(2027, 3, 15), Self.day(2027, 3, 16)))
        #expect(dates("last Monday") == (Self.day(2027, 3, 8), Self.day(2027, 3, 9)))
        #expect(parse("photos from Saturday").isEmpty == false)
        #expect(parse("photos from Saturday").text.isEmpty)
    }

    @Test func dayWeekMonthAndYearPhrases() {
        #expect(dates("today") == (Self.day(2027, 3, 15), Self.day(2027, 3, 16)))
        #expect(dates("yesterday") == (Self.day(2027, 3, 14), Self.day(2027, 3, 15)))
        #expect(dates("this week") == (Self.day(2027, 3, 15), Self.day(2027, 3, 22)))
        #expect(dates("last month") == (Self.day(2027, 2, 1), Self.day(2027, 3, 1)))
        #expect(dates("this year") == (Self.day(2027, 1, 1), Self.day(2028, 1, 1)))
        #expect(dates("last year") == (Self.day(2026, 1, 1), Self.day(2027, 1, 1)))
        #expect(dates("the last 3 days") == (Self.day(2027, 3, 12, hour: 12), Self.now))
        #expect(dates("past two weeks") == (Self.day(2027, 3, 1, hour: 12), Self.now))
        #expect(dates("past month") == (Self.day(2027, 2, 15, hour: 12), Self.now))
    }

    @Test func monthsAndYears() {
        #expect(dates("March") == (Self.day(2027, 3, 1), Self.day(2027, 4, 1)))
        // April hasn't come yet this year, so it means last April.
        #expect(dates("in april") == (Self.day(2026, 4, 1), Self.day(2026, 5, 1)))
        #expect(dates("Aug 2025") == (Self.day(2025, 8, 1), Self.day(2025, 9, 1)))
        #expect(dates("2026") == (Self.day(2026, 1, 1), Self.day(2027, 1, 1)))
        #expect(parse("Aug 2025").datePhrase == "aug 2025")
    }

    // MARK: Kinds and labels

    @Test func dogIsALabel() {
        let query = parse("dog")
        #expect(query.labels == [PhotoLabel(word: "dog", identifiers: ["dog"])])
        #expect(query.needsLooking)
        #expect(!query.hasDates)
        #expect(query.text.isEmpty)
    }

    @Test func pluralsAndTwoWordLabels() {
        #expect(parse("dogs on the beach").labels.map(\.word) == ["dog", "beach"])
        #expect(parse("Ella's birthday cake").labels.map(\.word) == ["birthday cake"])
        #expect(parse("ice cream in August").labels.first?.identifiers == ["ice_cream"])
        #expect(parse("the sea").labels.first?.identifiers == ["ocean", "shore"])
        #expect(parse("puppies").labels.first?.word == "puppy")
    }

    @Test func kindsFromMetadata() {
        #expect(parse("selfies and live photos").kinds == [.selfie, .live])
        #expect(parse("favourite panoramas").kinds == [.favourite, .panorama])
        #expect(parse("favorites").kinds == [.favourite])
        #expect(parse("edited portraits").kinds == [.edited, .portrait])
        #expect(parse("selfies and live photos").summary == "selfies or live photos")
    }

    // MARK: Text

    @Test func quotesAndSayingAreText() {
        let quoted = parse("screenshots with \"Harbour Café\" in them")
        #expect(quoted.text == ["Harbour Café"])
        #expect(quoted.kinds == [.screenshot])

        let saying = parse("receipts saying swimming lessons")
        #expect(saying.labels.map(\.word) == ["receipt"])
        #expect(saying.text == ["swimming", "lessons"])

        #expect(parse("photos with the word invoice").text == ["invoice"])
        #expect(parse("“parking permit”").text == ["parking permit"])
    }

    @Test func leftoverWordsAreLookedForAsText() {
        let query = parse("invoice from last month")
        #expect(query.text == ["invoice"])
        #expect(query.from == Self.day(2027, 2, 1))
        #expect(query.summary == "last month, “invoice”")
    }

    @Test func placesAreNotedNeverLookedUp() {
        let query = parse("beach near Westbay last year")
        #expect(query.mentionsPlace)
        #expect(query.labels.map(\.word) == ["beach"])
        #expect(query.text.isEmpty)
        #expect(query.datePhrase == "last year")
    }

    @Test func emptyLine() {
        #expect(parse("").isEmpty)
        #expect(parse("  photos please ").isEmpty)
    }

    // MARK: Matching

    @Test func typesAreAlternativesMarksNarrow() {
        let query = parse("favourite screenshots or selfies last week")
        let inside = Self.day(2027, 3, 10)
        #expect(query.matches(created: inside, kinds: [.screenshot, .favourite]))
        #expect(query.matches(created: inside, kinds: [.selfie, .favourite]))
        #expect(!query.matches(created: inside, kinds: [.screenshot]))
        #expect(!query.matches(created: inside, kinds: [.favourite]))
        #expect(!query.matches(created: Self.day(2027, 3, 15), kinds: [.screenshot, .favourite]))
        #expect(!query.matches(created: nil, kinds: [.screenshot, .favourite]))
        #expect(PhotoQuery().matches(created: nil, kinds: []))
    }

    @Test func everyLabelWordMustMatch() {
        let query = parse("dog on the beach")
        #expect(query.matchedLabels(["dog", "shore", "animal"]) == ["dog", "beach"])
        #expect(query.matchedLabels(["dog", "grass"]) == nil)
        // An iOS 27 keyword the person added in Photos counts too.
        #expect(parse("dog").matchedLabels(["dog"]) == ["dog"])
        #expect(parse("receipt").matchedLabels(["receipt", "document"]) == ["receipt"])
    }

    @Test func textIgnoresCaseAndAccents() {
        let query = parse("\"harbour cafe\" invoice")
        #expect(query.matchesText("INVOICE 42\nHarbour Café, Westbay"))
        #expect(!query.matchesText("Harbour Café"))
    }

    @Test func lookInsideTheLinesDatesElseTheChosenRange() {
        let dated = parse("dog last week")
        #expect(dated.lookInterval(.year, now: Self.now, calendar: Self.utc)
                == DateInterval(start: Self.day(2027, 3, 8), end: Self.day(2027, 3, 15)))
        let undated = parse("dog")
        #expect(undated.lookInterval(.month, now: Self.now, calendar: Self.utc)
                == DateInterval(start: Self.day(2027, 2, 13, hour: 12), end: Self.now))
        #expect(undated.lookInterval(.week, now: Self.now, calendar: Self.utc).start == Self.day(2027, 3, 8, hour: 12))
    }

    // MARK: Near another photo

    @Test func nearMeansWithinAKilometreOfAnotherPhoto() {
        let pier = PhotoPlace(latitude: 50.7, longitude: -2.0)
        let along = PhotoPlace(latitude: 50.705, longitude: -2.0)
        let town = PhotoPlace(latitude: 50.72, longitude: -2.0)
        #expect(abs(pier.metres(to: along) - 556) < 2)
        #expect(pier.isNear(along))
        #expect(!pier.isNear(town))
        #expect(pier.metres(to: pier) == 0)
    }

    // MARK: What a brain gets

    @Test func brainGetsIdsDatesAndLabelsOnly() {
        let photos = [
            FoundPhoto(id: "p-1", created: Self.day(2027, 3, 13, hour: 10), kinds: [.favourite, .screenshot], labels: []),
            FoundPhoto(id: "p-2", created: Self.day(2027, 3, 14, hour: 9), labels: ["dog", "beach"]),
            FoundPhoto(id: "p-3", created: nil)
        ]
        let reply = PhotoFindReply.text(photos, query: parse("anything"), timeZone: TimeZone(identifier: "UTC")!)
        #expect(reply == """
            Found 3 photos:
            p-1, 2027-03-13, screenshot, favourite
            p-2, 2027-03-14, dog, beach
            p-3, no date
            Inglenook doesn't search the text in photos for a brain, so it left out: anything.
            """)
        #expect(PhotoFindReply.text([], query: parse("dog")) == "Found no photos.")
        #expect(PhotoFindReply.text([], query: parse("dog near Westbay")) == "Found no photos.\nInglenook doesn't look up places.")
        #expect(PhotoFindReply.text(Array(repeating: photos[2], count: 3), query: PhotoQuery(), limit: 2).hasSuffix("…and 1 more"))
    }

    @Test func aBrainsQueryKeepsNoText() {
        let query = parse("screenshots saying password last week").withoutText
        #expect(query.text.isEmpty)
        #expect(query.kinds == [.screenshot])
        #expect(query.hasDates)
    }
}
