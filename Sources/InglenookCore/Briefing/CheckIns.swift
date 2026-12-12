import Foundation

// Check-ins: Inglenook asks whether a thing has been done on the days it is due, and keeps
// asking until it gets an answer or reaches the last time. Plain code, no AI (rule 12).
// The plan is docs/plans/extra-support.md; this file is roadmap item 8.1, the core only.

/// What a check-in is about. Medication, meals and anything private are Inglenook's own and stay
/// in the vault. A chore that is already an Apple reminder stays one: the vault keeps only its
/// identifier, and its title is read live (rule 6).
public enum CheckInSubject: Codable, Sendable, Hashable {
    case own(question: String)
    case reminder(id: String)
}

/// One step up the ladder of asks. Every step is optional, per check-in.
public enum CheckInStep: String, Codable, Sendable, CaseIterable, Comparable {
    /// A soft sound and a banner.
    case banner
    /// A short spoken clip: "Sam, morning check-in."
    case voice
    /// A longer clip that says it twice.
    case voiceTwice
    /// An AlarmKit alarm, iOS 26 and later.
    case alarm

    public static func < (lhs: CheckInStep, rhs: CheckInStep) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// A question Inglenook asks on the days it applies, between a start time and a last time.
public struct CheckIn: Codable, Sendable, Hashable, Identifiable {
    /// Stable and random. Never a title, so keys and notification identifiers built from it say nothing.
    public var id: String
    public var subject: CheckInSubject
    /// Whose check-in it is. Said only at Titles, times and names.
    public var person: String?
    /// Calendar weekdays it applies on: 1 is Sunday, 7 is Saturday.
    public var weekdays: Set<Int>
    /// Minutes after midnight of the first ask.
    public var start: Int
    /// Minutes after midnight of the last ask. After it, an unanswered check-in is "Not marked".
    public var lastAsk: Int
    /// Minutes between asks while it waits.
    public var gap: Int
    /// The most asks in a day, whatever the gap and last time allow.
    public var maxTries: Int
    /// Off: ask once. On: ask again at the gap until an answer or the last time.
    public var keepAsking: Bool
    /// The steps switched on, climbed in order, one per ask, staying on the highest.
    public var steps: [CheckInStep]
    /// From the third step on, the gap halves each ask, down to `CheckInPlanner.shortestGap`.
    public var shrinkingGap: Bool
    /// A medication check-in can't be marked done twice in a day. Inglenook records, and never advises on a dose.
    public var isMedication: Bool
    /// The first day it applies. Days before it have no entry.
    public var created: Date
    /// A routine's steps, shown one at a time: "Medication", "Breakfast", "Teeth". Nil for a single
    /// question. Optional so check-ins saved before routines still load.
    public var routine: [String]?

    public init(id: String = UUID().uuidString, subject: CheckInSubject, person: String? = nil,
                weekdays: Set<Int> = Set(1...7), start: Int, lastAsk: Int, gap: Int = 20, maxTries: Int = 10,
                keepAsking: Bool = false, steps: [CheckInStep] = [.banner], shrinkingGap: Bool = false,
                isMedication: Bool = false, created: Date, routine: [String] = []) {
        self.id = id
        self.subject = subject
        self.person = person
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.start = min(max(start, 0), 24 * 60 - 1)
        self.lastAsk = min(max(lastAsk, self.start), 24 * 60 - 1)
        self.gap = max(gap, CheckInPlanner.shortestGap)
        self.maxTries = max(maxTries, 1)
        self.keepAsking = keepAsking
        let chosen = Set(steps)
        self.steps = chosen.isEmpty ? [.banner] : CheckInStep.allCases.filter(chosen.contains)
        self.shrinkingGap = shrinkingGap
        self.isMedication = isMedication
        self.created = created
        let cleaned = routine.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        self.routine = cleaned.isEmpty ? nil : cleaned
    }

    /// The routine's steps, or none for a single question.
    public var routineSteps: [String] { routine ?? [] }

    public func isDue(on day: Date, calendar: Calendar) -> Bool {
        calendar.startOfDay(for: day) >= calendar.startOfDay(for: created)
            && weekdays.contains(calendar.component(.weekday, from: day))
    }

    func time(_ minutes: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: calendar.startOfDay(for: day))
    }
}

/// How a due day ended.
public enum CheckInOutcome: String, Codable, Sendable, Hashable {
    case done
    case skipped
    /// What Inglenook knows when nothing was answered by the last time.
    case notMarked
}

/// One check-in on one due day. A paused or not-due day has none. Kept in the vault, and
/// listed in What Inglenook knows (rule 6). No title: the check-in's own id says which.
public struct CheckInEntry: Codable, Sendable, Hashable {
    public var checkInID: String
    /// The day, as year-month-day in the user's calendar.
    public var day: String
    public var outcome: CheckInOutcome
    /// When it was done or skipped. Nil for not marked.
    public var at: Date?
    /// How many times Inglenook asked.
    public var asks: Int
    /// How many times it was put off with Ask me later.
    public var putOffs: Int
    /// Corrected afterwards, not answered on the day.
    public var addedLater: Bool

    public init(checkInID: String, day: String, outcome: CheckInOutcome, at: Date? = nil, asks: Int = 0,
                putOffs: Int = 0, addedLater: Bool = false) {
        self.checkInID = checkInID
        self.day = day
        self.outcome = outcome
        self.at = at
        self.asks = asks
        self.putOffs = putOffs
        self.addedLater = addedLater
    }
}

/// A stretch with no asks. Always has an end.
public struct CheckInPause: Codable, Sendable, Hashable {
    public var from: Date
    public var until: Date

    public init(from: Date, until: Date) {
        self.from = from
        self.until = max(until, from)
    }

    func covers(_ date: Date) -> Bool { date >= from && date < until }
}

/// Today's answer while the day is still open. Closed days live in `CheckInLog.entries`.
public struct CheckInToday: Codable, Sendable, Hashable {
    public var checkInID: String
    public var day: String
    /// Ask me later: nothing before this time.
    public var laterUntil: Date?
    /// Asks already gone off, from chains since replaced.
    public var asked: Int
    /// When the asks now with iOS go off.
    public var scheduled: [Date]
    public var putOffs: Int
    /// How many of a routine's steps are done today. Nil until the first.
    public var stepsDone: Int?

    public init(checkInID: String, day: String, laterUntil: Date? = nil, asked: Int = 0, scheduled: [Date] = [],
                putOffs: Int = 0, stepsDone: Int? = nil) {
        self.checkInID = checkInID
        self.day = day
        self.laterUntil = laterUntil
        self.asked = asked
        self.scheduled = scheduled
        self.putOffs = putOffs
        self.stepsDone = stepsDone
    }

    /// How many asks had gone off by `time`.
    public func asks(by time: Date) -> Int {
        asked + scheduled.filter { $0 <= time }.count
    }
}

/// The three answers.
public enum CheckInAnswer: Sendable, Hashable {
    case done(at: Date)
    case later(until: Date)
    case skip(at: Date)
}

/// Where a check-in stands on a day.
public enum CheckInState: Sendable, Hashable {
    case waiting(laterUntil: Date?)
    case done(at: Date?)
    case skipped(at: Date?)
    case notMarked
    case notDue
}

public enum CheckInError: Error, Equatable {
    /// A medication check-in already has Done for the day.
    case alreadyDone
    /// The day isn't one the check-in applies to, or it is paused.
    case notDue
    /// Corrections are for past days; today is answered.
    case notPast
}

/// Everything recorded, kept in the vault.
public struct CheckInLog: Codable, Sendable, Equatable {
    public var entries: [CheckInEntry]
    public var open: [CheckInToday]
    public var pauses: [CheckInPause]

    public init(entries: [CheckInEntry] = [], open: [CheckInToday] = [], pauses: [CheckInPause] = []) {
        self.entries = entries
        self.open = open
        self.pauses = pauses
    }

    public static let empty = CheckInLog()

    public func entry(_ checkInID: String, day: String) -> CheckInEntry? {
        entries.first { $0.checkInID == checkInID && $0.day == day }
    }

    func openDay(_ checkInID: String, day: String) -> CheckInToday? {
        open.first { $0.checkInID == checkInID && $0.day == day }
    }

    /// Paused when a pause covers the whole of the day's asking window. A pause covering part of
    /// it only drops the asks inside it, and the day is still recorded.
    public func isPaused(_ checkIn: CheckIn, on day: Date, calendar: Calendar) -> Bool {
        guard let first = checkIn.time(checkIn.start, on: day, calendar: calendar),
              let last = checkIn.time(checkIn.lastAsk, on: day, calendar: calendar) else { return false }
        return pauses.contains { $0.from <= first && $0.until > last }
    }

    public func state(of checkIn: CheckIn, on day: Date, now: Date, calendar: Calendar) -> CheckInState {
        guard checkIn.isDue(on: day, calendar: calendar), !isPaused(checkIn, on: day, calendar: calendar) else { return .notDue }
        let stamp = CheckInPlanner.stamp(day, calendar)
        if let entry = entry(checkIn.id, day: stamp) {
            switch entry.outcome {
            case .done: return .done(at: entry.at)
            case .skipped: return .skipped(at: entry.at)
            case .notMarked: return .notMarked
            }
        }
        if let last = checkIn.time(checkIn.lastAsk, on: day, calendar: calendar), now > last { return .notMarked }
        return .waiting(laterUntil: openDay(checkIn.id, day: stamp)?.laterUntil)
    }

    // MARK: Answers

    /// Records an answer for today. Done and Skip today close the day; Ask me later keeps it open.
    public mutating func answer(_ answer: CheckInAnswer, for checkIn: CheckIn, now: Date, calendar: Calendar) throws {
        guard checkIn.isDue(on: now, calendar: calendar), !isPaused(checkIn, on: now, calendar: calendar) else {
            throw CheckInError.notDue
        }
        let day = CheckInPlanner.stamp(now, calendar)
        if let existing = entry(checkIn.id, day: day) {
            if checkIn.isMedication, existing.outcome == .done { throw CheckInError.alreadyDone }
            entries.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        }
        var today = openDay(checkIn.id, day: day) ?? CheckInToday(checkInID: checkIn.id, day: day)
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        switch answer {
        case .done(let at):
            entries.append(CheckInEntry(checkInID: checkIn.id, day: day, outcome: .done, at: at,
                                        asks: today.asks(by: now), putOffs: today.putOffs))
        case .skip(let at):
            entries.append(CheckInEntry(checkInID: checkIn.id, day: day, outcome: .skipped, at: at,
                                        asks: today.asks(by: now), putOffs: today.putOffs))
        case .later(let until):
            today.asked = today.asks(by: now)
            today.scheduled = []
            today.laterUntil = until
            today.putOffs += 1
            open.append(today)
        }
    }

    /// Undo on today's Done or Skip: back to waiting, keeping the count of asks so far. A routine
    /// goes back to its last step, not the first.
    public mutating func undo(_ checkIn: CheckIn, now: Date, calendar: Calendar) {
        let day = CheckInPlanner.stamp(now, calendar)
        guard let entry = entry(checkIn.id, day: day) else { return }
        entries.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        let steps = checkIn.routineSteps.count
        open.append(CheckInToday(checkInID: checkIn.id, day: day, asked: entry.asks, putOffs: entry.putOffs,
                                 stepsDone: entry.outcome == .done && steps > 1 ? steps - 1 : nil))
    }

    // MARK: Routines

    /// The step to show now, from 0, while a routine waits today. Nil for a single question or once answered.
    public func currentStep(of checkIn: CheckIn, now: Date, calendar: Calendar) -> Int? {
        guard !checkIn.routineSteps.isEmpty, case .waiting = state(of: checkIn, on: now, now: now, calendar: calendar) else {
            return nil
        }
        let done = openDay(checkIn.id, day: CheckInPlanner.stamp(now, calendar))?.stepsDone ?? 0
        return min(done, checkIn.routineSteps.count - 1)
    }

    /// Done on a check-in: for a routine, ticks the step showing and moves to the next; the last
    /// step, or a check-in with no steps, records Done for the day. Returns true once the day is done.
    @discardableResult
    public mutating func completeStep(_ checkIn: CheckIn, at: Date, now: Date, calendar: Calendar) throws -> Bool {
        let steps = checkIn.routineSteps.count
        guard steps > 1, let current = currentStep(of: checkIn, now: now, calendar: calendar), current < steps - 1 else {
            try answer(.done(at: at), for: checkIn, now: now, calendar: calendar)
            return true
        }
        let day = CheckInPlanner.stamp(now, calendar)
        var today = openDay(checkIn.id, day: day) ?? CheckInToday(checkInID: checkIn.id, day: day)
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        today.stepsDone = current + 1
        open.append(today)
        return false
    }

    /// Notes when today's asks, just handed to iOS in place of any before, go off, so the history
    /// can count those that did. Asks from the old chain that have gone off are kept in the count.
    public mutating func noteAsks(_ fires: [Date], for checkIn: CheckIn, now: Date, calendar: Calendar) {
        let day = CheckInPlanner.stamp(now, calendar)
        guard entry(checkIn.id, day: day) == nil else { return }
        var today = openDay(checkIn.id, day: day) ?? CheckInToday(checkInID: checkIn.id, day: day)
        let ahead = fires.filter { $0 > now && CheckInPlanner.stamp($0, calendar) == day }.sorted()
        guard today.scheduled.filter({ $0 > now }) != ahead else { return }
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        today.asked = today.asks(by: now)
        today.scheduled = ahead
        open.append(today)
    }

    /// A past day corrected by hand: "I did this" with a time, or "I missed this". Labelled Added later.
    public mutating func correct(_ checkIn: CheckIn, day: Date, doneAt: Date?, now: Date, calendar: Calendar) throws {
        guard calendar.startOfDay(for: day) < calendar.startOfDay(for: now) else { throw CheckInError.notPast }
        guard checkIn.isDue(on: day, calendar: calendar), !isPaused(checkIn, on: day, calendar: calendar) else {
            throw CheckInError.notDue
        }
        let stamp = CheckInPlanner.stamp(day, calendar)
        let old = entry(checkIn.id, day: stamp)
        entries.removeAll { $0.checkInID == checkIn.id && $0.day == stamp }
        entries.append(CheckInEntry(checkInID: checkIn.id, day: stamp, outcome: doneAt == nil ? .notMarked : .done,
                                    at: doneAt, asks: old?.asks ?? 0, putOffs: old?.putOffs ?? 0, addedLater: true))
    }

    /// A chore ticked in Apple's Reminders counts as done at the time it was ticked.
    public mutating func absorb(reminders: [FamilyReminder], checkIns: [CheckIn], now: Date, calendar: Calendar) {
        for checkIn in checkIns {
            guard case .reminder(let id) = checkIn.subject,
                  let completed = reminders.first(where: { $0.id == id })?.completed,
                  calendar.isDate(completed, inSameDayAs: now),
                  entry(checkIn.id, day: CheckInPlanner.stamp(now, calendar)) == nil else { continue }
            try? answer(.done(at: completed), for: checkIn, now: now, calendar: calendar)
        }
    }

    // MARK: Closing days

    /// Writes "Not marked" for every due day that has ended unanswered, from each check-in's first
    /// day to today, so every due day ends with exactly one entry. Paused and not-due days get none,
    /// and entries for check-ins that no longer exist are kept until `forget` removes them.
    public mutating func close(checkIns: [CheckIn], now: Date, calendar: Calendar, keepDays: Int = CheckInPlanner.keepDays) {
        let today = calendar.startOfDay(for: now)
        let oldest = calendar.date(byAdding: .day, value: -keepDays, to: today) ?? today
        for checkIn in checkIns {
            var day = max(calendar.startOfDay(for: checkIn.created), oldest)
            while day <= today {
                if case .notMarked = state(of: checkIn, on: day, now: now, calendar: calendar),
                   entry(checkIn.id, day: CheckInPlanner.stamp(day, calendar)) == nil {
                    let stamp = CheckInPlanner.stamp(day, calendar)
                    let opened = openDay(checkIn.id, day: stamp)
                    let last = checkIn.time(checkIn.lastAsk, on: day, calendar: calendar) ?? now
                    entries.append(CheckInEntry(checkInID: checkIn.id, day: stamp, outcome: .notMarked,
                                                asks: opened?.asks(by: last) ?? 0, putOffs: opened?.putOffs ?? 0))
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        let todayStamp = CheckInPlanner.stamp(now, calendar)
        open.removeAll { $0.day != todayStamp }
        open.removeAll { today in entries.contains { $0.checkInID == today.checkInID && $0.day == today.day } }
        pauses.removeAll { $0.until <= oldest }
    }

    /// Deletes everything recorded for a check-in.
    public mutating func forget(_ checkInID: String) {
        entries.removeAll { $0.checkInID == checkInID }
        open.removeAll { $0.checkInID == checkInID }
    }
}

/// One ask, worded at the briefing level, ready for the notification centre.
public struct CheckInAsk: Sendable, Equatable, Identifiable {
    /// Opaque: a hash of the check-in's id, the day and the try. Also the notification's identifier,
    /// so the chain can be cancelled from `CheckInPlanner.keys` without opening the vault.
    public var key: String
    public var checkInID: String
    public var fire: Date
    /// Which ask of the day, from 0.
    public var attempt: Int
    public var step: CheckInStep
    public var title: String
    public var body: String

    public var id: String { key }
}

/// Plans the day's asks for each check-in and words them. Plain code, no AI.
public enum CheckInPlanner {
    /// iOS keeps at most 64 pending notification requests per app.
    public static let systemLimit = 64
    /// No gap is shorter than this.
    public static let shortestGap = 5
    /// History older than this is dropped by default. Decision 6 in the plan is still open.
    public static let keepDays = 365

    /// The asks still to come for one check-in on the day of `now`. None when it isn't due, is
    /// paused, is answered, or has passed its last time. Never after the last time, never more
    /// than `maxTries` in one chain, and nothing before Ask me later's time, after which a new
    /// chain climbs again from the first step.
    public static func asks(for checkIn: CheckIn, now: Date, log: CheckInLog, level: BriefingLevel,
                            title: String? = nil, calendar: Calendar) -> [CheckInAsk] {
        guard case .waiting(let laterUntil) = log.state(of: checkIn, on: now, now: now, calendar: calendar),
              let first = checkIn.time(checkIn.start, on: now, calendar: calendar),
              let last = checkIn.time(checkIn.lastAsk, on: now, calendar: calendar) else { return [] }
        let day = stamp(now, calendar)
        let times = schedule(checkIn, first: first, last: last, laterUntil: laterUntil)
        let next = log.currentStep(of: checkIn, now: now, calendar: calendar)
        return times.enumerated().compactMap { index, slot in
            guard slot.fire > now, !log.pauses.contains(where: { $0.covers(slot.fire) }) else { return nil }
            let words = wording(checkIn, step: slot.step, level: level, title: title, routineStep: next)
            return CheckInAsk(key: key(checkIn.id, day: day, attempt: index), checkInID: checkIn.id, fire: slot.fire,
                              attempt: index, step: slot.step, title: words.title, body: words.body)
        }
    }

    /// The most pending requests check-ins may use: iOS's limit, less the 7 mornings of the
    /// briefing and the most nudges `NudgeBuilder` schedules, so together they never pass 64.
    public static let budget = systemLimit - 7
        - (NudgeBuilder.maxClashNudges + 1 + NudgeBuilder.maxBirthdayNudges)

    /// Every check-in's asks for today and the next `days - 1` days, cut to the soonest `budget`.
    /// Inglenook plans again at each unlock, so later days fill in as the nearer ones pass.
    public static func plan(checkIns: [CheckIn], now: Date, log: CheckInLog, level: BriefingLevel,
                            titles: [String: String] = [:], days: Int = 1, budget: Int = budget,
                            calendar: Calendar) -> [CheckInAsk] {
        let today = calendar.startOfDay(for: now)
        let all = (0..<max(days, 1)).flatMap { offset -> [CheckInAsk] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return [] }
            let from = offset == 0 ? now : day
            return checkIns.flatMap { checkIn -> [CheckInAsk] in
                var title: String?
                if case .reminder(let id) = checkIn.subject { title = titles[id] }
                return asks(for: checkIn, now: from, log: log, level: level, title: title, calendar: calendar)
            }
        }
        return Array(all.sorted { ($0.fire, $0.key) < ($1.fire, $1.key) }.prefix(max(budget, 0)))
    }

    /// Every notification identifier a check-in could use on a day, so an answer can cancel the
    /// whole chain, including asks scheduled before a later or an undo moved them.
    public static func keys(for checkIn: CheckIn, on day: Date, calendar: Calendar) -> [String] {
        let stamp = stamp(day, calendar)
        return (0..<checkIn.maxTries).map { key(checkIn.id, day: stamp, attempt: $0) }
    }

    /// The fire times and steps for a day, before dropping any that have passed.
    static func schedule(_ checkIn: CheckIn, first: Date, last: Date, laterUntil: Date?) -> [(fire: Date, step: CheckInStep)] {
        var result: [(fire: Date, step: CheckInStep)] = []
        // Ask me later restarts the climb from the first step at its time.
        var fire = max(first, laterUntil ?? first)
        var climb = 0
        var gap = checkIn.gap
        let tries = checkIn.keepAsking ? checkIn.maxTries : 1
        while result.count < tries, fire <= last {
            let step = checkIn.steps[min(climb, checkIn.steps.count - 1)]
            result.append((fire, step))
            if checkIn.shrinkingGap, climb >= 2 { gap = max(gap / 2, shortestGap) }
            climb += 1
            fire = fire.addingTimeInterval(Double(gap) * 60)
        }
        return result
    }

    // MARK: Wording

    /// At Titles, times and names: whose it is and the question. Below that: only that a check-in
    /// is waiting, with no question, title or name, as the briefing level allows on the lock screen.
    public static func wording(_ checkIn: CheckIn, step: CheckInStep, level: BriefingLevel,
                               title: String? = nil, routineStep: Int? = nil) -> (title: String, body: String) {
        switch level {
        case .details:
            var question: String
            switch checkIn.subject {
            case .own(let text): question = BriefingBuilder.short(text)
            case .reminder: question = title.map { "Have you done \(BriefingBuilder.short($0))?" } ?? "A check-in is waiting."
            }
            // A routine says which step is next: "Morning: Breakfast, 2 of 3".
            let steps = checkIn.routineSteps
            if !steps.isEmpty {
                let index = min(routineStep ?? 0, steps.count - 1)
                question += ": \(BriefingBuilder.short(steps[index])), \(index + 1) of \(steps.count)"
            }
            if let person = checkIn.person.map(BriefingBuilder.short), !person.isEmpty {
                return ("\(person), check-in", question)
            }
            return ("Check-in", question)
        case .summary, .off:
            return ("Check-in", "A check-in is waiting. Open Inglenook to answer.")
        }
    }

    /// The only count shown: today's. "4 of 6 done". No streaks.
    public static func todayLine(checkIns: [CheckIn], log: CheckInLog, now: Date, calendar: Calendar) -> String? {
        let states = checkIns.map { log.state(of: $0, on: now, now: now, calendar: calendar) }
        let due = states.filter { if case .notDue = $0 { false } else { true } }
        guard !due.isEmpty else { return nil }
        let done = due.filter { if case .done = $0 { true } else { false } }.count
        return "\(done) of \(due.count) done"
    }

    // MARK: Helpers

    static func key(_ checkInID: String, day: String, attempt: Int) -> String {
        "checkin-" + NudgeBuilder.key("checkin", checkInID, day, String(attempt))
    }

    public static func stamp(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let month = parts.month ?? 0, day = parts.day ?? 0
        return "\(parts.year ?? 0)-\(month < 10 ? "0" : "")\(month)-\(day < 10 ? "0" : "")\(day)"
    }
}

/// The history as CSV, for the share sheet. Only what the user chose to export leaves, and only
/// when they share it.
public enum CheckInExport {
    public static func csv(_ checkIn: CheckIn, title: String, log: CheckInLog, calendar: Calendar) -> String {
        var lines = ["Check-in,Day,Outcome,Time,Asks,Put off,Added later"]
        let name = "\"" + title.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        for entry in log.entries.filter({ $0.checkInID == checkIn.id }).sorted(by: { $0.day < $1.day }) {
            let outcome: String
            switch entry.outcome {
            case .done: outcome = "Done"
            case .skipped: outcome = "Skipped"
            case .notMarked: outcome = "Not marked"
            }
            let time = entry.at.map { BriefingBuilder.time($0, calendar) } ?? ""
            lines.append([name, entry.day, outcome, time, String(entry.asks), String(entry.putOffs),
                          entry.addedLater ? "Yes" : "No"].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Plain counting over the history. Nothing shows from fewer than `minimumEntries`, and every line
/// carries its count.
public enum CheckInPatterns {
    public static let minimumEntries = 5
    public static let recentDays = 14

    /// The last due days, newest first, with their entries.
    public static func recent(_ checkIn: CheckIn, log: CheckInLog, limit: Int = recentDays) -> [CheckInEntry] {
        Array(log.entries.filter { $0.checkInID == checkIn.id }.sorted { $0.day > $1.day }.prefix(limit))
    }

    /// "Done 7 of the last 8 Tuesdays" for a check-in on one weekday, otherwise "Done 7 of the
    /// last 8 days". Nil under the minimum.
    public static func fact(_ checkIn: CheckIn, log: CheckInLog, calendar: Calendar) -> String? {
        let entries = recent(_: checkIn, log: log, limit: 8)
        guard entries.count >= minimumEntries else { return nil }
        let done = entries.filter { $0.outcome == .done }.count
        var noun = "days"
        if checkIn.weekdays.count == 1, let weekday = checkIn.weekdays.first {
            noun = weekdayNames[weekday - 1] + "s"
        }
        return "Done \(done) of the last \(entries.count) \(noun)"
    }

    /// The usual time it is done, as minutes after midnight: the median of done entries. Nil under the minimum.
    public static func usualDoneTime(_ checkIn: CheckIn, log: CheckInLog, calendar: Calendar) -> (minutes: Int, count: Int)? {
        let times = log.entries.filter { $0.checkInID == checkIn.id && $0.outcome == .done }.compactMap(\.at)
            .map { calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) }.sorted()
        guard times.count >= minimumEntries else { return nil }
        return (times[times.count / 2], times.count)
    }

    static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
}
