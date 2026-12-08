import HomebaseCore
import SwiftUI
import WidgetKit

// The widget can't open Homebase's encrypted vault. It reads the calendar live, and shows only
// what the user allowed outside the lock in Settings, Briefing: nothing, counts, or details.

struct BriefingEntry: TimelineEntry {
    let date: Date
    let briefing: Briefing?
    /// Shown when there is no briefing to show.
    let message: String
}

struct BriefingProvider: TimelineProvider {
    func placeholder(in context: Context) -> BriefingEntry {
        // Invented sample, never real data: shown in the widget gallery and while loading.
        BriefingEntry(date: Date(), briefing: Briefing(title: "Today", lines: ["3 events, the first at 08:30"]), message: "")
    }

    func getSnapshot(in context: Context, completion: @escaping (BriefingEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Self.entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BriefingEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        // Refresh every half hour, and at midnight so the day rolls over.
        let next = min(now.addingTimeInterval(30 * 60), midnight)
        completion(Timeline(entries: [Self.entry(at: now)], policy: .after(next)))
    }

    static func entry(at date: Date) -> BriefingEntry {
        let settings = LockScreenStore.load()
        if settings.level == .off {
            return BriefingEntry(date: date, briefing: nil, message: "Choose what to show in Homebase: Settings, Briefing.")
        }
        guard let briefing = BriefingReader.today(settings: settings, now: date) else {
            return BriefingEntry(date: date, briefing: nil, message: "Open Homebase to allow calendar access.")
        }
        return BriefingEntry(date: date, briefing: briefing, message: "")
    }
}

struct BriefingWidgetView: View {
    let entry: BriefingEntry
    @Environment(\.widgetFamily) private var family

    private var maxLines: Int {
        switch family {
        case .systemSmall: 3
        case .systemMedium: 4
        default: 9
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let briefing = entry.briefing {
                Text(briefing.title)
                    .font(.headline)
                ForEach(Array(briefing.lines.prefix(maxLines).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.subheadline)
                        // Hidden when the widget is shown on a locked device.
                        .privacySensitive()
                }
            } else {
                Text("Homebase")
                    .font(.headline)
                Text(entry.message)
                    .font(.subheadline)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct BriefingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HomebaseBriefing", provider: BriefingProvider()) { entry in
            BriefingWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Family briefing")
        .description("Today, at the level you chose in Homebase.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct HomebaseWidgetBundle: WidgetBundle {
    var body: some Widget {
        BriefingWidget()
    }
}
