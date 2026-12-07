import HomebaseCore
import SwiftUI

@main
struct HomebaseApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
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
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.lock()
            case .active: Task { await model.refresh() }
            default: break
            }
        }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            Label("Homebase", systemImage: "lock.fill")
                .font(.title2.weight(.semibold))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.state {
        case .unlocked:
            MainTabs()
        case .locked, .unlocking, .failed:
            LockView()
        }
    }
}

struct MainTabs: View {
    var body: some View {
        // A tab bar on iPhone; a sidebar on iPad and Mac.
        TabView {
            Tab("Today", systemImage: "calendar") { TodayView() }
            Tab("Board", systemImage: "rectangle.grid.2x2") { BoardView() }
            Tab("Ask", systemImage: "sparkles") { AskView() }
            Tab("Skills", systemImage: "list.bullet.rectangle") { SkillsView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "lock.shield")
                .font(.largeTitle)
                .imageScale(.large)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Homebase is locked")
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
            .controlSize(.large)
            .disabled(model.state == .unlocking)
        }
        .padding(32)
        .task {
            if model.state == .locked { await model.unlock() }
        }
    }
}
