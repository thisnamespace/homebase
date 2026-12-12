import Foundation
import InglenookCore

/// Check-ins: questions Inglenook asks on the days they apply, kept in the vault, with the chain of
/// asks handed to iOS while unlocked. Plain code, no brain (rule 12). Your own tick needs no
/// validator; nothing a brain says can mark a check-in done (rule 4).
extension AppModel {
    var checkIns: [CheckIn] { vault.checkIns }

    func checkInState(_ checkIn: CheckIn, now: Date = Date()) -> CheckInState {
        vault.checkInLog.state(of: checkIn, on: now, now: now, calendar: .current)
    }

    /// Due today, in the order of their first ask.
    var checkInsToday: [CheckIn] {
        let now = Date()
        return checkIns.filter { checkIn in
            if case .notDue = checkInState(checkIn, now: now) { return false }
            return true
        }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    var checkInsTodayLine: String? {
        CheckInPlanner.todayLine(checkIns: checkIns, log: vault.checkInLog, now: Date(), calendar: .current)
    }

    /// The question to show. A reminder-backed check-in's title is read live, never kept.
    func checkInTitle(_ checkIn: CheckIn) -> String {
        switch checkIn.subject {
        case .own(let question): question
        case .reminder(let id): reminders.first { $0.id == id }?.title ?? "A reminder"
        }
    }

    func saveCheckIn(_ checkIn: CheckIn) async {
        if !isUITest { _ = await BriefingScheduler.requestPermission() }
        update { vault in
            if let index = vault.checkIns.firstIndex(where: { $0.id == checkIn.id }) {
                vault.checkIns[index] = checkIn
            } else {
                vault.checkIns.append(checkIn)
            }
        }
        await syncCheckIns()
    }

    /// Deletes the check-in and everything recorded for it.
    func deleteCheckIn(_ checkIn: CheckIn) async {
        update { vault in
            vault.checkIns.removeAll { $0.id == checkIn.id }
            vault.checkInLog.forget(checkIn.id)
        }
        await syncCheckIns()
    }

    /// Done, Ask me later or Skip today, for today. Returns a sentence if it couldn't be recorded.
    @discardableResult
    func answer(_ answer: CheckInAnswer, for checkIn: CheckIn, now: Date = Date()) async -> String? {
        var log = vault.checkInLog
        do {
            try log.answer(answer, for: checkIn, now: now, calendar: .current)
        } catch CheckInError.alreadyDone {
            return "This was already marked done today."
        } catch {
            return "This check-in isn't due today."
        }
        update { $0.checkInLog = log }
        if !isUITest { CheckInScheduler.removeDelivered(checkIn, on: now) }
        await syncCheckIns()
        return nil
    }

    /// Done on a check-in: a routine ticks the step showing and moves on; the last step, or a check-in
    /// with no steps, records Done for the day. Returns a sentence if it couldn't be recorded.
    @discardableResult
    func completeStep(_ checkIn: CheckIn, at: Date = Date(), now: Date = Date()) async -> String? {
        guard !checkIn.routineSteps.isEmpty else { return await answer(.done(at: at), for: checkIn, now: now) }
        var log = vault.checkInLog
        let finished: Bool
        do {
            finished = try log.completeStep(checkIn, at: at, now: now, calendar: .current)
        } catch CheckInError.alreadyDone {
            return "This was already marked done today."
        } catch {
            return "This check-in isn't due today."
        }
        update { $0.checkInLog = log }
        if finished, !isUITest { CheckInScheduler.removeDelivered(checkIn, on: now) }
        await syncCheckIns()
        return nil
    }

    /// "Breakfast, 2 of 3" while a routine waits today.
    func checkInStepLine(_ checkIn: CheckIn, now: Date = Date()) -> String? {
        guard let index = vault.checkInLog.currentStep(of: checkIn, now: now, calendar: .current) else { return nil }
        let steps = checkIn.routineSteps
        return "\(steps[index]), \(index + 1) of \(steps.count)"
    }

    func undoCheckIn(_ checkIn: CheckIn, now: Date = Date()) async {
        update { $0.checkInLog.undo(checkIn, now: now, calendar: .current) }
        await syncCheckIns()
    }

    /// A past day, by hand: done at a time, or missed. Labelled Added later.
    func correctCheckIn(_ checkIn: CheckIn, day: Date, doneAt: Date?) async {
        var log = vault.checkInLog
        guard (try? log.correct(checkIn, day: day, doneAt: doneAt, now: Date(), calendar: .current)) != nil else { return }
        update { $0.checkInLog = log }
    }

    /// The time the next ask after a later goes off: in 10, 30 or 60 minutes, or when the next
    /// event today ends.
    func afterNextEvent(now: Date = Date()) -> Date? {
        events.filter { !$0.isAllDay && $0.start > now && Calendar.current.isDate($0.start, inSameDayAs: now) }
            .min { $0.start < $1.start }?.end
    }

    /// Takes in a button pressed on a notification, once Inglenook is unlocked. An answer for a
    /// day that has passed is dropped: the day is closed.
    func takeCheckInResponse() async {
        guard state == .unlocked, let response = NotificationResponder.shared.pendingCheckIn else { return }
        NotificationResponder.shared.pendingCheckIn = nil
        guard let action = response.action,
              let checkIn = checkIns.first(where: { $0.id == response.checkInID }),
              response.day == CheckInPlanner.stamp(response.at, .current) else { return }
        switch action {
        case .done: await completeStep(checkIn, at: response.at, now: response.at)
        case .skip: await answer(.skip(at: response.at), for: checkIn, now: response.at)
        case .later: await answer(.later(until: response.at.addingTimeInterval(10 * 60)), for: checkIn, now: response.at)
        }
    }

    /// Closes past days, takes in chores ticked in Reminders, and hands iOS the asks to come.
    func syncCheckIns() async {
        guard state == .unlocked else { return }
        let now = Date(), calendar = Calendar.current
        var log = vault.checkInLog
        log.absorb(reminders: remindersOn ? reminders : [], checkIns: vault.checkIns, now: now, calendar: calendar)
        log.close(checkIns: vault.checkIns, now: now, calendar: calendar)
        if log != vault.checkInLog { update { $0.checkInLog = log } }
        guard !isUITest else { return }

        var titles: [String: String] = [:]
        for reminder in reminders { titles[reminder.id] = reminder.title }
        // Worded at the level allowed outside the lock: with the briefing off, a check-in says
        // only that one is waiting.
        let asks = CheckInPlanner.plan(checkIns: vault.checkIns, now: now, log: log, level: vault.lockScreenSettings.level,
                                       titles: titles, days: CheckInScheduler.daysAhead, calendar: calendar)
        for checkIn in vault.checkIns {
            log.noteAsks(asks.filter { $0.checkInID == checkIn.id }.map(\.fire), for: checkIn, now: now, calendar: calendar)
        }
        if log != vault.checkInLog { update { $0.checkInLog = log } }
        let pending = await CheckInScheduler.reschedule(asks, calendar: calendar, now: now)
        #if DEBUG
        print("Inglenook: \(asks.count) check-in asks scheduled, \(pending) requests pending in all")
        #endif
    }
}
