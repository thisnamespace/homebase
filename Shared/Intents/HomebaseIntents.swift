import AppIntents
import Foundation
import HomebaseCore
import Observation

/// Holds what Siri heard until Homebase is unlocked. In memory only: never written to disk.
@MainActor
@Observable
final class IntentInbox {
    static let shared = IntentInbox()
    var pendingPhrase: String?
    /// From "Add a chore in Homebase": a title for the reminder form, which you check and save.
    var pendingChore: String?
    /// From "Talk to Homebase": Ask starts a hands-free conversation once Homebase is unlocked.
    var startTalking = false
}

/// "Add a family event in Homebase". Siri asks for the event, then opens Homebase. The app
/// unlocks with Face ID, works the event out with the brain you chose, and shows it for you
/// to confirm. Nothing is added from the lock screen.
struct AddFamilyEventIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a family event"
    static let description = IntentDescription(
        "Hands what you say to Homebase, which works out the event and asks you to confirm it.")
    static let openAppWhenRun = true

    @Parameter(title: "Event", requestValueDialog: "What's the event?")
    var phrase: String

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.pendingPhrase = phrase
        return .result()
    }
}

/// "Talk to Homebase". Opens Homebase, which unlocks with Face ID and starts listening on Ask.
/// You speak, it answers aloud, then listens again. Siri hands nothing over: the conversation,
/// the brain and the vault stay in the app (rule 10).
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to Homebase"
    static let description = IntentDescription(
        "Opens Homebase and starts a spoken conversation with your assistant.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.startTalking = true
        return .result()
    }
}

/// "What's on today in Homebase". Siri reads the briefing at the level chosen in Settings,
/// Briefing: nothing, counts only, or details. The phone must be unlocked.
struct TodayBriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's on today"
    static let description = IntentDescription(
        "Reads today's family briefing at the level you chose in Homebase.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = LockScreenStore.load()
        guard settings.level != .off else {
            return .result(dialog: "Briefings are off. In Homebase, open Settings, then Briefing, and choose what Siri may read out.")
        }
        guard let briefing = BriefingReader.today(settings: settings) else {
            return .result(dialog: "Homebase can't read your calendars. Open Homebase and check Connections.")
        }
        return .result(dialog: "\(briefing.spoken)")
    }
}

/// "Add a chore in Homebase". Siri asks for the chore, then opens Homebase on To do with the
/// form filled in and set to repeat weekly. Nothing is saved until you tap Add.
struct AddChoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a chore"
    static let description = IntentDescription(
        "Opens Homebase with a new chore filled in for you to check and save.")
    static let openAppWhenRun = true

    @Parameter(title: "Chore", requestValueDialog: "What's the chore?")
    var phrase: String

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.pendingChore = phrase
        return .result()
    }
}

/// "What's left to do in Homebase". Reads reminders due today and overdue, at the briefing level,
/// and only when Reminders are switched on in Homebase. The phone must be unlocked.
struct LeftToDoIntent: AppIntent {
    static let title: LocalizedStringResource = "What's left to do"
    static let description = IntentDescription(
        "Reads what's due today and overdue, at the level you chose in Homebase.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = LockScreenStore.load()
        guard settings.level != .off else {
            return .result(dialog: "Briefings are off. In Homebase, open Settings, then Briefing, and choose what Siri may read out.")
        }
        guard let briefing = await BriefingReader.leftToDo(settings: settings) else {
            return .result(dialog: "Homebase can't read your reminders. Open Homebase and check Connections.")
        }
        return .result(dialog: "\(briefing.spoken)")
    }
}

/// The phrases work as soon as the app is installed. The app's name has to be in each one.
struct HomebaseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TalkIntent(),
            phrases: [
                "Talk to \(.applicationName)",
                "Start a conversation with \(.applicationName)"
            ],
            shortTitle: "Talk",
            systemImageName: "waveform")
        AppShortcut(
            intent: TodayBriefingIntent(),
            phrases: [
                "What's on today in \(.applicationName)",
                "\(.applicationName) briefing"
            ],
            shortTitle: "Today's briefing",
            systemImageName: "calendar")
        AppShortcut(
            intent: AddFamilyEventIntent(),
            phrases: [
                "Add a family event in \(.applicationName)",
                "Add an event to \(.applicationName)"
            ],
            shortTitle: "Add family event",
            systemImageName: "calendar.badge.plus")
        AppShortcut(
            intent: LeftToDoIntent(),
            phrases: [
                "What's left to do in \(.applicationName)",
                "\(.applicationName) to do list"
            ],
            shortTitle: "Left to do",
            systemImageName: "checklist")
        AppShortcut(
            intent: AddChoreIntent(),
            phrases: [
                "Add a chore in \(.applicationName)",
                "Add a chore to \(.applicationName)"
            ],
            shortTitle: "Add chore",
            systemImageName: "checklist.unchecked")
    }
}
