import HomebaseCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var message: String?

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }

    var body: some View {
        NavigationStack {
            List {
                if !model.pending.isEmpty {
                    Section("Waiting for you") {
                        ForEach(model.pending) { item in
                            PendingRow(item: item) { message = $0 }
                        }
                    }
                }

                if !model.clashes.isEmpty {
                    Section("Clashes") {
                        ForEach(model.clashes) { clash in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(clash.person).font(.headline)
                                Text("\(clash.first.title) overlaps \(clash.second.title)")
                                Text(clash.second.start, format: .dateTime.weekday(.wide).hour().minute())
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }

                if calendarOn {
                    ForEach(days, id: \.self) { day in
                        Section(day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                            let list = model.events.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
                            if list.isEmpty {
                                Text("Nothing on").foregroundStyle(.secondary)
                            }
                            ForEach(list) { event in EventRow(event: event) }
                        }
                    }
                } else {
                    Section {
                        ContentUnavailableView(
                            "Calendars are off",
                            systemImage: "calendar.badge.exclamationmark",
                            description: Text("Turn them on in Settings, Connections. Homebase reads them on this device only."))
                    }
                }
            }
            .navigationTitle("Today")
            .refreshable { await model.refresh() }
            .alert("Done", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    private var days: [Date] {
        let start = Calendar.current.startOfDay(for: Date())
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }
}

struct EventRow: View {
    let event: FamilyEvent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Group {
                if event.isAllDay {
                    Text("All day")
                } else {
                    Text(event.start, format: .dateTime.hour().minute())
                }
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(minWidth: 56, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                if let person = event.person {
                    Text(person).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PendingRow: View {
    @Environment(AppModel.self) private var model
    let item: AppModel.PendingAction
    let onResult: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.summary)
            if let skill = item.fromSkill {
                Text("From skill: \(skill)").font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Button("Confirm") { onResult(model.confirm(item)) }
                    .buttonStyle(.borderedProminent)
                Button("Skip", role: .cancel) { model.skip(item) }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }
}
