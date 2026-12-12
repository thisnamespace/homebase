import Foundation
import InglenookCore
import Observation
#if os(macOS)
import AppKit
import InglenookSocket
#endif
#if os(iOS)
import WidgetKit
#endif

/// The orchestrator: it holds the unlocked vault, asks the brain, and runs only what the grants allow.
@MainActor
@Observable
final class AppModel {
    enum LockState: Equatable {
        case locked
        case unlocking
        case unlocked
        case failed(String)
    }

    struct PendingAction: Identifiable {
        let id = UUID()
        let action: ProposedAction
        let summary: String
        /// Where it came from when not your own question: a skill's name, or an AI app on the Mac.
        let from: String?
        /// Who proposed it. The grant is checked again on Confirm, for the same proposer.
        var proposer: Proposer = .onDeviceBrain
    }

    /// How to take back a change made without asking. Held in memory only, for `undoWindow`.
    enum UndoStep {
        case removeEvent(id: String)
        case removeReminder(id: String)
        case reopenReminder(id: String)
        case forgetMemory(id: UUID)
    }

    /// A change made under "Allow and tell me", shown in Ask with an Undo button.
    struct DoneForYou: Identifiable {
        let id = UUID()
        let summary: String
        let undo: UndoStep?
        let record: ActionRecord.ID
        let date = Date()
    }

    /// A draft waiting in iOS's own sheet after Confirm (roadmap 2.7). Held in memory only, and
    /// dropped when the sheet closes or Inglenook locks: never written to the vault (rule 6).
    struct Outbound: Identifiable {
        enum Kind {
            case message(OutgoingMessage)
            case email(OutgoingEmail)
            /// An .ics file in a temporary folder, deleted when the share sheet closes.
            case invite(URL)
        }
        let id = UUID()
        let kind: Kind
    }

    /// How long a change made without asking can be undone from Ask.
    static let undoWindow: TimeInterval = 5 * 60

    struct AskResult {
        var reply: String
        var done: [String] = []
        /// Changes made without asking, each with its Undo.
        var doneForYou: [DoneForYou] = []
        var refused: [String] = []
        var proposedSkills = 0
        var sentTo: String?
        /// The events, reminders and facts the answer talks about, from what the brain was shown.
        /// Shown beneath it from Inglenook's own data, never from the brain's words.
        var mentions: [ContextItem] = []
        /// Changes this answer proposed, which wait under it for Confirm or Skip.
        var proposed: [PendingAction.ID] = []
    }

    private(set) var state: LockState = .locked
    private(set) var vault: Vault = .fresh
    private(set) var events: [FamilyEvent] = []
    /// Open reminders and those ticked off today. Held in memory only while unlocked.
    private(set) var reminders: [FamilyReminder] = []
    var pending: [PendingAction] = []
    /// The sheet to show for a confirmed message, email or invite. Nothing goes until Send in it.
    var outbound: Outbound?
    /// The invite file's folder, kept apart from `outbound` so it is deleted however the sheet closes.
    @ObservationIgnored private var outboundFolder: URL?
    /// Ids of changes made without asking that were undone in this session.
    private(set) var undone: Set<DoneForYou.ID> = []
    /// The conversation in Ask. In memory only, cleared on lock: never written to the vault (rule 6).
    private(set) var conversation = Conversation()
    /// What happened on each of your turns, for the thread in Ask. Cleared with the conversation.
    private(set) var exchanges: [Exchange] = []

    struct Exchange: Identifiable {
        let id = UUID()
        let question: String
        var result: AskResult?
        var error: String?
        /// An answer the user pasted back from the Claude app, rather than a question.
        var pasted = false
    }

    /// The consent sheet waiting for an answer, before the first send to a brain off the device.
    /// In memory only: the answer is what the vault keeps.
    private(set) var consentRequest: ConsentRequest?

    /// Where a send that needs consent started, so only that screen shows the sheet.
    enum ConsentOrigin { case ask, capture }

    struct ConsentRequest: Identifiable {
        let id = UUID()
        let summary: ConsentSummary
        let origin: ConsentOrigin
        fileprivate let answer: CheckedContinuation<Bool, Never>
    }

    enum ConsentError: LocalizedError, Equatable {
        case declined(String)
        /// A skill can't show the sheet, so it waits until you've agreed from Ask.
        case needed(String)

        var errorDescription: String? {
            switch self {
            case .declined(let recipient): "Not sent. Nothing went to \(recipient)."
            case .needed(let brain): "Not sent. Ask \(brain) something in Ask first, to see what it gets and agree."
            }
        }
    }

    private var key: Data?
    private let store = VaultStore()
    private let keyVault = KeyVault()
    /// Where keys were kept before they moved into the vault. Read once on unlock, then emptied.
    private let oldKeychainKeys = APIKeyStore()
    let sources = DeviceSources()
    let photos = PhotoLibrarySource()
    let isUITest: Bool

    init() {
        #if DEBUG
        isUITest = ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode")
        if isUITest {
            // UI tests run in the simulator with no passcode: use a throwaway key and never touch disk.
            key = VaultCrypto.newKey()
            state = .unlocked
        }
        #else
        isUITest = false
        #endif
        #if os(macOS)
        // A Mac's app doesn't go to the background when the lid shuts or the screen locks, so
        // watch for those: the vault and the connector close with the Mac.
        Task { [weak self] in await MacLock.watch { self?.lock() } }
        #endif
    }

    var clashes: [Clash] { ClashDetector.clashes(in: events) }

    /// True when the user chose a briefing but iOS notifications are off for Inglenook.
    private(set) var notificationsDenied = false

    // MARK: Lock

    func unlock() async {
        guard state != .unlocking else { return }
        state = .unlocking
        do {
            let key = try await keyVault.unlock(reason: "Unlock Inglenook")
            vault = try store.load(key: key)
            self.key = key
            state = .unlocked
            moveKeysIntoVault()
            logUnloggedHandovers()
            syncConnector()
            await refresh()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Called when the app goes to the background: the key and all decrypted data leave memory.
    func lock() {
        guard !isUITest, state == .unlocked else { return }
        persist()
        // An answer isn't read out once Inglenook is locked.
        AnswerSpeaker.shared.stop()
        key = nil
        vault = .fresh
        events = []
        reminders = []
        pending = []
        answerConsent(false)
        outbound = nil
        finishOutbound()
        undone = []
        newConversation()
        state = .locked
        syncConnector()
    }

    // MARK: Vault

    func update(_ change: (inout Vault) -> Void) {
        change(&vault)
        persist()
        syncConnector()
    }

    // MARK: Brain keys

    /// The key for a brain on your own account. In the vault, so only readable while unlocked.
    func brainKey(for kind: BrainKind) -> String? { vault.brainKey(for: kind) }

    func setBrainKey(_ key: String?, for kind: BrainKind) {
        update { $0.setBrainKey(key, for: kind) }
    }

    /// Keys used to sit in the Keychain, readable whenever the device was unlocked. Each is
    /// moved into the vault on the first unlock after the update, and deleted from the Keychain
    /// only once the vault holding it is saved.
    private func moveKeysIntoVault() {
        guard let key, !isUITest else { return }
        var moved = false
        for kind in BrainKind.allCases where kind.needsAPIKey {
            guard let old = oldKeychainKeys.key(for: kind.rawValue) else { continue }
            if vault.brainKey(for: kind) == nil { vault.setBrainKey(old, for: kind) }
            moved = true
        }
        guard moved else { return }
        do {
            try store.save(vault, key: key)
            oldKeychainKeys.deleteAll()
        } catch {
            // Left in the Keychain; the next unlock tries again.
        }
    }

    private func persist() {
        guard let key, !isUITest else { return }
        do {
            try store.save(vault, key: key)
        } catch {
            // A failed save keeps the in-memory copy; the next change tries again.
            print("Inglenook: vault save failed: \(error)")
        }
    }

    func setGrant(_ grant: Grant, for id: ConnectorID) async {
        var grant = grant
        if grant.access > .off, [.calendar, .reminders].contains(id) {
            let allowed = await sources.requestAccess(for: id)
            if !allowed { grant = .off }
        }
        if grant.access > .off, id == .photos, !(await photos.requestAccess()) { grant = .off }
        update { $0.policy.set(grant, for: id) }
        await refresh()
    }

    func eraseEverything() {
        try? store.erase()
        oldKeychainKeys.deleteAll()
        vault = .fresh
        events = []
        reminders = []
        // Nothing from before the erase is left in memory either.
        pending = []
        outbound = nil
        finishOutbound()
        undone = []
        unloggedHandovers = []
        newConversation()
        persist()
        Task { await syncBriefing() }
    }

    // MARK: Adding by hand, with no brain

    /// False on a phone that can't run Apple's model while that is still the chosen brain.
    var brainAvailable: Bool {
        vault.brain.kind != .onDevice || OnDeviceBrain.isAvailable
    }

    var canWriteCalendar: Bool { vault.policy.allows(.write, on: .calendar) }

    /// The user's own entry from the form: a new event, or a change to the one with `id`.
    /// It still needs Calendars set to read and write.
    func addEvent(_ draft: EventDraft, calendarID: String?, id: String? = nil) throws -> String {
        guard canWriteCalendar else { throw DeviceSourceError.readOnly }
        let message = try sources.saveEvent(draft, calendarID: calendarID, id: id)
        Task { await refresh() }
        return message
    }

    /// Whether an event's row may offer Edit and Delete: Calendars set to read and write, and a
    /// calendar that can be changed (not a subscribed, birthday or read-only one).
    func canChange(_ event: FamilyEvent) -> Bool {
        canWriteCalendar && sources.writableEventCalendarIDs().contains(event.calendarID)
    }

    /// Delete from an event's row. The person's own tap in the confirmation is the confirm that
    /// `calendar.delete` always needs (rule 4); the grant is still checked, as Tidy does.
    func deleteEvent(_ event: FamilyEvent) async -> String {
        let action = ProposedAction(tool: "calendar.delete", arguments: ["eventID": event.id])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { return reason }
        do {
            let message = try await perform(action).message
            await refresh()
            return message
        } catch {
            return error.localizedDescription
        }
    }

    /// A blank draft starting at the next full hour.
    func blankDraft() -> EventDraft {
        let start = QuickEntry.nextHour(after: Date(), calendar: .current)
        return EventDraft(title: "", start: start, end: start.addingTimeInterval(3600))
    }

    // MARK: Capture: dates from a letter, screenshot or text you hand over

    var captureOn: Bool { vault.policy.allows(.read, on: .capture) }

    /// Reads dates out of captured text. Nothing is kept: the drafts live in the sheet (rule 6).
    func captureDrafts(from text: String) -> [CaptureDraft] {
        CaptureReader.read(text, people: vault.people, now: Date(), calendar: .current, detect: CaptureDetector.dates)
    }

    /// Your Add tap on the Capture sheet is the confirm a capture always needs (rule 4).
    /// The grant is checked here, as `confirm` does for anything waiting.
    func addCaptured(_ draft: CaptureDraft) async -> (message: String, added: Bool) {
        let action = draft.action
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .capture) {
            return (reason, false)
        }
        do { return (try await perform(action).message, true) } catch { return (error.localizedDescription, false) }
    }

    /// True when Apple's model is the chosen brain and ready, so it reads each capture too.
    var captureReadsOnDevice: Bool { vault.brain.kind == .onDevice && OnDeviceBrain.isAvailable }

    /// Apple's model reads the capture on this device. Its drafts are checked by plain code and,
    /// like every capture draft, each waits for your Add tap (rule 4). Nothing leaves the device.
    func captureDraftsOnDevice(from text: String) async throws -> [CaptureDraft] {
        let now = Date(), people = vault.people
        let fitted = CaptureBrain.onDeviceText(text, characterLimit: CaptureOnDevice.characterLimit, now: now,
                                               calendar: .current, detect: CaptureDetector.dates)
        let found = try await CaptureOnDevice.found(in: fitted, people: people, now: now)
        return CaptureBrain.drafts(from: found, people: people, now: now, calendar: .current,
                                   readBy: "Apple's model on this device")
    }

    /// Exactly what the chosen cloud brain would get for this capture, or why it gets nothing.
    func captureShare(for text: String) -> Result<CaptureBrain.Share, CaptureBrain.Refusal> {
        do {
            return .success(try CaptureBrain.share(text, policy: vault.policy, brain: vault.brain.kind, people: vault.people,
                                                   now: Date(), calendar: .current, detect: CaptureDetector.dates))
        } catch {
            return .failure(error)
        }
    }

    /// Sends what the Ask sheet showed, after your Send tap. It is worked out again first, so a
    /// setting changed while the sheet was open can't send more than you saw. The Sent log gets
    /// the host and the sources, never the text.
    func askCloud(aboutCapture text: String, shown: CaptureBrain.Share) async throws -> [CaptureDraft] {
        let share = try captureShare(for: text).get()
        guard share == shown else { throw CaptureBrain.Refusal.changed }
        try await requireConsent(from: .capture)
        let now = Date(), settings = vault.brain
        let reply: String
        let record: EgressRecord
        if settings.kind == .privateCloud {
            guard PrivateCloudBrain.isAvailable else { throw BrainError.unreadableResponse(PrivateCloudBrain.unavailableReason) }
            let system = CaptureBrain.system(people: share.people, now: now, timeZone: .current)
            let user = CaptureBrain.user(share.text)
            try checkConsentStillCovers()
            reply = try await PrivateCloudBrain.respond(system: system, user: user)
            record = EgressRecord(host: BrainKind.privateCloudDestination, purpose: "Capture", sources: share.sources,
                                  bytesSent: (system + user).utf8.count)
        } else {
            let request = try CaptureBrain.request(share, settings: settings, apiKey: vault.brainKey(for: settings.kind),
                                                   now: now, timeZone: .current)
            try checkConsentStillCovers()
            let sent = try await GuardedHTTP.send(request, networkGuard: vault.networkGuard)
            reply = try BrainRequest.text(from: sent.data, kind: settings.kind)
            record = EgressRecord(host: sent.host, purpose: "Capture", sources: share.sources, bytesSent: sent.bytesSent)
        }
        if state == .unlocked {
            update { $0.record(record) }
        } else {
            unloggedHandovers.append(record)
        }
        return CaptureBrain.parse(reply, people: vault.people, now: now, calendar: .current, readBy: settings.kind.name)
    }

    // MARK: Reminders and chores by hand, with no brain

    var remindersOn: Bool { vault.policy.allows(.read, on: .reminders) }
    var canWriteReminders: Bool { vault.policy.allows(.write, on: .reminders) }

    func toDoBoard(for person: String? = nil) -> ToDoBoard {
        ToDoBoardBuilder.build(now: Date(), reminders: reminders, person: person, calendar: .current)
    }

    /// The user's own entry from the form: a new reminder, or a change to the one with `id`.
    /// It still needs Reminders set to read and write.
    func saveReminder(_ draft: ReminderDraft, listID: String?, id: String? = nil) throws -> String {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        let message = try sources.saveReminder(draft, listID: listID, id: id)
        Task { await refreshReminders() }
        return message
    }

    func setReminder(_ reminder: FamilyReminder, done: Bool) throws {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        try sources.setReminder(id: reminder.id, done: done)
        Task { await refreshReminders() }
    }

    func deleteReminder(_ reminder: FamilyReminder) throws {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        try sources.deleteReminder(id: reminder.id)
        Task { await refreshReminders() }
    }

    func refreshReminders() async {
        await loadReminders()
        await syncNudges()
    }

    private func loadReminders() async {
        guard state == .unlocked, remindersOn else {
            reminders = []
            return
        }
        reminders = await sources.reminders(personTags: vault.personTags)
    }

    // MARK: Briefing: the morning notification, the widget and Siri

    var briefingPreview: Briefing? {
        BriefingBuilder.build(for: Date(), events: events, level: vault.briefing.level, calendar: .current)
    }

    func setBriefing(level: BriefingLevel, hour: Int, minute: Int) async {
        if level != .off, !isUITest {
            // Without notification permission the widget and Siri still work.
            notificationsDenied = !(await BriefingScheduler.requestPermission())
        } else {
            notificationsDenied = false
        }
        update { $0.briefing = BriefingSettings(level: level, hour: hour, minute: minute) }
        await syncBriefing()
    }

    /// Brings everything outside the lock in line with the vault: the small settings file,
    /// the widget, and the next 7 mornings' notifications. With the briefing off, all three are cleared.
    private func syncBriefing() async {
        guard state == .unlocked, !isUITest else { return }
        absorbBackgroundNudges()
        let outside = vault.lockScreenSettings
        LockScreenStore.save(outside)
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        await BriefingScheduler.reschedule(
            level: outside.level, hour: outside.hour, minute: outside.minute, events: events)
        await syncNudges()
    }

    // MARK: Nudges: a new clash, chores overdue, a birthday with nothing planned

    func setNudge(_ kind: NudgeKind, on: Bool) async {
        if on, vault.briefing.level != .off, !isUITest {
            notificationsDenied = !(await BriefingScheduler.requestPermission())
        }
        update { $0.nudges.set(kind, on) }
        await syncNudges()
    }

    /// Works out the nudges from what was just read and hands them to iOS. Runs only while
    /// unlocked, since the vault holds the switches and what was already sent. At the level
    /// outside the lock: with the briefing off, or Calendars off, no nudge is sent.
    private func syncNudges() async {
        guard state == .unlocked, !isUITest else { return }
        absorbBackgroundNudges()
        let now = Date()
        let plan = NudgeBuilder.plan(
            now: now, settings: vault.nudges,
            briefing: BriefingSettings(level: vault.lockScreenSettings.level, hour: vault.briefing.hour, minute: vault.briefing.minute),
            events: events, reminders: remindersOn ? reminders : [],
            birthdayCalendarIDs: sources.birthdayCalendarIDs(),
            history: vault.nudgeHistory, calendar: .current)
        let added = await NudgeScheduler.reschedule(plan.nudges, now: now)
        var history = plan.history
        // A nudge iOS didn't take, such as with notifications off, isn't remembered as sent.
        history.scheduled = history.scheduled.filter { $0.value <= now || added.contains($0.key) }
        guard state == .unlocked else { return }
        if history != vault.nudgeHistory { update { $0.nudgeHistory = history } }
        // The clashes now known go outside the vault too, so the background check doesn't repeat them.
        let outside = vault.lockScreenSettings
        if outside != LockScreenStore.load() { LockScreenStore.save(outside) }
    }

    /// Takes in the nudges the background check scheduled while Inglenook was locked, before the
    /// small file outside the vault is written again, so none is sent twice.
    private func absorbBackgroundNudges() {
        let merged = vault.nudgeHistory.absorbing(LockScreenStore.load().clashNudges)
        if merged != vault.nudgeHistory { update { $0.nudgeHistory = merged } }
    }

    // MARK: Data

    func refresh() async {
        guard state == .unlocked else { return }
        if vault.policy.grant(for: .calendar).access >= .read {
            let start = Calendar.current.startOfDay(for: Date())
            let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start
            events = sources.events(from: start, to: end, personTags: vault.personTags)
        } else {
            events = []
        }
        await loadReminders()
        await syncBriefing()
        await syncCheckIns()
        await runDueSkills()
    }

    /// Open reminders for the board, or none if Reminders is off.
    func openReminderItems() async -> [ContextItem] {
        guard state == .unlocked, vault.policy.grant(for: .reminders).access >= .read else { return [] }
        return await sources.openReminders(personTags: vault.personTags)
    }

    private func context() async -> [ContextItem] {
        var items: [ContextItem] = []
        if vault.policy.grant(for: .calendar).access >= .read {
            // A calendar the user marked as shared outside the family holds other people's words.
            items += events.map { event in
                var event = event
                if vault.sharedWithOthers.contains(event.calendarID) { event.fromOthers = true }
                return event.contextItem()
            }
        }
        if vault.policy.grant(for: .reminders).access >= .read {
            items += await sources.openReminders(personTags: vault.personTags, sharedWithOthers: vault.sharedWithOthers)
        }
        if vault.policy.grant(for: .memory).access >= .read {
            items += vault.memory.map(\.contextItem)
        }
        return items
    }

    // MARK: Brain

    /// One turn of the conversation in Ask: the earlier turns go with the question, if the brain
    /// and access haven't changed since they were said.
    /// - Parameters:
    ///   - spoken: you said it rather than typed it, so the answer is read out whatever the switch says.
    ///   - handedOver: the words came from Siri or a Shortcut, not from typing or speaking in Ask.
    ///     A Shortcut can pass any text, so every change that turn proposes waits for a tap,
    ///     whatever the approval choices say (rules 4 and 10).
    func say(_ question: String, spoken: Bool = false, handedOver: Bool = false) async {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let exchange = Exchange(question: text)
        exchanges.append(exchange)
        let brain = vault.brain.kind, policy = vault.policy
        // The rest of this conversation waits too: the brain's reply to it goes back as history.
        if handedOver { threadSawOthers = true }
        do {
            let result = try await ask(text, history: conversation.history(brain: brain, policy: policy),
                                       consentFrom: .ask, mustConfirm: handedOver)
            // Locked or started afresh while waiting: the thread is gone, so the answer is dropped too.
            guard state == .unlocked, let index = exchanges.firstIndex(where: { $0.id == exchange.id }) else { return }
            exchanges[index].result = result
            conversation.record(question: text, reply: result.reply, brain: brain, policy: policy)
            // An empty reply is spoken as "No answer.", so a hands-free conversation still hears it end and listens again.
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(result.reply.isEmpty ? "No answer." : result.reply, voice: vault.voice.identifier) }
        } catch {
            guard let index = exchanges.firstIndex(where: { $0.id == exchange.id }) else { return }
            exchanges[index].error = error.localizedDescription
            if spoken { AnswerSpeaker.shared.speak("That didn't work. \(error.localizedDescription)", voice: vault.voice.identifier) }
        }
    }

    /// True when the brain is Claude, ChatGPT or Gemini and its key is saved.
    var hasBrainOnYourKey: Bool {
        vault.brain.kind.usesYourKey && vault.brainKey(for: vault.brain.kind) != nil
    }

    func newConversation() {
        conversation.clear()
        exchanges = []
        threadSawOthers = false
    }

    /// True once a turn of this conversation was answered from something another person wrote,
    /// such as an invitation. The brain's own replies go back to it as history, so later turns
    /// are treated the same way until the conversation starts afresh.
    @ObservationIgnored private var threadSawOthers = false

    /// - Parameter consentFrom: the screen that may show the consent sheet. Nil for a skill,
    ///   which then fails until you've agreed from Ask.
    /// - Parameter mustConfirm: every action this turn proposes waits for a tap.
    func ask(_ question: String, fromSkill skill: Skill? = nil, history: [ConversationTurn] = [],
             consentFrom origin: ConsentOrigin? = nil, mustConfirm: Bool = false) async throws -> AskResult {
        try await requireConsent(from: origin)
        let all = await context()
        var visible = ContextGate.filter(all, policy: vault.policy, brain: vault.brain.kind)
        // Apple's on-device model has a small context window, so it gets the nearest items first.
        // How many depends on the phone: see OnDeviceBudget.
        if vault.brain.kind == .onDevice { visible = Array(visible.prefix(OnDeviceBrain.contextItemLimit)) }
        if vault.brain.kind == .privateCloud { visible = Array(visible.prefix(await PrivateCloudBrain.contextItemLimit())) }

        let guided = vault.brain.kind.runsOnAppleModels
        let system = PromptBuilder.system(policy: vault.policy, people: vault.people, now: Date(), timeZone: .current,
                                          guided: guided)
        // Apple's models take one prompt, so they get the earlier turns written into it.
        let user = PromptBuilder.user(question: question, context: visible,
                                      history: vault.brain.kind.runsOnAppleModels ? history : [])

        var result = AskResult(reply: "")
        let reply: BrainReply
        if vault.brain.kind == .onDevice {
            guard OnDeviceBrain.isAvailable else { throw BrainError.unreadableResponse(OnDeviceBrain.unavailableReason) }
            reply = try await OnDeviceBrain.reply(system: system, user: user)
        } else if vault.brain.kind == .privateCloud {
            guard PrivateCloudBrain.isAvailable else { throw BrainError.unreadableResponse(PrivateCloudBrain.unavailableReason) }
            try checkConsentStillCovers()
            reply = try await PrivateCloudBrain.reply(system: system, user: user)
            // Logged after Apple answers, like an HTTP send that succeeded. No contents, only the sources.
            let purpose = skill.map { "Skill: " + $0.draft.name } ?? "Question"
            let record = EgressRecord(host: BrainKind.privateCloudDestination, purpose: purpose,
                                      sources: ContextGate.sources(of: visible), bytesSent: (system + user).utf8.count)
            update { $0.record(record) }
            result.sentTo = BrainKind.privateCloudDestination
        } else {
            let request = try BrainRequest.make(
                settings: vault.brain, apiKey: vault.brainKey(for: vault.brain.kind), system: system, user: user,
                history: history)
            try checkConsentStillCovers()
            let sent = try await GuardedHTTP.send(request, networkGuard: vault.networkGuard)
            let purpose = skill.map { "Skill: " + $0.draft.name } ?? "Question"
            let record = EgressRecord(
                host: sent.host, purpose: purpose, sources: ContextGate.sources(of: visible), bytesSent: sent.bytesSent)
            update { $0.record(record) }
            result.sentTo = sent.host
            reply = BrainReply.parse(try BrainRequest.text(from: sent.data, kind: vault.brain.kind))
        }

        result.reply = reply.reply
        result.mentions = reply.mentioned(in: visible)

        // Anything from a brain that was shown an email or another person's words waits for a tap.
        if skill == nil {
            if history.isEmpty && !mustConfirm { threadSawOthers = false }
            if visible.contains(where: \.fromOthers) { threadSawOthers = true }
        }
        // Only the arguments each action declares: a brain is told those and no others.
        let tagged = MailRule.actions(in: reply, shown: visible,
                                      earlierTurnsSawOthers: mustConfirm || (skill == nil && threadSawOthers))
            .map(\.keepingDeclaredArguments)
        let reminderTitles = visible.filter { $0.source == .reminders }.map(\.title)
        var actions = RepeatedProposals.dropping(tagged, events: events, reminderTitles: reminderTitles, calendar: .current)
        if let skill {
            // A skill may only use the actions it was approved with, and its writes always wait for you.
            actions = actions.filter { skill.draft.tools.contains($0.tool) }
        }
        let proposer: Proposer = skill != nil ? .skill : (vault.brain.kind == .onDevice ? .onDeviceBrain : .cloudBrain)
        for action in actions {
            switch ActionValidator.decide(action, policy: vault.policy, from: proposer) {
            case .run where skill == nil:
                do { result.done.append(try await perform(action).message) } catch { result.refused.append(error.localizedDescription) }
            case .runAndTell:
                do {
                    let outcome = try await perform(action)
                    let record = ActionRecord(tool: action.tool, by: vault.brain.kind.name)
                    update { $0.record(record) }
                    result.doneForYou.append(DoneForYou(summary: outcome.message, undo: outcome.undo, record: record.id))
                } catch {
                    result.refused.append(error.localizedDescription)
                }
            case .run, .needsConfirmation:
                switch summary(for: action, askedBy: skill == nil ? "The brain" : "The skill") {
                case .success(let summary):
                    let waiting = PendingAction(action: action, summary: summary,
                                                from: skill.map { "Skill: " + $0.draft.name }, proposer: proposer)
                    pending.append(waiting)
                    result.proposed.append(waiting.id)
                case .failure(let refusal):
                    result.refused.append(refusal.reason)
                }
            case .denied(let reason):
                result.refused.append(reason)
            }
        }

        let before = vault.skills.count
        update { SkillBook.propose(reply.skills, into: &$0.skills) }
        result.proposedSkills = vault.skills.count - before
        return result
    }

    // MARK: Consent before the first send off the device

    /// Waits for the consent sheet when the chosen brain hasn't been agreed to, or would now see
    /// more than was agreed. Throws if you decline, or if nothing can show the sheet.
    private func requireConsent(from origin: ConsentOrigin?) async throws {
        guard vault.needsCloudConsent,
              let summary = ConsentBook.summary(policy: vault.policy, settings: vault.brain) else { return }
        guard let origin else { throw ConsentError.needed(summary.brain.name) }
        answerConsent(false)
        let agreed = await withCheckedContinuation { answer in
            consentRequest = ConsentRequest(summary: summary, origin: origin, answer: answer)
        }
        // Locked, or a setting changed while the sheet was open: what you agreed to isn't what would go.
        guard agreed, state == .unlocked,
              ConsentBook.summary(policy: vault.policy, settings: vault.brain) == summary else {
            throw ConsentError.declined(summary.recipient)
        }
        update { $0.agree(to: summary) }
    }

    /// Checked again just before anything goes: a setting changed while the context was gathered
    /// mustn't send more than you agreed to.
    private func checkConsentStillCovers() throws {
        guard vault.needsCloudConsent else { return }
        throw ConsentError.declined(ConsentBook.summary(policy: vault.policy, settings: vault.brain)?.recipient ?? vault.brain.kind.name)
    }

    /// Your answer on the consent sheet. Closing the sheet any other way counts as No.
    func answerConsent(_ agreed: Bool) {
        guard let request = consentRequest else { return }
        consentRequest = nil
        request.answer.resume(returning: agreed)
    }

    func withdrawConsent(for brain: BrainKind) {
        update { $0.withdrawConsent(for: brain) }
    }

    // MARK: Continue in Claude (roadmap 2.8)

    /// The latest question and the conversation, cut to what a cloud brain may see, for the user to
    /// share into the Claude app. Nil before the first question.
    func handover() async -> Handover? {
        guard state == .unlocked, let question = exchanges.last(where: { !$0.pasted })?.question else { return nil }
        return Handover.make(question: question, conversation: conversation, context: await context(), policy: vault.policy)
    }

    /// Called once the share sheet says it shared. The Sent log gets where it went and the sources, no contents.
    /// If Inglenook locked while the share sheet was open, the line waits in memory until the next unlock.
    func recordHandover(_ handover: Handover, to destination: String) {
        let record = EgressRecord(host: destination, purpose: "Continue in Claude", sources: handover.sources,
                                  bytesSent: handover.text.utf8.count)
        guard state == .unlocked else {
            unloggedHandovers.append(record)
            return
        }
        update { $0.record(record) }
    }

    /// Sent log lines for hand-overs and capture sends that finished while Inglenook was locked. No contents.
    @ObservationIgnored private var unloggedHandovers: [EgressRecord] = []

    private func logUnloggedHandovers() {
        guard state == .unlocked, !unloggedHandovers.isEmpty else { return }
        let records = unloggedHandovers
        unloggedHandovers = []
        update { vault in records.forEach { vault.record($0) } }
    }

    /// Who a pasted change is about, checked against what Inglenook has read. A pasted answer can say
    /// anything, so a change to an event or reminder Inglenook can't find is refused, and a Confirm
    /// always shows the title. Photos are only cleared up from Clean up.
    private func pastedSummary(_ action: ProposedAction) -> Result<String, PastedRefusal> {
        switch action.tool {
        case "photos.delete", "photos.find":
            return .failure(PastedRefusal("Photos can't be changed from a pasted answer. Use Settings, Photos, Clean up"))
        default:
            return summary(for: action, askedBy: "Claude's answer")
        }
    }

    /// The words on a card under "Waiting for you". A change to something that already exists
    /// names it, read live: the Confirm tap is what rule 4 rests on, and "Delete an event" says
    /// nothing about which. A proposal naming something Inglenook can't find is refused, whoever
    /// made it: a brain, a skill, a pasted answer or an AI app on the Mac.
    private func summary(for action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        let a = action.arguments
        func named(_ verb: String, _ ids: [String], _ one: String, _ many: String,
                   _ title: (String) -> String?) -> Result<String, PastedRefusal> {
            let titles = ids.compactMap(title)
            guard !ids.isEmpty, titles.count == ids.count else {
                return .failure(PastedRefusal("\(who) named \(ids.count == 1 ? "\(Self.article(one)) \(one)" : many) Inglenook can't find"))
            }
            return .success(ProposalSentence.naming(verb, titles, singular: one, plural: many))
        }
        switch action.tool {
        case "calendar.delete":
            return named("Delete", [a["eventID"] ?? ""], "event", "events") { id in
                self.events.first { $0.id == id }?.title ?? self.sources.eventTitle(id: id)
            }
        case "reminders.complete":
            return named("Tick off", [a["reminderID"] ?? ""], "reminder", "reminders") { id in
                self.reminders.first { $0.id == id }?.title ?? self.sources.reminderTitle(id: id)
            }
        case "calendar.deleteMany":
            return named("Delete", TidyRules.ids(a["eventIDs"]), "event", "events") { self.sources.eventTitle(id: $0) }
        case "reminders.deleteMany":
            return named("Delete", TidyRules.ids(a["reminderIDs"]), "reminder", "reminders") { self.sources.reminderTitle(id: $0) }
        case "calendar.deleteCalendars":
            return named("Delete", TidyRules.ids(a["calendarIDs"]), "calendar", "calendars") {
                self.sources.collectionTitle(id: $0, list: false)
            }
        case "reminders.deleteLists":
            return named("Delete", TidyRules.ids(a["listIDs"]), "list", "lists") {
                self.sources.collectionTitle(id: $0, list: true)
            }
        default:
            return .success(sentence(for: action))
        }
    }

    private static func article(_ noun: String) -> String { noun.hasPrefix("e") ? "an" : "a" }

    struct PastedRefusal: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    /// Claude's answer, pasted by the user. It becomes a turn in the thread, read by plain code, and
    /// every change it proposes waits under "Waiting for you" (`Proposer.pastedAnswer`).
    /// It is not added to the conversation the brain sees.
    func addPastedAnswer(_ text: String) {
        let answer = PastedAnswer.parse(text)
        guard !answer.reply.isEmpty || !answer.actions.isEmpty else { return }
        var result = AskResult(reply: answer.reply)
        for action in answer.actions.map(\.keepingDeclaredArguments) {
            if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .pastedAnswer) {
                result.refused.append(reason)
                continue
            }
            switch pastedSummary(action) {
            case .success(let summary):
                pending.append(PendingAction(action: action, summary: summary,
                                             from: "Claude's answer you pasted", proposer: .pastedAnswer))
            case .failure(let refusal):
                result.refused.append(refusal.reason)
            }
        }
        exchanges.append(Exchange(question: "Pasted from the Claude app", result: result, pasted: true))
    }

    /// Runs a confirmed action. Says what happened, and whether it was refused or failed, so Today
    /// can give the warning haptic instead of the success one.
    func confirm(_ item: PendingAction) async -> (message: String, refused: Bool) {
        pending.removeAll { $0.id == item.id }
        // Check again: the grant may have changed since the brain asked.
        if case .denied(let reason) = ActionValidator.decide(item.action, policy: vault.policy, from: item.proposer) {
            return (reason, true)
        }
        do { return (try await perform(item.action).message, false) } catch { return (error.localizedDescription, true) }
    }

    /// The Clean up screen's button. It is the person's own tap, so it counts as the confirm that
    /// `photos.delete` always needs; the grant is still checked, and Photos then asks as well.
    func movePhotosToRecentlyDeleted(_ ids: [String]) async -> String {
        let action = ProposedAction(tool: "photos.delete", arguments: ["photoIDs": ids.joined(separator: ",")])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { return reason }
        do { return try await perform(action).message } catch { return error.localizedDescription }
    }

    /// The Tidy screen's buttons. The person's own tap is the confirm these deletes always need; the
    /// grant is still checked, and EventKit then saves each batch with one commit.
    func tidy(_ tool: String, ids: [String]) async -> String {
        let key = ToolDescriptor.descriptor(tool)?.arguments.keys.first ?? "ids"
        let action = ProposedAction(tool: tool, arguments: [key: ids.joined(separator: ",")])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { return reason }
        do { return try await perform(action).message } catch { return error.localizedDescription }
    }

    func skip(_ item: PendingAction) {
        pending.removeAll { $0.id == item.id }
    }

    /// Undoes a change made without asking, within `undoWindow`. Returns what happened.
    func undo(_ item: DoneForYou) async -> String {
        guard !undone.contains(item.id) else { return "Already undone." }
        guard Date().timeIntervalSince(item.date) <= Self.undoWindow, let step = item.undo else {
            return "This can no longer be undone here. Change it in the app it's in."
        }
        do {
            switch step {
            case .removeEvent(let id): try sources.removeEvent(id: id)
            case .removeReminder(let id): try sources.deleteReminder(id: id)
            case .reopenReminder(let id): try sources.setReminder(id: id, done: false)
            case .forgetMemory(let id): update { $0.memory.removeAll { $0.id == id } }
            }
        } catch {
            return error.localizedDescription
        }
        undone.insert(item.id)
        update { $0.markUndone(item.record) }
        Task { await refresh() }
        return "Undone."
    }

    func canUndo(_ item: DoneForYou, at now: Date = Date()) -> Bool {
        item.undo != nil && !undone.contains(item.id) && now.timeIntervalSince(item.date) <= Self.undoWindow
    }

    func clearActionLog() { update { $0.clearActionLog() } }

    private func perform(_ action: ProposedAction) async throws -> (message: String, undo: UndoStep?) {
        let message: String
        var undo: UndoStep?
        switch action.tool {
        case "calendar.create":
            let made = try sources.createEvent(action.arguments, personTags: vault.personTags)
            message = made.message
            undo = made.id.map { .removeEvent(id: $0) }
        case "calendar.delete": message = try sources.deleteEvent(action.arguments)
        case "reminders.create":
            let made = try sources.createReminder(action.arguments)
            message = made.message
            undo = .removeReminder(id: made.id)
        case "reminders.complete":
            message = try sources.completeReminder(action.arguments)
            undo = action.arguments["reminderID"].map { .reopenReminder(id: $0) }
        case "memory.save":
            let text = action.arguments["text"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { throw DeviceSourceError.badArgument("fact") }
            // A fact is a sentence. A brain can't fill the vault, or tuck a page of text into every later question.
            guard text.count <= MemoryItem.maxBrainTextLength else {
                throw DeviceSourceError.invalid("That's too long to remember as one fact. Keep it to a sentence or two.")
            }
            guard vault.memory.filter({ $0.origin == .brain }).count < MemoryItem.maxBrainItems else {
                throw DeviceSourceError.invalid("Memory is full. Delete some facts in Settings, Memory, first.")
            }
            let item = MemoryItem(text: text, origin: .brain)
            update { $0.memory.append(item) }
            message = "Remembered: \(text)"
            undo = .forgetMemory(id: item.id)
        case "photos.find": message = try await photos.find(action.arguments)
        case "photos.delete": message = try await photos.delete(ids: Self.photoIDs(action.arguments))
        case "calendar.deleteMany": message = try await sources.deleteEvents(TidyRules.ids(action.arguments["eventIDs"]))
        case "reminders.deleteMany": message = try await sources.deleteReminders(TidyRules.ids(action.arguments["reminderIDs"]))
        case "calendar.deleteCalendars":
            message = try await sources.removeCalendars(TidyRules.ids(action.arguments["calendarIDs"]), lists: false)
        case "reminders.deleteLists":
            message = try await sources.removeCalendars(TidyRules.ids(action.arguments["listIDs"]), lists: true)
        case OutgoingMessage.tool, OutgoingEmail.tool, InviteFile.tool, ShortcutLink.tool:
            message = try await handOff(action)
        default:
            throw DeviceSourceError.badArgument("action")
        }
        Task { await refresh() }
        return (message, undo)
    }

    // MARK: Acting for you: Messages, Mail, invites and Shortcuts (roadmap 2.7)

    /// Fills in iOS's own sheet, or opens Mail or Shortcuts. Only reached after Confirm, since every
    /// one of these always waits for a tap (rule 4). Inglenook sends nothing itself.
    private func handOff(_ action: ProposedAction) async throws -> String {
        switch action.tool {
        case OutgoingMessage.tool:
            guard let draft = OutgoingMessage(arguments: action.arguments) else { throw DeviceSourceError.badArgument("message") }
            guard SystemHandOff.canSendText else {
                throw DeviceSourceError.invalid("Messages isn't available here. Send it from an iPhone or iPad that can send messages.")
            }
            outbound = Outbound(kind: .message(draft))
            return draft.namesToPick.isEmpty
                ? "Check the message, then tap Send."
                : "Choose \(Recipients.list(draft.namesToPick)) in the message, then tap Send."
        case OutgoingEmail.tool:
            guard let draft = OutgoingEmail(arguments: action.arguments) else { throw DeviceSourceError.badArgument("email") }
            if SystemHandOff.canSendMail {
                outbound = Outbound(kind: .email(draft))
                return "Check the email, then tap Send."
            }
            guard let url = draft.mailtoURL, await SystemHandOff.open(url) else {
                throw DeviceSourceError.invalid("There's no mail app set up here to write the email.")
            }
            return "The email is in your mail app. It goes when you send it there."
        case InviteFile.tool:
            guard vault.policy.allows(.read, on: .calendar) else {
                throw DeviceSourceError.invalid("Calendars are off in Inglenook, so there's no event to share. Turn them on in Settings, Connections.")
            }
            guard let id = action.arguments["eventID"], let event = sources.event(id: id, personTags: vault.personTags) else {
                throw DeviceSourceError.notFound
            }
            finishOutbound()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            outboundFolder = folder
            let file = folder.appendingPathComponent(InviteFile.fileName(for: event))
            let text = InviteFile.ics(for: event, uid: UUID().uuidString + "@inglenook", now: Date())
            #if os(iOS)
            try Data(text.utf8).write(to: file, options: [.atomic, .completeFileProtection])
            #else
            try Data(text.utf8).write(to: file, options: .atomic)
            #endif
            outbound = Outbound(kind: .invite(file))
            return "Pick who gets the invite for \(event.title)."
        case ShortcutLink.tool:
            // The validator has checked the list already; the name is taken from the list, as the user typed it.
            guard let name = vault.policy.allowedShortcut(named: action.arguments["name"] ?? ""),
                  let url = ShortcutLink.url(name: name) else {
                throw DeviceSourceError.invalid("Shortcuts may only run the Shortcuts on your list in Settings")
            }
            guard await SystemHandOff.open(url) else {
                throw DeviceSourceError.invalid("Shortcuts couldn't be opened here.")
            }
            return "Opened \u{201C}\(name)\u{201D} in Shortcuts."
        default:
            throw DeviceSourceError.badArgument("action")
        }
    }

    /// Called when the sheet closes, and on lock: the invite file goes with it.
    func finishOutbound() {
        if let folder = outboundFolder { try? FileManager.default.removeItem(at: folder) }
        outboundFolder = nil
    }

    /// The sentence on a proposal. An invite names its event, read live from Calendars (rule 6).
    func sentence(for action: ProposedAction) -> String {
        var event: FamilyEvent?
        if action.tool == InviteFile.tool, vault.policy.allows(.read, on: .calendar), let id = action.arguments["eventID"] {
            event = events.first { $0.id == id } ?? sources.event(id: id, personTags: vault.personTags)
        }
        return OutboundSentence.describe(action, event: event) ?? Self.describe(action)
    }

    static func describe(_ action: ProposedAction) -> String {
        if let sentence = OutboundSentence.describe(action) { return sentence }
        let a = action.arguments
        switch action.tool {
        case "calendar.create":
            return "Add event: \(clean(a["title"])) at \(clean(a["start"]))" + (a["person"].map { " for \(clean($0))" } ?? "")
        case "calendar.delete": return "Delete an event"
        case "reminders.create": return "Add reminder: \(clean(a["title"]))"
        case "reminders.complete": return "Tick off a reminder"
        case "memory.save": return "Remember: \(a["text"] ?? "?")"
        case "photos.find": return "Find photos: \(a["query"] ?? "?")"
        case "photos.delete": return PhotoCleanupRules.moveLabel(photoIDs(a).count)
        case "calendar.deleteMany": return "Delete " + TidyRules.count(TidyRules.ids(a["eventIDs"]).count, "event", "events")
        case "reminders.deleteMany": return "Delete " + TidyRules.count(TidyRules.ids(a["reminderIDs"]).count, "reminder", "reminders")
        case "calendar.deleteCalendars": return "Delete " + TidyRules.count(TidyRules.ids(a["calendarIDs"]).count, "calendar", "calendars")
        case "reminders.deleteLists": return "Delete " + TidyRules.count(TidyRules.ids(a["listIDs"]).count, "list", "lists")
        default: return action.tool
        }
    }

    /// A value a brain or an AI app wrote, on one line and cut short, so it can't pass itself
    /// off as more of the card.
    private static func clean(_ value: String?) -> String {
        value.map(ProposalSentence.clean) ?? "?"
    }

    static func photoIDs(_ arguments: [String: String]) -> [String] {
        (arguments["photoIDs"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: Skills

    func setSkillStatus(_ id: Skill.ID, _ status: Skill.Status) {
        update { vault in
            guard let index = vault.skills.firstIndex(where: { $0.id == id }) else { return }
            if status == .approved && !SkillBook.problems(with: vault.skills[index].draft, policy: vault.policy).isEmpty { return }
            vault.skills[index].status = status
        }
    }

    func deleteSkill(_ id: Skill.ID) {
        update { $0.skills.removeAll { $0.id == id } }
    }

    func runNow(_ skill: Skill) async -> String {
        // Marked as run before asking, so a failing skill doesn't retry on every refresh.
        update { vault in
            if let index = vault.skills.firstIndex(where: { $0.id == skill.id }) { vault.skills[index].lastRun = Date() }
        }
        do {
            let result = try await ask(skill.draft.instruction, fromSkill: skill)
            return result.reply
        } catch {
            return error.localizedDescription
        }
    }

    /// Skills run when the app is open and their time has passed. Their actions wait in Today for you.
    private func runDueSkills() async {
        for skill in SkillBook.due(vault.skills, now: Date(), calendar: .current) {
            _ = await runNow(skill)
        }
    }

    // MARK: Connector for AI apps on this Mac

    /// Today's data for an AI app, built fresh for each request and never written to disk.
    /// Nil while Inglenook is locked.
    func connectorSnapshot(days: Int) async -> ConnectorSnapshot? {
        guard state == .unlocked else { return nil }
        let policy = vault.policy
        var snapshot = ConnectorSnapshot(enabled: vault.localConnectorEnabled, policy: policy)
        guard snapshot.enabled else { return snapshot }
        if policy.grant(for: .calendar).access >= .read {
            let start = Calendar.current.startOfDay(for: Date())
            let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
            snapshot.events = sources.events(from: start, to: end, personTags: vault.personTags)
        }
        if policy.grant(for: .reminders).access >= .read {
            snapshot.reminders = await sources.openReminders(personTags: vault.personTags)
        }
        if policy.grant(for: .memory).access >= .read {
            snapshot.memory = vault.memory
        }
        return snapshot
    }

    /// An AI app's proposal always waits for you, whatever the approval choices say (rule 8).
    func queueFromConnector(_ action: ProposedAction) -> String {
        let action = action.keepingDeclaredArguments
        // An AI app can't bury "Waiting for you" under proposals.
        guard pending.filter({ $0.proposer == .macApp }).count < Self.maxWaitingFromConnector else {
            return "Not queued: too many changes from AI apps are already waiting in Inglenook. Ask the family to confirm or skip them first."
        }
        switch summary(for: action, askedBy: "The AI app") {
        case .success(let summary):
            pending.append(PendingAction(action: action, summary: summary, from: "An AI app on this Mac", proposer: .macApp))
            return "Queued in Inglenook. The family will see it under Waiting for you and can confirm or skip it."
        case .failure(let refusal):
            return "Not queued: \(refusal.reason)."
        }
    }

    /// The most proposals from AI apps on the Mac that may wait at once.
    static let maxWaitingFromConnector = 20

    func recordConnector(tool: String, sources: [ConnectorID]) {
        guard !sources.isEmpty else { return }
        let record = EgressRecord(host: "AI app on this Mac", purpose: "Connector: \(tool)", sources: sources, bytesSent: 0)
        change { $0.record(record) }
    }

    /// Like update, without restarting the connector, for changes the connector itself makes.
    private func change(_ edit: (inout Vault) -> Void) {
        edit(&vault)
        persist()
    }

    #if os(macOS)
    @ObservationIgnored private var connectorServer: LineSocketServer?

    /// Inside the app's sandbox folder. inglenook-mcp looks here by default.
    static var connectorSocketPath: String { NSHomeDirectory() + "/hb.sock" }

    private(set) var connectorError: String?

    /// Listens only while Inglenook is unlocked and the user has switched the connector on.
    func syncConnector() {
        let wanted = state == .unlocked && vault.localConnectorEnabled && !isUITest
        if wanted, connectorServer == nil {
            let source = AppConnectorSource(model: self)
            let server = LineSocketServer(path: Self.connectorSocketPath) { line in
                await MCPHandler(source: source).handle(line)
            }
            do {
                try server.start()
                connectorServer = server
                connectorError = nil
            } catch {
                connectorError = "Couldn't start the connector: \(error)"
            }
        } else if !wanted, let server = connectorServer {
            server.stop()
            connectorServer = nil
        }
    }

    var connectorRunning: Bool { connectorServer?.isRunning ?? false }
    #else
    func syncConnector() {}
    #endif
}

#if os(macOS)
/// Locks Inglenook when the Mac sleeps, its screen sleeps or locks, or another user switches in.
enum MacLock {
    @MainActor
    static func watch(_ lock: @escaping @MainActor () -> Void) async {
        let workspace = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification]
        await withTaskGroup(of: Void.self) { group in
            for name in names {
                group.addTask {
                    for await _ in workspace.notifications(named: name).map({ _ in () }) { await lock() }
                }
            }
            // The lock screen itself, which the workspace doesn't report.
            group.addTask {
                let locked = Notification.Name("com.apple.screenIsLocked")
                for await _ in DistributedNotificationCenter.default().notifications(named: locked).map({ _ in () }) {
                    await lock()
                }
            }
        }
    }
}

/// Connects the MCP handler to the app. AppModel is main-actor isolated, so each call hops there.
struct AppConnectorSource: ConnectorSource {
    let model: AppModel

    func snapshot(days: Int) async -> ConnectorSnapshot? { await model.connectorSnapshot(days: days) }
    func queue(_ action: ProposedAction) async -> String { await model.queueFromConnector(action) }
    func record(tool: String, sources: [ConnectorID]) async { await model.recordConnector(tool: tool, sources: sources) }
}
#endif
