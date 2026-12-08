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

/// The phrases work as soon as the app is installed. The app's name has to be in each one.
struct HomebaseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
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
    }
}
