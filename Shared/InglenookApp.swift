import InglenookCore
import SwiftUI

@main
struct InglenookApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Before launch finishes, so a check-in button that launched Inglenook isn't missed.
        NotificationResponder.shared.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // A confirmed message, email or invite opens in iOS's own sheet, from any tab.
                .outboundSheet()
                .environment(model)
                #if os(iOS)
                // Hides content from the app switcher snapshot.
                .overlay {
                    if scenePhase != .active && model.state == .unlocked {
                        PrivacyCover()
                    }
                }
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 760)
        #endif
        // The menu bar on the Mac, and the shortcut list on an iPad with a keyboard.
        .commands { InglenookCommands() }
        #if os(iOS)
        // A new clash added while Inglenook is closed. Reads only the calendar and the small
        // file outside the vault, never the vault itself.
        .backgroundTask(.appRefresh(BackgroundNudges.identifier)) {
            await BackgroundNudges.run()
        }
        #endif
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                model.lock()
                #if os(iOS)
                BackgroundNudges.schedule()
                #endif
            case .active: Task { await model.refresh() }
            default: break
            }
        }

        #if os(macOS)
        // Inglenook, Settings, or Command-comma. The same screen as the Settings tab, and locked
        // whenever the app is.
        Settings {
            RootView(unlocked: { SettingsView() })
                .environment(model)
                .frame(minWidth: 560, minHeight: 600)
        }
        #endif
    }
}

/// The focused window's tab and Find, for the menu commands. Find is a counter To do watches,
/// not a closure: a closure can't be compared, so it would refresh the menus on every update.
extension FocusedValues {
    @Entry var selectedTab: Binding<AppTab>?
    @Entry var findRequest: Binding<Int>?
}

/// The Go menu, with a shortcut for each tab, and Find. Each needs an unlocked window in front.
struct InglenookCommands: Commands {
    @FocusedValue(\.selectedTab) private var selectedTab
    @FocusedValue(\.findRequest) private var findRequest

    var body: some Commands {
        CommandMenu("Go") {
            ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { index, tab in
                Button(tab.title) { selectedTab?.wrappedValue = tab }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                    .disabled(selectedTab == nil)
            }
        }
        CommandGroup(after: .textEditing) {
            Button("Find in To do") {
                selectedTab?.wrappedValue = .toDo
                findRequest?.wrappedValue += 1
            }
            .keyboardShortcut("f")
            .disabled(findRequest == nil)
        }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            Label("Inglenook", systemImage: "lock.fill")
                .font(.title2.weight(.semibold))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The lock screen until Face ID or Touch ID unlocks the vault, then the app.
struct RootView<Unlocked: View>: View {
    @Environment(AppModel.self) private var model
    let unlocked: () -> Unlocked

    var body: some View {
        switch model.state {
        case .unlocked:
            unlocked()
        case .locked, .unlocking, .failed:
            LockView()
        }
    }
}

extension RootView where Unlocked == MainTabs {
    init() { self.init(unlocked: { MainTabs() }) }
}

enum AppTab: Hashable, CaseIterable {
    case today, toDo, board, ask, settings

    var title: String {
        switch self {
        case .today: "Today"
        case .toDo: "To do"
        case .board: "Board"
        case .ask: "Ask"
        case .settings: "Settings"
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @State private var selection = AppTab.today
    @State private var findRequest = 0

    var body: some View {
        // A tab bar on iPhone; a sidebar on iPad and Mac.
        TabView(selection: $selection) {
            // Five tabs is the most an iPhone shows without a "More" tab. Skills live under Settings.
            Tab("Today", systemImage: "calendar", value: AppTab.today) { TodayView() }
            Tab("To do", systemImage: "checklist", value: AppTab.toDo) { ToDoView(findRequest: findRequest) }
            Tab("Board", systemImage: "rectangle.grid.2x2", value: AppTab.board) { BoardView() }
            Tab("Ask", systemImage: "bubble.left", value: AppTab.ask) { AskView() }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .focusedSceneValue(\.selectedTab, $selection)
        .focusedSceneValue(\.findRequest, $findRequest)
        // The speaking mark floats above every tab while an answer is read aloud.
        .overlay(alignment: .topTrailing) {
            SpeakingMarkOverlay { selection = .ask }
        }
        #if os(iOS)
        // A hands-free conversation carries on from any tab, like a call, with a bar to end it.
        .handsFreeCall { selection = .ask }
        #endif
        // Siri handed over an event to add: show Ask, which picks it up.
        .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
            if phrase != nil { selection = .ask }
        }
        // "Talk to Inglenook": show Ask, where the mic starts listening.
        .onChange(of: IntentInbox.shared.startTalking, initial: true) { _, talk in
            if talk { selection = .ask }
        }
        // Siri handed over a chore: show To do, which opens the form.
        .onChange(of: IntentInbox.shared.pendingChore, initial: true) { _, chore in
            if chore != nil { selection = .toDo }
        }
        // A check-in's notification was tapped: show Today and record the button pressed.
        .onChange(of: NotificationResponder.shared.pendingCheckIn, initial: true) { _, response in
            guard response != nil else { return }
            selection = .today
            Task { await model.takeCheckInResponse() }
        }
        // "Read this in Inglenook" handed something over: show Today, which opens Capture.
        .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
            if pending { selection = .today }
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            // The lock screen is one of the places the arch appears (docs/design/brand.md).
            StillMark()
            Text("Inglenook is locked")
                .font(.title.weight(.semibold))
            Text("Your family's data is encrypted on this device. Unlock with Face ID, Touch ID or your passcode.")
                .multilineTextAlignment(.center)
            if case .failed(let message) = model.state {
                Label(message, systemImage: "exclamationmark.octagon")
                    .multilineTextAlignment(.center)
            }
            Spacer()
            Button {
                Task { await model.unlock() }
            } label: {
                Text(model.state == .unlocking ? "Unlocking…" : "Unlock")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Brand.onTile)
            .controlSize(.large)
            .disabled(model.state == .unlocking)
        }
        .padding(32)
        .task {
            if model.state == .locked { await model.unlock() }
        }
    }
}
