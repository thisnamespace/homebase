#if os(iOS)
import Observation
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A hands-free conversation, held like a phone call with Inglenook: it carries on across every tab,
/// not just Ask. While it lasts the phone doesn't auto-lock, so Inglenook stays in front and stays
/// unlocked in the usual way. Nothing about locking changes: leaving the app, pressing the side
/// button or Inglenook locking ends the conversation, and the phone locks as normal afterwards.
///
/// To save the battery the screen dims and a dark call screen covers the app after a short time
/// without a touch, and the proximity sensor blanks the screen when the phone is held to the ear.
/// Brightness goes back to where it was whenever the conversation ends.
@MainActor
@Observable
final class HandsFreeCall {
    static let shared = HandsFreeCall()

    /// How long without a touch before the screen dims.
    static let dimAfter = Duration.seconds(20)
    /// Brightness while dimmed, unless the user's own setting is already lower.
    static let dimmedBrightness: CGFloat = 0.1
    /// How long the conversation may sit with nobody listening or speaking, such as when an answer
    /// is stopped part way, before it ends. Keeps the phone from staying awake by mistake.
    static let stallLimit = Duration.seconds(60)

    /// A conversation is going.
    private(set) var isOn = false
    /// The screen is dimmed and the call screen covers the app.
    private(set) var dimmed = false
    /// The microphone, shared with the Ask tab's button so it shows what's being heard.
    let speech = SpeechInput()

    private var send: ((String) -> Void)?
    private var savedBrightness: CGFloat?
    private var dimTimer: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var touchWatcher: TouchWatcher?

    /// Starts listening. Each pause sends what was said to `send`; the answer is read aloud, then
    /// Inglenook listens again.
    func begin(send: @escaping (String) -> Void) async {
        AnswerSpeaker.shared.stop()
        self.send = send
        speech.onPause = { [weak self] in
            Task { await self?.turnOver() }
        }
        // Nothing said: the conversation is over.
        speech.onSilence = { [weak self] in
            Task { await self?.end() }
        }
        AnswerSpeaker.shared.onFinish = { [weak self] in
            guard let self, self.isOn else { return }
            Task {
                await self.speech.start()
                if self.speech.phase != .listening { await self.end() }
            }
        }
        isOn = true
        await speech.start()
        guard speech.phase == .listening else {
            await end()
            return
        }
        stayAwake()
    }

    /// Ends the conversation from any tab, and puts the screen back as it was.
    func end() async {
        let wasOn = isOn
        isOn = false
        send = nil
        speech.onPause = nil
        speech.onSilence = nil
        AnswerSpeaker.shared.onFinish = nil
        if wasOn { AnswerSpeaker.shared.stop() }
        await speech.stop()
        sleepAgain()
    }

    /// A touch on the call screen: brightness back, the app back, and the dimming clock restarted.
    func wake() {
        restoreBrightness()
        dimmed = false
        scheduleDim()
    }

    // MARK: Turns

    private func turnOver() async {
        let words = speech.text
        await speech.stop()
        send?(words)
    }

    // MARK: The screen

    private func stayAwake() {
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isProximityMonitoringEnabled = true
        if touchWatcher == nil, let window = Self.activeScene?.keyWindow {
            let watcher = TouchWatcher()
            watcher.onTouch = { [weak self] in
                // On the call screen a touch wakes it through its own tap, so the End button works.
                guard let self, !self.dimmed else { return }
                self.scheduleDim()
            }
            window.addGestureRecognizer(watcher)
            touchWatcher = watcher
        }
        scheduleDim()
        watchForStall()
    }

    private func sleepAgain() {
        dimTimer?.cancel()
        dimTimer = nil
        watchdog?.cancel()
        watchdog = nil
        restoreBrightness()
        dimmed = false
        if let touchWatcher {
            touchWatcher.view?.removeGestureRecognizer(touchWatcher)
            self.touchWatcher = nil
        }
        UIDevice.current.isProximityMonitoringEnabled = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func scheduleDim() {
        dimTimer?.cancel()
        // VoiceOver users don't see the screen dim, and the cover would only be in their way.
        guard isOn, !UIAccessibility.isVoiceOverRunning else { return }
        dimTimer = Task { [weak self] in
            try? await Task.sleep(for: Self.dimAfter)
            guard let self, !Task.isCancelled, self.isOn else { return }
            self.dim()
        }
    }

    private func dim() {
        guard let screen = Self.activeScene?.screen else { return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        screen.brightness = min(screen.brightness, Self.dimmedBrightness)
        dimmed = true
    }

    private func restoreBrightness() {
        guard let saved = savedBrightness else { return }
        savedBrightness = nil
        Self.activeScene?.screen.brightness = saved
    }

    /// Ends a conversation that has sat with nobody listening or speaking for `stallLimit`.
    private func watchForStall() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            var quietSince = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled, self.isOn else { return }
                if self.speech.phase == .listening || VoicePresence.shared.speaking {
                    quietSince = .now
                } else if ContinuousClock.now - quietSince > Self.stallLimit {
                    await self.end()
                    return
                }
            }
        }
    }

    private static var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

/// Notices any touch on the window without taking it from the view underneath.
private final class TouchWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onTouch: (() -> Void)?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// Covers the app while a conversation goes on with the screen dimmed: mostly black, which costs
/// almost nothing on an OLED screen. Shows only the mark, what's being heard and End.
struct HandsFreeCallScreen: View {
    private var call: HandsFreeCall { .shared }
    private var presence: VoicePresence { .shared }

    private var mood: HearthMark.Mood {
        if presence.speaking { return .speaking }
        if call.speech.phase == .listening { return .listening }
        return .idle
    }

    private var status: String {
        switch mood {
        case .speaking: "Inglenook is speaking"
        case .listening: "Listening"
        case .idle: "Thinking"
        }
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .onTapGesture { call.wake() }
                .accessibilityHidden(true)
            VStack(spacing: 24) {
                Spacer()
                HearthMark(mood: mood, level: presence.level)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text(status)
                    .font(.title3)
                    .foregroundStyle(.white)
                if call.speech.phase == .listening, !call.speech.text.isEmpty {
                    Text(call.speech.text)
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .padding(.horizontal)
                }
                Spacer()
                Button {
                    Task { await call.end() }
                } label: {
                    Label("End conversation", systemImage: "phone.down.fill")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                Button("Show Inglenook") { call.wake() }
                    .foregroundStyle(.white)
                    .padding(.bottom, 32)
            }
            .padding()
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

/// Shown below every tab while a conversation goes on, like the bar for a call in progress.
struct HandsFreeBar: View {
    let openAsk: () -> Void
    private var call: HandsFreeCall { .shared }

    private var status: String {
        if VoicePresence.shared.speaking { return "Inglenook is speaking" }
        if call.speech.phase == .listening { return "Listening" }
        return "Thinking"
    }

    var body: some View {
        HStack {
            Button(action: openAsk) {
                Label(status, systemImage: "waveform")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Ask")
            Button {
                Task { await call.end() }
            } label: {
                Image(systemName: "phone.down.fill")
                    .accessibilityLabel("End conversation")
            }
            .tint(.red)
        }
        .padding(.horizontal)
    }
}

extension View {
    /// The bar below the tabs and the dimmed call screen, while a hands-free conversation goes on.
    func handsFreeCall(openAsk: @escaping () -> Void) -> some View {
        modifier(HandsFreeCallChrome(openAsk: openAsk))
    }
}

private struct HandsFreeCallChrome: ViewModifier {
    let openAsk: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        bar(content)
            .overlay {
                if HandsFreeCall.shared.dimmed { HandsFreeCallScreen() }
            }
            // Only while Inglenook is in front: a call, Control Centre or the app switcher ends it.
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { Task { await HandsFreeCall.shared.end() } }
            }
            // Locking replaces the tabs with the lock screen, which ends it too.
            .onDisappear { Task { await HandsFreeCall.shared.end() } }
    }

    @ViewBuilder
    private func bar(_ content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: HandsFreeCall.shared.isOn) {
                HandsFreeBar(openAsk: openAsk)
            }
        } else {
            // Before iOS 26.1 the speaking mark, which stays out all conversation, opens Ask.
            content
        }
    }
}
#endif
