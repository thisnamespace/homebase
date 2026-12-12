import InglenookCore
import SwiftUI
import WidgetKit

// The widget can't open Inglenook's encrypted vault. It reads the calendar live, and shows only
// what the user allowed outside the lock in Settings, Briefing: nothing, counts, or details.
//
// The layout follows Apple's Calendar widget: the date and all-day events on the left, and on
// the right the rest of today, or tomorrow once today is over. `WidgetBoardBuilder` in
// InglenookCore decides what goes where, so that part is tested without a device.

struct BriefingEntry: TimelineEntry {
    let date: Date
    let board: WidgetBoard?
    /// Calendar identifier to that calendar's colour.
    var colours: [String: CGColor] = [:]
    /// Shown when there is no board to show.
    var message: String = ""
}

struct BriefingProvider: TimelineProvider {
    func placeholder(in context: Context) -> BriefingEntry {
        BriefingEntry.sample
    }

    func getSnapshot(in context: Context, completion: @escaping (BriefingEntry) -> Void) {
        completion(context.isPreview ? BriefingEntry.sample : Self.entries(from: Date(), until: Date()).first ?? BriefingEntry.sample)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BriefingEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        // Reload every half hour to pick up calendar changes, and at midnight so the day rolls over.
        let next = min(now.addingTimeInterval(30 * 60), midnight)
        completion(Timeline(entries: Self.entries(from: now, until: next), policy: .after(next)))
    }

    /// One entry for `now`, and one for each moment before `until` when an event finishes,
    /// so a finished event drops off the list without waiting for the next reload.
    static func entries(from now: Date, until: Date) -> [BriefingEntry] {
        let settings = LockScreenStore.load()
        if settings.level == .off {
            return [BriefingEntry(date: now, board: nil, message: "Choose what to show in Inglenook: Settings, Briefing.")]
        }
        guard let snapshot = BriefingReader.widgetSnapshot(settings: settings, now: now) else {
            return [BriefingEntry(date: now, board: nil, message: "Open Inglenook to allow calendar access.")]
        }
        let calendar = Calendar.current
        let dates = [now] + WidgetBoardBuilder.changeDates(now: now, until: until, events: snapshot.events, calendar: calendar)
        return dates.map { date in
            BriefingEntry(
                date: date,
                board: WidgetBoardBuilder.build(now: date, events: snapshot.events, level: settings.level, calendar: calendar),
                colours: snapshot.colours)
        }
    }
}

extension BriefingEntry {
    /// Invented events, never real data: shown in the widget gallery, while loading and in previews.
    static let sample = BriefingEntry(
        date: Date(),
        board: WidgetBoard(
            level: .details,
            weekday: "Tuesday",
            dayNumber: "8",
            eventCount: 4,
            clashCount: 1,
            nextNote: "Next at 09:05",
            allDay: [WidgetBoard.Item(id: "s0", title: "Bin day", time: "All day", calendarID: "home", isAllDay: true)],
            listed: [
                WidgetBoard.Item(id: "s1", title: "Dentist", time: "09:05 – 09:35", person: "Sam", calendarID: "sam"),
                WidgetBoard.Item(id: "s2", title: "Swimming", time: "17:00 – 18:00", person: "Ella", calendarID: "ella", clashes: true),
                WidgetBoard.Item(id: "s3", title: "Piano", time: "17:30 – 18:30", person: "Ella", calendarID: "ella", clashes: true)
            ]),
        colours: [
            "home": CGColor(red: 0.35, green: 0.55, blue: 0.95, alpha: 1),
            "sam": CGColor(red: 0.55, green: 0.45, blue: 0.9, alpha: 1),
            "ella": CGColor(red: 0.35, green: 0.75, blue: 0.45, alpha: 1)
        ])

    static let sampleCounts = BriefingEntry(
        date: Date(),
        board: WidgetBoard(level: .summary, weekday: "Tuesday", dayNumber: "8", eventCount: 4, clashCount: 1, nextNote: "Next at 09:05"))

    static let sampleTomorrow = BriefingEntry(
        date: Date(),
        board: WidgetBoard(
            level: .details,
            weekday: "Tuesday",
            dayNumber: "8",
            showsTomorrow: true,
            eventCount: 2,
            nextNote: "First at 10:00",
            allDay: [WidgetBoard.Item(id: "s0", title: "Bin day", time: "All day", calendarID: "home", isAllDay: true)],
            listed: [
                WidgetBoard.Item(id: "s4", title: "Grandad's birthday", time: "All day", calendarID: "home", isAllDay: true),
                WidgetBoard.Item(id: "s5", title: "Football", time: "10:00 – 11:00", person: "Sam", calendarID: "sam")
            ]),
        colours: sample.colours)
}

// MARK: - Pieces

/// The weekday in small capitals over the day of the month, as in Apple's Calendar widget, with
/// the day in the brand's serif numeral.
private struct DateBlock: View {
    let board: WidgetBoard

    var body: some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(board.weekday.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.tileInk)
                // The coloured part in full colour is the part the system tints in the tinted and clear styles.
                .widgetAccentable()
            Text(board.dayNumber)
                .font(.system(.largeTitle, design: .serif, weight: .bold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(board.weekday) \(board.dayNumber)")
    }
}

/// An all-day event as a rounded chip in its calendar's colour.
private struct AllDayChip: View {
    let item: WidgetBoard.Item
    let colour: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "calendar")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(colour)
                .accessibilityHidden(true)
            Text(item.title)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(colour.opacity(0.22), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("All day: \(item.title)")
    }
}

/// One event: a bar in its calendar's colour, the title, then the time and whose it is.
private struct EventRow: View {
    let item: WidgetBoard.Item
    let colour: Color

    private var detail: String {
        guard let person = item.person else { return item.time }
        return "\(item.time) · \(person)"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Capsule()
                .fill(colour)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if item.clashes {
                        // A shape as well as a colour, so the clash doesn't rely on colour alone.
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(Brand.ember)
                            .accessibilityLabel("Clash")
                    }
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        // Makes the bar as tall as the two lines of text beside it.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// The first `count` listed events, and a line saying how many are left out.
private struct EventList: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    let count: Int

    var body: some View {
        let shown = Array(board.listed.prefix(count))
        let hidden = board.listed.count - shown.count + board.more
        VStack(alignment: .leading, spacing: 5) {
            ForEach(shown) { item in
                EventRow(item: item, colour: colours.colour(for: item.calendarID))
            }
            if hidden > 0 {
                Text("+\(hidden) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The right-hand side: the rest of today or tomorrow, as events or as counts.
private struct Upcoming: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    /// The most rows to try. Fewer are shown when they don't fit, such as at large text sizes.
    let maxRows: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if board.showsTomorrow {
                Text("TOMORROW")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Tomorrow")
            }
            if let empty = board.emptyNote {
                Text(empty)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if board.level == .details {
                ViewThatFits(in: .vertical) {
                    EventList(board: board, colours: colours, count: maxRows)
                    EventList(board: board, colours: colours, count: max(1, maxRows - 1))
                    EventList(board: board, colours: colours, count: max(1, maxRows - 2))
                    EventList(board: board, colours: colours, count: max(1, maxRows - 3))
                    EventList(board: board, colours: colours, count: max(1, maxRows - 5))
                    EventList(board: board, colours: colours, count: 1)
                }
            } else {
                Counts(board: board)
            }
        }
        // Hidden when the widget is shown on a locked device.
        .privacySensitive()
    }
}

/// Counts only: numbers and a time, never a title or a name.
private struct Counts: View {
    let board: WidgetBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(board.eventCount == 1 ? "1 event" : "\(board.eventCount) events")
                .font(.headline)
                .contentTransition(.numericText())
            if let note = board.nextNote {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if board.clashCount > 0 {
                Label(board.clashCount == 1 ? "1 clash" : "\(board.clashCount) clashes", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .labelStyle(.titleAndIcon)
            }
        }
    }
}

/// Today's all-day events as chips, with a count of any that don't fit.
private struct AllDayChips: View {
    let board: WidgetBoard
    let colours: [String: CGColor]
    let count: Int

    var body: some View {
        let shown = Array(board.allDay.prefix(count))
        let hidden = board.allDay.count - shown.count
        VStack(alignment: .leading, spacing: 4) {
            ForEach(shown) { item in
                AllDayChip(item: item, colour: colours.colour(for: item.calendarID))
            }
            if hidden > 0 {
                Text("+\(hidden) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .privacySensitive()
    }
}

private extension Dictionary where Key == String, Value == CGColor {
    func colour(for calendarID: String) -> Color {
        self[calendarID].map { Color(cgColor: $0) } ?? Color.accentColor
    }
}

// MARK: - Sizes

private struct SmallBoard: View {
    let board: WidgetBoard
    let colours: [String: CGColor]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(board.weekday.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.tileInk)
                    .widgetAccentable()
                Spacer(minLength: 4)
                Text(board.dayNumber)
                    .font(.system(.title2, design: .serif, weight: .bold))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(board.weekday) \(board.dayNumber)")
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 6) {
                    AllDayChips(board: board, colours: colours, count: 1)
                    Upcoming(board: board, colours: colours, maxRows: 2)
                }
                VStack(alignment: .leading, spacing: 6) {
                    AllDayChips(board: board, colours: colours, count: 1)
                    Upcoming(board: board, colours: colours, maxRows: 1)
                }
                Upcoming(board: board, colours: colours, maxRows: 1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct MediumBoard: View {
    let board: WidgetBoard
    let colours: [String: CGColor]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                DateBlock(board: board)
                AllDayChips(board: board, colours: colours, count: 2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Upcoming(board: board, colours: colours, maxRows: 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct LargeBoard: View {
    let board: WidgetBoard
    let colours: [String: CGColor]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DateBlock(board: board)
            AllDayChips(board: board, colours: colours, count: 2)
            Upcoming(board: board, colours: colours, maxRows: 7)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct BriefingWidgetView: View {
    let entry: BriefingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let board = entry.board {
            switch family {
            case .systemSmall:
                SmallBoard(board: board, colours: entry.colours)
            case .systemLarge:
                LargeBoard(board: board, colours: entry.colours)
            default:
                MediumBoard(board: board, colours: entry.colours)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Inglenook")
                    .font(.headline)
                Text(entry.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct BriefingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "InglenookBriefing", provider: BriefingProvider()) { entry in
            BriefingWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Family briefing")
        .description("Today and what's next, at the level you chose in Inglenook.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct InglenookWidgetBundle: WidgetBundle {
    var body: some Widget {
        BriefingWidget()
    }
}

// MARK: - Previews (invented events)

#Preview("Medium, details", as: .systemMedium) {
    BriefingWidget()
} timeline: {
    BriefingEntry.sample
    BriefingEntry.sampleTomorrow
    BriefingEntry.sampleCounts
}

#Preview("Small", as: .systemSmall) {
    BriefingWidget()
} timeline: {
    BriefingEntry.sample
    BriefingEntry.sampleCounts
}

#Preview("Large", as: .systemLarge) {
    BriefingWidget()
} timeline: {
    BriefingEntry.sample
    BriefingEntry.sampleTomorrow
}
