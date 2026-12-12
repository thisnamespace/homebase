import AppIntents
import Foundation
import InglenookCore
import Observation
import UniformTypeIdentifiers

/// Holds what Siri heard until Inglenook is unlocked. In memory only: never written to disk.
@MainActor
@Observable
final class IntentInbox {
    static let shared = IntentInbox()
    var pendingPhrase: String?
    /// From "Add a chore in Inglenook": a title for the reminder form, which you check and save.
    var pendingChore: String?
    /// From "Talk to Inglenook": Ask starts a hands-free conversation once Inglenook is unlocked.
    var startTalking = false
    /// From "Read this in Inglenook": text, a picture or a PDF for the Capture sheet. Read only once
    /// Inglenook is unlocked; dropped unread if Capture is off.
    var pendingCapture: CaptureHandover?
}

/// "Add a family event in Inglenook". Siri asks for the event, then opens Inglenook. The app
/// unlocks with Face ID, works the event out with the brain you chose, and shows it for you
/// to confirm. Nothing is added from the lock screen.
struct AddFamilyEventIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a family event"
    static let description = IntentDescription(
        "Hands what you say to Inglenook, which works out the event and asks you to confirm it.")
    static let openAppWhenRun = true

    @Parameter(title: "Event", requestValueDialog: "What's the event?")
    var phrase: String

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.pendingPhrase = phrase
        return .result()
    }
}

/// "Talk to Inglenook". Opens Inglenook, which unlocks with Face ID and starts listening on Ask.
/// You speak, it answers aloud, then listens again. Siri hands nothing over: the conversation,
/// the brain and the vault stay in the app (rule 10).
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to Inglenook"
    static let description = IntentDescription(
        "Opens Inglenook and starts a spoken conversation with your assistant.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.startTalking = true
        return .result()
    }
}

/// "What's on today in Inglenook". Siri reads the briefing at the level chosen in Settings,
/// Briefing: nothing, counts only, or details. The phone must be unlocked.
struct TodayBriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's on today"
    static let description = IntentDescription(
        "Reads today's family briefing at the level you chose in Inglenook.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = LockScreenStore.load()
        guard settings.level != .off else {
            return .result(dialog: "Briefings are off. In Inglenook, open Settings, then Briefing, and choose what Siri may read out.")
        }
        guard let briefing = BriefingReader.today(settings: settings) else {
            return .result(dialog: "Inglenook can't read your calendars. Open Inglenook and check Connections.")
        }
        return .result(dialog: "\(briefing.spoken)")
    }
}

/// "Add a chore in Inglenook". Siri asks for the chore, then opens Inglenook on To do with the
/// form filled in and set to repeat weekly. Nothing is saved until you tap Add.
struct AddChoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a chore"
    static let description = IntentDescription(
        "Opens Inglenook with a new chore filled in for you to check and save.")
    static let openAppWhenRun = true

    @Parameter(title: "Chore", requestValueDialog: "What's the chore?")
    var phrase: String

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.pendingChore = phrase
        return .result()
    }
}

/// "What's left to do in Inglenook". Reads reminders due today and overdue, at the briefing level,
/// and only when Reminders are switched on in Inglenook. The phone must be unlocked.
struct LeftToDoIntent: AppIntent {
    static let title: LocalizedStringResource = "What's left to do"
    static let description = IntentDescription(
        "Reads what's due today and overdue, at the level you chose in Inglenook.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = LockScreenStore.load()
        guard settings.level != .off else {
            return .result(dialog: "Briefings are off. In Inglenook, open Settings, then Briefing, and choose what Siri may read out.")
        }
        guard let briefing = await BriefingReader.leftToDo(settings: settings) else {
            return .result(dialog: "Inglenook can't read your reminders. Open Inglenook and check Connections.")
        }
        return .result(dialog: "\(briefing.spoken)")
    }
}

/// "Read this in Inglenook". A Shortcuts action, which you can put in the share sheet by turning on
/// Show in Share Sheet for a shortcut that runs it. It hands the text, picture or PDF to Inglenook in
/// memory and opens the app. Nothing is read until Inglenook is unlocked with Face ID: then the Capture
/// sheet finds the dates and proposes events and reminders, each waiting for your tap (rules 4, 6 and 10).
struct ReadInInglenookIntent: AppIntent {
    static let title: LocalizedStringResource = "Read this in Inglenook"
    static let description = IntentDescription(
        "Hands text, a picture or a PDF to Inglenook, which finds the dates in it once unlocked and proposes events and reminders for you to add.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @available(iOS 26, macOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "File", description: "A picture, a screenshot or a PDF.",
               supportedContentTypes: [.image, .pdf, .plainText],
               inputConnectionBehavior: .connectToPreviousIntentResult)
    var file: IntentFile?

    @Parameter(title: "Text", description: "Some text, such as a message or a letter.")
    var text: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Read \(\.$file) in Inglenook") {
            \.$text
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        var data = file?.data
        var texts = [text].compactMap { $0 }
        // Shared text can arrive as a plain text file. Read it as text.
        if let file, let bytes = data, CaptureHandover.fileKind(of: bytes) == nil,
           file.type?.conforms(to: .plainText) == true, let words = String(data: bytes, encoding: .utf8) {
            texts.append(words)
            data = nil
        }
        let joined = texts.isEmpty ? nil : texts.joined(separator: "\n")
        switch CaptureHandover.make(text: joined, file: data) {
        case .success(let handover):
            IntentInbox.shared.pendingCapture = handover
            return .result()
        case .failure(let problem):
            throw CaptureHandoverError(problem: problem)
        }
    }
}

struct CaptureHandoverError: LocalizedError {
    let problem: CaptureHandover.Problem
    var errorDescription: String? { problem.message }
}

/// The phrases work as soon as the app is installed. The app's name has to be in each one.
/// "Nook" counts as the name too: `INAlternativeAppNames` in `project.yml` makes it a synonym.
struct InglenookShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TalkIntent(),
            phrases: [
                "Talk to \(.applicationName)",
                "Wake up \(.applicationName)",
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
