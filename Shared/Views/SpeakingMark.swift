import InglenookCore
import SwiftUI

/// The three colours of the mark, from `mark-ground`, `mark-arch`, `mark-ember` and `mark-ring` in
/// docs/design/tokens.json. The same in both themes, apart from the ring.
enum MarkColours {
    static let ground = Color(red: 0x0E / 255, green: 0x5A / 255, blue: 0x61 / 255)
    static let arch = Color(red: 0xF4 / 255, green: 0xF2 / 255, blue: 0xED / 255)
    static let ember = Color(red: 0xFF / 255, green: 0x86 / 255, blue: 0x56 / 255)
    /// Only drawn in the dark theme, where the ground alone is under 3:1 against the page.
    static let ringDark = Color(red: 0x8E / 255, green: 0x8E / 255, blue: 0x93 / 255)
}

/// The arch of docs/design/logos/mark.svg, in its 64 by 64 box: a 7 wide stroke with round ends.
struct ArchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var arch = Path()
        arch.move(to: CGPoint(x: 16, y: 54))
        arch.addLine(to: CGPoint(x: 16, y: 30))
        // Over the top, from the left side to the right.
        arch.addArc(center: CGPoint(x: 32, y: 30), radius: 16,
                    startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        arch.addLine(to: CGPoint(x: 48, y: 54))
        return arch
            .strokedPath(StrokeStyle(lineWidth: 7, lineCap: .round))
            .applying(MarkBox.transform(into: rect))
    }
}

/// The ember: a circle of 12 at rest, centred at (32, 43) in the mark's box. It grows upwards from
/// its base like a flame, so its bottom stays where the circle's was.
struct EmberShape: Shape {
    var width: Double
    var height: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(width, height) }
        set {
            width = newValue.first
            height = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let base = 49.0
        let ember = CGRect(x: 32 - width / 2, y: base - height, width: width, height: height)
        return Path(ellipseIn: ember).applying(MarkBox.transform(into: rect))
    }
}

private enum MarkBox {
    /// Scales the SVG's 64 by 64 box to fit the rect, centred.
    static func transform(into rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width, rect.height) / 64
        return CGAffineTransform(translationX: rect.midX - 32 * scale, y: rect.midY - 32 * scale)
            .scaledBy(x: scale, y: scale)
    }
}

/// The mark standing still on its ground, for the lock screen. Nothing moves here: the ember only
/// moves while Inglenook listens or speaks (docs/design/brand.md, Motion).
struct StillMark: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(MarkColours.ground)
            ArchShape().fill(MarkColours.arch)
            EmberShape(width: 12, height: 12).fill(MarkColours.ember)
        }
        // The ring shows the tile's edge in the dark theme, where the ground alone is under 3:1.
        .overlay {
            if colorScheme == .dark {
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(MarkColours.ringDark, lineWidth: 1)
            }
        }
        .frame(width: 96, height: 96)
        .accessibilityHidden(true)
    }
}

/// The mark itself: the arch, with the ember moving for the state.
struct HearthMark: View {
    enum Mood: Equatable {
        case idle, listening, speaking
    }

    let mood: Mood
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ArchShape().fill(MarkColours.arch)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || mood == .speaking)) { context in
                let size = emberSize(at: context.date.timeIntervalSinceReferenceDate)
                EmberShape(width: size.width, height: size.height)
                    .fill(MarkColours.ember)
            }
            .animation(.linear(duration: 0.1), value: level)
        }
    }

    /// In the mark's units, which are points at its usual 64pt size.
    private func emberSize(at time: Double) -> (width: Double, height: Double) {
        if reduceMotion { return (12, 12) }
        switch mood {
        case .idle:
            // Breathes very slowly.
            let breath = 1 + 0.04 * sin(time * 2 * .pi / 5)
            return (12 * breath, 12 * breath)
        case .listening:
            // Swells and settles about three times a second.
            let swell = 1 + 0.18 * abs(sin(time * 3 * .pi))
            return (12 * swell, 12 * swell)
        case .speaking:
            // Between 6 and 13 tall, narrowing slightly as it grows.
            let clamped = min(1, max(0, level))
            return (12 - 2.5 * clamped, 6 + 7 * clamped)
        }
    }
}

/// Floats over the app while an answer is read aloud. See docs/design/components/SpeakingMark.md.
/// Shown only inside the app, only while unlocked (it lives in `MainTabs`), and only while reading
/// answers aloud or hands-free voice is on.
struct SpeakingMarkOverlay: View {
    @Environment(AppModel.self) private var model
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let openAsk: () -> Void
    @State private var drag = CGSize.zero

    private var presence: VoicePresence { VoicePresence.shared }

    private var isOn: Bool {
        model.vault.readAnswersAloud || presence.handsFree || presence.speaking
    }

    var body: some View {
        if isOn {
            GeometryReader { geometry in
                let layout = MarkLayout(width: geometry.size.width, height: geometry.size.height,
                                        clearTop: clearTop, clearBottom: clearBottom)
                let corner = model.vault.voice.markCorner
                if presence.expanded {
                    let centre = layout.centre(of: corner)
                    tile(corner: corner)
                        .position(x: centre.x, y: centre.y)
                        .offset(drag)
                        .gesture(dragToCorner(layout: layout, from: corner))
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    let centre = layout.tabCentre(of: corner)
                    tab(corner: corner)
                        .position(x: centre.x, y: centre.y)
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea(.keyboard)
            .animation(.spring, value: presence.expanded)
        }
    }

    // MARK: Clear of the bars

    /// Below the navigation bar, large title included, and on iPad the tab bar at the top.
    private var clearTop: Double {
        #if os(iOS)
        sizeClass == .regular ? 96 + 50 : 96
        #else
        0
        #endif
    }

    /// Above the tab bar and the Ask field on iPhone; above the Ask field elsewhere.
    private var clearBottom: Double {
        #if os(iOS)
        sizeClass == .regular ? 60 : 64 + 56
        #else
        60
        #endif
    }

    // MARK: Tile

    private var mood: HearthMark.Mood {
        if presence.speaking { return .speaking }
        if presence.listening { return .listening }
        return .idle
    }

    private var spokenName: String {
        switch mood {
        case .speaking: "Inglenook, speaking"
        case .listening: "Inglenook, listening"
        case .idle: "Inglenook"
        }
    }

    private func tile(corner: MarkCorner) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.spring) { presence.hide() }
            } label: {
                Image(systemName: corner.isLeading ? "chevron.backward" : "chevron.forward")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(MarkColours.arch)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(height: 28)

            HearthMark(mood: mood, level: presence.level)
                .frame(width: 64, height: 64)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: openAsk)
        }
        .frame(width: MarkLayout.tileWidth, height: MarkLayout.tileHeight)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(MarkColours.ground))
        .overlay(MarkRing(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        // One element for VoiceOver, never focused by itself.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenName)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openAsk() }
        .accessibilityAction(named: "Hide") { presence.hide() }
        .accessibilityAction(named: "Open Ask") { openAsk() }
    }

    private func dragToCorner(layout: MarkLayout, from corner: MarkCorner) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { drag = $0.translation }
            .onEnded { value in
                let start = layout.centre(of: corner)
                // Where a flick would carry it, so a quick throw lands where it was aimed.
                let landing = MarkPoint(x: start.x + value.predictedEndTranslation.width,
                                        y: start.y + value.predictedEndTranslation.height)
                let next = layout.nearestCorner(to: landing)
                withAnimation(.spring) {
                    drag = .zero
                    if next != corner { model.update { $0.voice.markCorner = next } }
                }
            }
    }

    // MARK: Tab

    private func tab(corner: MarkCorner) -> some View {
        let radius = 10.0
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: corner.isLeading ? 0 : radius,
            bottomLeadingRadius: corner.isLeading ? 0 : radius,
            bottomTrailingRadius: corner.isLeading ? radius : 0,
            topTrailingRadius: corner.isLeading ? radius : 0,
            style: .continuous)
        return Button {
            withAnimation(.spring) { presence.show() }
        } label: {
            Image(systemName: corner.isLeading ? "chevron.forward" : "chevron.backward")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(MarkColours.arch)
                .frame(width: MarkLayout.tabWidth, height: MarkLayout.tabHeight)
                .background(shape.fill(MarkColours.ground))
                .overlay(MarkRing(shape: shape))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show Inglenook")
    }
}

/// A 1pt ring that shows only in the dark theme.
private struct MarkRing<S: InsettableShape>: View {
    let shape: S
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        shape.strokeBorder(colorScheme == .dark ? MarkColours.ringDark : MarkColours.ground, lineWidth: 1)
    }
}

/// Stops the voice reading an answer. Shown in Ask while it speaks: hiding the mark never stops it.
struct StopReadingButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if VoicePresence.shared.speaking {
            Button {
                AnswerSpeaker.shared.stop()
            } label: {
                // With Reduce Motion the ember holds still, so the words say what's happening.
                if reduceMotion {
                    Label("Reading aloud. Stop", systemImage: "speaker.slash.fill")
                } else {
                    Image(systemName: "speaker.slash.fill")
                        .imageScale(.large)
                        .accessibilityLabel("Stop reading aloud")
                }
            }
            .buttonStyle(.borderless)
            .tint(.primary)
        }
    }
}
