import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The family board: today and tomorrow at a glance, one card per person, made for an iPad on
/// the kitchen wall or a Mac window left open. Works on iPhone as a single column.
struct BoardView: View {
    @Environment(AppModel.self) private var model
    @State private var reminders: [ContextItem] = []
    @State private var keepAwake = false

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }

    private var upcoming: [FamilyEvent] {
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 2, to: start) ?? start
        return model.events.filter { $0.end > Date() && $0.start < end }.sorted { $0.start < $1.start }
    }

    struct Column: Identifiable {
        let name: String
        let events: [FamilyEvent]
        var id: String { name }
    }

    /// One column per family member, then "Everyone" for untagged calendars.
    private var personColumns: [Column] {
        let groups = Dictionary(grouping: upcoming) { $0.person ?? "Everyone" }
        let people = model.vault.people.filter { groups[$0] != nil }
        let order = people + (groups["Everyone"] == nil ? [] : ["Everyone"])
        return order.map { Column(name: $0, events: groups[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    TimelineView(.everyMinute) { context in
                        VStack(alignment: .leading, spacing: 4) {
                            // The brand's display serif: New York, the system's own.
                            Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                                .accessibilityIdentifier("board.date")
                            Text(context.date, format: .dateTime.hour().minute())
                                .font(.title)
                                .accessibilityIdentifier("board.time")
                        }
                        .accessibilityElement(children: .combine)
                    }

                    if !calendarOn {
                        EmptyState(
                            title: "Calendars are off",
                            systemImage: "calendar.badge.exclamationmark",
                            message: "Turn them on in Settings, Connections, and the board fills in.")
                    } else {
                        if !model.clashes.isEmpty { clashCard }
                        if personColumns.isEmpty {
                            EmptyState(title: "Nothing on today or tomorrow", systemImage: "sun.max",
                                       message: "Enjoy it.")
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)],
                                  alignment: .leading, spacing: 16) {
                            ForEach(personColumns) { column in
                                PersonCard(name: column.name, events: column.events)
                            }
                        }
                    }

                    if !reminders.isEmpty { remindersCard }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Board")
            #if os(iOS)
            .toolbar {
                Toggle(isOn: $keepAwake) {
                    Label("Keep screen on", systemImage: keepAwake ? "sun.max.fill" : "sun.max")
                }
                .toggleStyle(.button)
            }
            .onChange(of: keepAwake) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            #endif
            .task { reminders = await model.openReminderItems() }
            .refreshable {
                await model.refresh()
                reminders = await model.openReminderItems()
            }
        }
    }

    private var clashCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Clashes")
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
            }
            .font(.title2.bold())
            ForEach(model.clashes) { clash in
                Text("\(clash.person): \(clash.first.title) overlaps \(clash.second.title)")
                    .font(.title3)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var remindersCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Reminders", systemImage: "checklist").font(.title2.bold())
            ForEach(reminders.prefix(12)) { item in
                Text("• \(item.title)").font(.title3)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct PersonCard: View {
    let name: String
    let events: [FamilyEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(name).font(.title2.bold())
            ForEach(events) { event in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Group {
                        if event.isAllDay {
                            Text("All day")
                        } else if Calendar.current.isDateInToday(event.start) {
                            Text(event.start, format: .dateTime.hour().minute())
                        } else {
                            Text(event.start, format: .dateTime.weekday(.abbreviated).hour().minute())
                        }
                    }
                    .font(.title3.monospacedDigit())
                    Text(event.title).font(.title3)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }
}
