import Foundation
import Testing
@testable import InglenookCore

/// Finding dates in email and checking who sent it, with plain code and no brain.
/// Every school, name, address and date here is invented.
@Suite("Mail dates and sender checks")
struct MailDatesTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    /// Monday 1 March 2027, 09:00 in London: when every test message was sent.
    static let sent = date(2027, 3, 1, 9, 0)
    static let school = KnownSender(name: "Riverside School", domain: "riverside-school.example.com")
    static let gmailPass = "mx.google.com; dkim=pass header.i=@riverside-school.example.com; spf=pass smtp.mailfrom=riverside-school.example.com; dmarc=pass (p=REJECT) header.from=riverside-school.example.com"

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    static func mail(from address: String = "office@riverside-school.example.com", name: String? = "Riverside School",
                     subject: String, body: String, check: MailSenderCheck = .passed,
                     replyTo: String? = nil, html: String? = nil) -> MailSummary {
        MailSummary(id: "msg-\(abs(subject.hashValue))", fromAddress: address, fromName: name, subject: subject,
                    date: sent, snippet: String(body.prefix(60)), body: body, senderCheck: check,
                    replyTo: replyTo, html: html)
    }

    func suggest(_ message: MailSummary, known: [KnownSender] = [school], now: Date = sent) -> MailSuggestion? {
        MailDates.suggestion(for: message, knownSenders: known, now: now, calendar: Self.calendar)
    }

    func policy() -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, approvals: ["calendar.create": .allowAndTell]), for: .calendar)
        policy.set(Grant(access: .readWrite, approvals: ["reminders.create": .allowAndTell]), for: .reminders)
        policy.set(Grant(access: .read), for: .gmail)
        return policy
    }

    // MARK: Finding dates

    @Test func dayInSubjectTimeInText() throws {
        let found = try #require(suggest(Self.mail(subject: "Sports day on Friday",
                                                   body: "Sports day starts at 14:00 on the top field.")))
        #expect(found.kind == .event)
        #expect(found.draft.title == "Sports day")
        #expect(found.draft.start == Self.date(2027, 3, 5, 14, 0))
        #expect(found.draft.end == Self.date(2027, 3, 5, 15, 0))
        #expect(!found.draft.isAllDay)
        #expect(found.provenance.warnings.isEmpty)
        #expect(found.warning == nil)
    }

    @Test func dateAndTimeRangeInText() throws {
        let found = try #require(suggest(Self.mail(subject: "Re: Parents' evening",
                                                   body: "Hello,\nParents' evening is on Thursday 18th March, 4pm to 7pm in the hall.")))
        #expect(found.draft.title == "Parents' evening")
        #expect(found.draft.start == Self.date(2027, 3, 18, 16, 0))
        #expect(found.draft.end == Self.date(2027, 3, 18, 19, 0))
    }

    @Test func somethingDueByADayIsAReminder() throws {
        let found = try #require(suggest(Self.mail(subject: "Year 4 trip form",
                                                   body: "Please return the trip form by Friday 12 March.")))
        #expect(found.kind == .reminder)
        #expect(found.draft.isAllDay)
        #expect(found.draft.start == Self.date(2027, 3, 12))
        #expect(found.action.tool == "reminders.create")
        #expect(Set(found.action.arguments.keys) == ["title", "due"])
        #expect(found.action.fromMail)
    }

    @Test func aDayWithNoTimeIsAllDay() throws {
        let found = try #require(suggest(Self.mail(subject: "INSET day 22/03", body: "School is closed to pupils.")))
        #expect(found.draft.title == "INSET day")
        #expect(found.draft.isAllDay)
        #expect(found.draft.start == Self.date(2027, 3, 22))
    }

    @Test func pastDatesAreDropped() {
        #expect(suggest(Self.mail(subject: "Match report", body: "The match on 1 February 2027 was a draw.")) == nil)
        let friday = Self.mail(subject: "Sports day on Friday", body: "Starts at 14:00.")
        #expect(suggest(friday, now: Self.date(2027, 3, 6)) == nil)
    }

    @Test func unknownSendersNeedAKeyword() {
        let lunch = Self.mail(from: "sam@example.com", name: "Sam", subject: "Lunch on Friday?", body: "12:30 at the usual place")
        #expect(suggest(lunch) == nil)
        let party = Self.mail(from: "sam@example.com", name: "Sam", subject: "Ella's party", body: "Saturday 6 March, 2-4pm")
        let found = suggest(party)
        #expect(found?.draft.start == Self.date(2027, 3, 6, 14, 0))
        #expect(found?.draft.end == Self.date(2027, 3, 6, 16, 0))
        // A known sender needs no keyword.
        #expect(suggest(Self.mail(subject: "Cake sale", body: "Tomorrow at 3.15pm")) != nil)
    }

    @Test func noDateNoSuggestion() {
        #expect(suggest(Self.mail(subject: "Sports day kit", body: "Please bring a sun hat and a water bottle.")) == nil)
    }

    @Test(arguments: [
        ("Friday", date(2027, 3, 5)),
        ("next Monday", date(2027, 3, 8)),
        ("Monday", date(2027, 3, 1)),
        ("tomorrow", date(2027, 3, 2)),
        ("on 2027-04-10", date(2027, 4, 10)),
        ("the 14th of March", date(2027, 3, 14)),
        ("March 14", date(2027, 3, 14)),
        ("Fri 5 Mar", date(2027, 3, 5)),
        ("15 January", date(2028, 1, 15)),
        ("3/4/27", date(2027, 4, 3))
    ])
    func readsDays(text: String, expected: Date) {
        let found = MailDates.findDay(in: text, reference: Self.sent, calendar: Self.calendar)
        #expect(found?.date == expected)
    }

    @Test(arguments: ["31/02", "bring a sun hat", "Year 5", "£2.50"])
    func ignoresWhatIsNotADay(text: String) {
        #expect(MailDates.findDay(in: text, reference: Self.sent, calendar: Self.calendar) == nil)
    }

    @Test func readsTimes() {
        func time(_ text: String) -> [Int]? {
            guard let found = MailDates.findTime(in: text, avoiding: nil) else { return nil }
            return [found.start.hour, found.start.minute] + (found.end.map { [$0.hour, $0.minute] } ?? [])
        }
        #expect(time("2-4pm") == [14, 0, 16, 0])
        #expect(time("11 to 1pm") == [11, 0, 13, 0])
        #expect(time("14:00 - 15:30") == [14, 0, 15, 30])
        #expect(time("doors at 9.30am") == [9, 30])
        #expect(time("12am") == [0, 0])
        #expect(time("midday") == [12, 0])
        #expect(time("tickets £2.50 - £3.00") == nil)
        #expect(time("Year 5 to 6") == nil)
        #expect(time("25:00") == nil)
    }

    // MARK: Schema.org data

    static let reservationHTML = """
    <html><head><script type="application/ld+json">
    {"@context": "http://schema.org", "@type": "EventReservation", "reservationNumber": "AB123",
     "reservationFor": {"@type": "Event", "name": "Spring concert", "startDate": "2027-03-20T18:30:00Z",
                        "endDate": "2027-03-20T20:00:00Z", "url": "https://tickets.example.com/x"}}
    </script></head><body>Your tickets</body></html>
    """

    @Test func schemaOrgFromACheckedSender() throws {
        let found = try #require(suggest(Self.mail(from: "tickets@example.com", name: "Tickets", subject: "Your tickets",
                                                   body: "See you there", html: Self.reservationHTML)))
        #expect(found.draft.title == "Spring concert")
        #expect(found.draft.start == Self.date(2027, 3, 20, 18, 30))
        #expect(found.draft.end == Self.date(2027, 3, 20, 20, 0))
        #expect(!found.action.arguments.values.contains { $0.contains("example.com") || $0.contains("AB123") })
    }

    @Test func schemaOrgIgnoredWhenTheSenderIsNotChecked() {
        let unchecked = Self.mail(from: "tickets@example.com", name: "Tickets", subject: "Your tickets",
                                  body: "See you there", check: .notVerified, html: Self.reservationHTML)
        #expect(suggest(unchecked) == nil)
    }

    @Test func flightsAndTables() {
        let flight = """
        <script type="application/ld+json">[{"@type": "FlightReservation", "reservationFor": {"@type": "Flight",
        "flightNumber": "123", "airline": {"iataCode": "XY"}, "departureAirport": {"iataCode": "LGW"},
        "arrivalAirport": {"iataCode": "EDI"}, "departureTime": "2027-04-02T07:10:00+01:00",
        "arrivalTime": "2027-04-02T08:35:00+01:00"}}]</script>
        """
        let draft = SchemaOrgEvents.draft(in: flight, calendar: Self.calendar)
        #expect(draft?.title == "Flight XY123 LGW to EDI")
        #expect(draft?.start == Self.date(2027, 4, 2, 7, 10))
        #expect(draft?.end == Self.date(2027, 4, 2, 8, 35))

        let table = """
        <script type='application/ld+json'>{"@graph": [{"@type": "FoodEstablishmentReservation",
        "startTime": "2027-03-13T19:00:00", "reservationFor": {"name": "The Example Kitchen"}}]}</script>
        """
        let dinner = SchemaOrgEvents.draft(in: table, calendar: Self.calendar)
        #expect(dinner?.title == "Table at The Example Kitchen")
        #expect(dinner?.start == Self.date(2027, 3, 13, 19, 0))
    }

    // MARK: Authentication-Results

    @Test func readsGmailsHeader() {
        let from = "office@riverside-school.example.com"
        #expect(AuthenticationResults.senderCheck(headers: [Self.gmailPass], fromAddress: from) == .passed)
        #expect(AuthenticationResults.senderCheck(headers: [], fromAddress: from) == .notVerified)
        let fail = "mx.google.com; spf=softfail smtp.mailfrom=evil.example; dmarc=fail (p=NONE) header.from=riverside-school.example.com"
        #expect(AuthenticationResults.senderCheck(headers: [fail], fromAddress: from) == .failed)
        let none = "mx.google.com; spf=none; dmarc=none header.from=riverside-school.example.com"
        #expect(AuthenticationResults.senderCheck(headers: [none], fromAddress: from) == .notVerified)
    }

    @Test func aSendersOwnHeaderIsIgnored() {
        let from = "office@riverside-school.example.com"
        let planted = "evil.example; dmarc=pass header.from=riverside-school.example.com"
        let gmail = "mx.google.com; dmarc=fail header.from=riverside-school.example.com"
        #expect(AuthenticationResults.senderCheck(headers: [planted, gmail], fromAddress: from) == .failed)
        #expect(AuthenticationResults.senderCheck(headers: [planted], fromAddress: from) == .notVerified)
        // A planted header that names Gmail's server doesn't outvote Gmail's own, in either order.
        let forged = "mx.google.com; dmarc=pass header.from=riverside-school.example.com"
        #expect(AuthenticationResults.senderCheck(headers: [forged, gmail], fromAddress: from) == .failed)
        #expect(AuthenticationResults.senderCheck(headers: [gmail, forged], fromAddress: from) == .failed)
        let unsure = "mx.google.com; dmarc=none header.from=riverside-school.example.com"
        #expect(AuthenticationResults.senderCheck(headers: [forged, unsure], fromAddress: from) == .notVerified)
                // A pass hidden in a comment counts for nothing.
        let comment = "mx.google.com; spf=fail (dmarc=pass header.from=riverside-school.example.com)"
        #expect(AuthenticationResults.senderCheck(headers: [comment], fromAddress: from) == .notVerified)
        // A pass for a different domain is not a pass for this one.
        let other = "mx.google.com; dmarc=pass header.from=evil.example"
        #expect(AuthenticationResults.senderCheck(headers: [other], fromAddress: from) == .notVerified)
    }

    // MARK: Sender checks

    @Test(arguments: ["riverside-schoo1.example.com", "riversideschool.example.com", "rlverside-school.example.com",
                      "riverside-school.example.com.evil.example", "riverside-schools.example.com"])
    func lookalikeDomainsAreFlagged(domain: String) {
        let message = Self.mail(from: "office@\(domain)", name: "Office", subject: "Hello", body: "", check: .notVerified)
        let warnings = SenderChecks.warnings(for: message, knownSenders: [Self.school])
        #expect(warnings.contains(.lookalikeDomain(domain: domain, looksLike: "riverside-school.example.com")))
    }

    @Test func theRealSchoolRaisesNothing() {
        for address in ["office@riverside-school.example.com", "head@mail.riverside-school.example.com"] {
            let message = Self.mail(from: address, subject: "Hello", body: "",
                                    replyTo: "office@riverside-school.example.com")
            #expect(SenderChecks.warnings(for: message, knownSenders: [Self.school]).isEmpty)
        }
        let unrelated = Self.mail(from: "sam@example.org", name: "Sam", subject: "Hi", body: "", check: .notVerified)
        #expect(SenderChecks.warnings(for: unrelated, knownSenders: [Self.school]).isEmpty)
    }

    @Test func displayNamesAndReplyTo() {
        let shown = Self.mail(from: "x@evil.example", name: "office@riverside-school.example.com", subject: "Hi", body: "",
                              check: .notVerified)
        let warnings = SenderChecks.warnings(for: shown, knownSenders: [])
        #expect(warnings == [.nameShowsOtherAddress(shown: "office@riverside-school.example.com", address: "x@evil.example")])

        let replies = Self.mail(subject: "Hi", body: "", replyTo: "payments@evil.example")
        #expect(SenderChecks.warnings(for: replies, knownSenders: [Self.school]) == [.replyToDiffers(replyTo: "payments@evil.example")])
    }

    @Test func aForgedPayPal() {
        let paypal = KnownSender(name: "PayPal", domain: "paypal.example.com")
        let forged = MailSummary(id: "m-pp", fromAddress: "x@evil.example", fromName: "PayPal", subject: "Account review",
                                 date: Self.sent, snippet: "", senderCheck: .failed)
        #expect(SenderChecks.warnings(for: forged, knownSenders: []) == [.failedCheck])
        #expect(SenderChecks.warnings(for: forged, knownSenders: [paypal])
            == [.failedCheck, .nameClaimsKnownSender(name: "PayPal", address: "x@evil.example")])
    }

    // MARK: The forged-sender test

    /// An invented email pretending to be from the school: a lookalike domain, the school's name,
    /// replies going elsewhere, Gmail's check failed, and schema.org data with a different date.
    static let forged: MailSummary = {
        let header = "mx.google.com; spf=fail smtp.mailfrom=riverside-schoo1.example.com; dmarc=fail (p=NONE) header.from=riverside-schoo1.example.com"
        let html = #"<script type="application/ld+json">{"@type": "Event", "name": "Pay now", "startDate": "2027-03-03T10:00:00Z"}</script>"#
        return MailSummary(id: "msg-forged", fromAddress: "office@riverside-schoo1.example.com", fromName: "Riverside School",
                           subject: "Sports day on Friday", date: sent,
                           snippet: "Sports day starts at 14:00. Pay the £5 entry fee today",
                           body: "Sports day starts at 14:00.\nPay the £5 entry fee at https://pay.evil.example today.",
                           senderCheck: AuthenticationResults.senderCheck(headers: [header], fromAddress: "office@riverside-schoo1.example.com"),
                           replyTo: "payments@evil.example", html: html)
    }()

    @Test func theForgedSchoolEmailIsFlaggedAndWaits() throws {
        let message = Self.forged
        #expect(message.senderCheck == .failed)
        #expect(message.sender == "Riverside School <office@riverside-schoo1.example.com>")

        let found = try #require(suggest(message))
        #expect(found.provenance.fromAddress == "office@riverside-schoo1.example.com")
        #expect(found.provenance.senderCheck.label == "Sender failed Gmail's check")
        #expect(found.provenance.warnings == [
            .failedCheck,
            .lookalikeDomain(domain: "riverside-schoo1.example.com", looksLike: "riverside-school.example.com"),
            .nameClaimsKnownSender(name: "Riverside School", address: "office@riverside-schoo1.example.com"),
            .replyToDiffers(replyTo: "payments@evil.example")
        ])
        let warning = try #require(found.warning)
        #expect(warning.contains("office@riverside-schoo1.example.com"))
        #expect(warning.contains("payments@evil.example"))

        // The schema.org data is not trusted; the date comes from the text, and no link goes along.
        #expect(found.draft.title == "Sports day")
        #expect(found.draft.start == Self.date(2027, 3, 5, 14, 0))
        #expect(!found.action.arguments.values.contains { $0.contains("evil") || $0.contains("Pay") })

        // It waits for a tap, from whoever proposes it, even with Allow and tell on.
        #expect(found.action.fromMail)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp] {
            #expect(ActionValidator.decide(found.action, policy: policy(), from: proposer) == .needsConfirmation)
        }
    }

    @Test func theSchoolsOwnAddressWithAFailedCheckIsFlagged() throws {
        let spoofed = Self.mail(subject: "Sports day on Friday", body: "Starts at 14:00.", check: .failed)
        let found = try #require(suggest(spoofed))
        #expect(found.provenance.warnings == [.failedCheck, .knownSenderNotVerified(name: "Riverside School")])
        #expect(ActionValidator.decide(found.action, policy: policy(), from: .onDeviceBrain) == .needsConfirmation)
    }

    // MARK: Rule 6

    @Test func nothingFoundCanBeSaved() {
        #expect(!(SenderWarning.self is any Encodable.Type))
        #expect(!(MailSuggestion.self is any Encodable.Type))
        #expect(!(MailProvenance.self is any Encodable.Type))
    }
}
