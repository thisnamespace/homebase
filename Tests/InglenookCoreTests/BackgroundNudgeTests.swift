import Foundation
import Testing
@testable import InglenookCore

/// The new-clash check iOS runs in the background while Inglenook is locked. It sees only
/// EventKit and `LockScreenSettings`, never the vault.
@Suite("Nudges from the background")
struct BackgroundNudgeTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    /// Thursday 10 December 2026, 20:00. The next morning slot is Friday 11 December at 07:00.
    var now: Date { date("2026-12-10T20:00:00Z") }
    var morning: Date { date("2026-12-11T07:00:00Z") }

    /// Ella's calendar, tagged with her name in the vault, or a number outside it at Counts only.
    func events(_ person: String, piano: Bool = true) -> [FamilyEvent] {
        var list = [FamilyEvent(id: "a", title: "Swimming", start: date("2026-12-12T17:00:00Z"), end: date("2026-12-12T18:00:00Z"),
                                calendarID: "ella", person: person)]
        if piano {
            list.append(FamilyEvent(id: "b", title: "Piano", start: date("2026-12-12T17:30:00Z"), end: date("2026-12-12T18:30:00Z"),
                                    calendarID: "ella", person: person))
        }
        return list
    }

    let secrets = ["Swimming", "Piano", "Ella", "Sam", "\"a\"", "\"b\"", "ella", "17:30"]

    /// A vault with Calendars readable, the briefing at `level` and new-clash nudges `on`.
    func vault(_ level: BriefingLevel, on: Bool = true, history: NudgeHistory = .empty) -> Vault {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.personTags = ["ella": "Ella", "sam": "Sam"]
        vault.briefing = BriefingSettings(level: level, hour: 7, minute: 0)
        vault.nudges = NudgeSettings(newClash: on)
        vault.nudgeHistory = history
        return vault
    }

    /// What the app does while unlocked: take in what the background scheduled, plan from the
    /// vault, keep the history, and write the small file outside the vault.
    func foreground(_ vault: inout Vault, _ file: inout LockScreenSettings?, events: [FamilyEvent], at time: Date) -> NudgePlan {
        vault.nudgeHistory = vault.nudgeHistory.absorbing(file?.clashNudges)
        let plan = NudgeBuilder.plan(now: time, settings: vault.nudges, briefing: vault.briefing, events: events,
                                     reminders: [], history: vault.nudgeHistory, calendar: utc)
        vault.nudgeHistory = plan.history
        file = vault.lockScreenSettings
        return plan
    }

    // MARK: Off unless both switches are on

    @Test func nothingIsKeptOutsideWithTheNewClashSwitchOff() {
        let outside = vault(.details, on: false, history: NudgeHistory(knownClashes: ["k"])).lockScreenSettings
        #expect(outside.clashNudges == nil)
        #expect(NudgeBuilder.background(now: now, lockScreen: outside, events: events("Ella"), calendar: utc) == nil)
    }

    @Test func nothingIsKeptOutsideWithTheBriefingOff() {
        let outside = vault(.off, history: NudgeHistory(knownClashes: ["k"])).lockScreenSettings
        #expect(outside == .off)
        #expect(NudgeBuilder.background(now: now, lockScreen: outside, events: events("Ella"), calendar: utc) == nil)
    }

    @Test func aFileWithKeysButTheBriefingOffSendsNothing() {
        let outside = LockScreenSettings(level: .off, clashNudges: NudgeHistory(knownClashes: []))
        #expect(NudgeBuilder.background(now: now, lockScreen: outside, events: events("1"), calendar: utc) == nil)
    }

    @Test func theFirstBackgroundRunOnlyLearns() throws {
        let outside = LockScreenSettings(level: .summary, personTags: ["ella": "1"], clashNudges: .empty)
        let plan = try #require(NudgeBuilder.background(now: now, lockScreen: outside, events: events("1"), calendar: utc))
        #expect(plan.nudges.isEmpty)
        #expect(plan.history.knownClashes?.count == 1)
    }

    // MARK: Catching a clash added while Inglenook was closed

    @Test func aClashAddedWhileLockedIsNudgedAtCountsOnly() throws {
        var vault = vault(.summary)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella", piano: false), at: now)
        let outside = try #require(file)
        #expect(outside.personTags["ella"] == "1")

        let plan = try #require(NudgeBuilder.background(now: now.addingTimeInterval(3600), lockScreen: outside,
                                                       events: events("1"), calendar: utc))
        let nudge = try #require(plan.nudges.first)
        #expect(plan.nudges.count == 1)
        #expect(nudge.kind == .newClash)
        #expect(nudge.fire == morning)
        #expect(nudge.title == "New clash")
        #expect(nudge.body == "A new clash on Saturday 12 December, at 17:30.")
        for secret in ["Swimming", "Piano", "Ella"] { #expect(!(nudge.title + nudge.body).contains(secret)) }
        #expect(plan.history.scheduled[nudge.key] == morning)
    }

    @Test func atDetailsTheBackgroundNudgeNamesThePerson() throws {
        var vault = vault(.details)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella", piano: false), at: now)
        let outside = try #require(file)
        let plan = try #require(NudgeBuilder.background(now: now, lockScreen: outside,
                                                       events: events(outside.personTags["ella"]!), calendar: utc))
        #expect(plan.nudges.first?.body == "Ella has Swimming and Piano at the same time on Saturday 12 December.")
    }

    @Test func theForegroundAndBackgroundMakeTheSameKeys() throws {
        // The foreground already knows the clash, with Ella's name. The background, with only
        // a number for her, must see it as known.
        var vault = vault(.summary)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella"), at: now)
        let outside = try #require(file)
        let plan = try #require(NudgeBuilder.background(now: now, lockScreen: outside, events: events("1"), calendar: utc))
        #expect(plan.nudges.isEmpty)
    }

    @Test func aClashTheForegroundAlreadyScheduledIsLeftAlone() throws {
        var vault = vault(.summary)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella", piano: false), at: now)
        let first = foreground(&vault, &file, events: events("Ella"), at: now.addingTimeInterval(60))
        #expect(first.nudges.count == 1)
        let outside = try #require(file)
        let plan = try #require(NudgeBuilder.background(now: now.addingTimeInterval(120), lockScreen: outside,
                                                       events: events("1"), calendar: utc))
        #expect(plan.nudges.isEmpty)
    }

    @Test func theBackgroundDoesNotScheduleTheSameNudgeTwice() throws {
        var vault = vault(.summary)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella", piano: false), at: now)
        var outside = try #require(file)
        let first = try #require(NudgeBuilder.background(now: now, lockScreen: outside, events: events("1"), calendar: utc))
        outside.clashNudges = first.history
        let second = try #require(NudgeBuilder.background(now: now.addingTimeInterval(3600), lockScreen: outside,
                                                         events: events("1"), calendar: utc))
        #expect(first.nudges.count == 1)
        #expect(second.nudges.isEmpty)
        #expect(second.history.scheduled == first.history.scheduled)
    }

    // MARK: The foreground never repeats a background nudge

    @Test func afterTheBackgroundNudgeFiredTheForegroundStaysQuiet() throws {
        var vault = vault(.summary)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella", piano: false), at: now)
        var outside = try #require(file)
        let background = try #require(NudgeBuilder.background(now: now, lockScreen: outside, events: events("1"), calendar: utc))
        outside.clashNudges = background.history
        file = outside

        // Inglenook is opened after the nudge fired.
        let later = foreground(&vault, &file, events: events("Ella"), at: morning.addingTimeInterval(3600))
        #expect(later.nudges.isEmpty)
        #expect(vault.nudgeHistory.scheduled[background.nudges[0].key] == morning)
    }

    @Test func beforeTheBackgroundNudgeFiresTheForegroundKeepsIt() throws {
        var vault = vault(.summary)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella", piano: false), at: now)
        var outside = try #require(file)
        let background = try #require(NudgeBuilder.background(now: now, lockScreen: outside, events: events("1"), calendar: utc))
        outside.clashNudges = background.history
        file = outside

        // Inglenook is opened before the morning. Rescheduling replaces every pending nudge, so
        // it must plan the same one again, with the same key and so the same notification.
        let opened = foreground(&vault, &file, events: events("Ella"), at: now.addingTimeInterval(3600))
        #expect(opened.nudges.map(\.key) == background.nudges.map(\.key))
    }

    // MARK: What is kept outside the vault

    @Test func theOutsideCopyHoldsOnlyClashKeys() throws {
        var vault = vault(.details)
        vault.nudges = NudgeSettings(newClash: true, choresOverdue: true, birthday: true)
        vault.nudgeHistory = NudgeHistory(knownClashes: ["0123456789abcdef0123456789abcdef"],
                                          scheduled: ["fedcba9876543210fedcba9876543210": morning])
        let outside = try #require(vault.lockScreenSettings.clashNudges)
        #expect(outside.knownClashes == ["0123456789abcdef0123456789abcdef"])
        #expect(outside.scheduled.isEmpty)
    }

    @Test func theOutsideFileHoldsNoTitlesOrTimes() throws {
        var vault = vault(.summary)
        var file: LockScreenSettings?
        _ = foreground(&vault, &file, events: events("Ella", piano: false), at: now)
        var outside = try #require(file)
        let background = try #require(NudgeBuilder.background(now: now, lockScreen: outside, events: events("1"), calendar: utc))
        outside.clashNudges = background.history
        let json = String(decoding: try JSONEncoder().encode(outside), as: UTF8.self)
        for secret in ["Swimming", "Piano", "Ella", "Sam", "\"a\"", "\"b\""] { #expect(!json.contains(secret)) }
        for key in (background.history.knownClashes ?? []) + Array(background.history.scheduled.keys) {
            #expect(key.count == 32 && key.allSatisfy(\.isHexDigit))
        }
    }

    @Test func anOlderLockScreenFileLoadsWithNoClashMemory() throws {
        let old = #"{"level":"summary","hour":7,"minute":0,"personTags":{},"remindersReadable":false}"#
        let settings = try JSONDecoder().decode(LockScreenSettings.self, from: Data(old.utf8))
        #expect(settings.clashNudges == nil)
    }

    @Test func historyWithTheOlderClashKeysStartsAgainQuietly() throws {
        // Saved before clash keys left out the person: no clash is known, so the next refresh
        // only learns, rather than nudging about every clash in the calendar.
        let old = #"{"knownClashes":["0123456789abcdef0123456789abcdef"],"scheduled":{}}"#
        let history = try JSONDecoder().decode(NudgeHistory.self, from: Data(old.utf8))
        #expect(history.knownClashes == nil)
        let plan = NudgeBuilder.plan(now: now, settings: NudgeSettings(newClash: true), briefing: BriefingSettings(level: .details),
                                     events: events("Ella"), reminders: [], history: history, calendar: utc)
        #expect(plan.nudges.isEmpty)
    }
}
