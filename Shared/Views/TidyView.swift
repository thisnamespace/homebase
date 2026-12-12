import InglenookCore
import SwiftUI

/// Duplicate events, unused calendars, old completed reminders and empty lists, found on the device.
/// The person picks what goes; nothing is chosen for them. What the scan found is held here only while
/// the screen is open (rule 6).
struct TidyView: View {
    @Environment(AppModel.self) private var model
    @State private var library: TidyLibrary?
    @State private var findings: TidyFindings?
    @State private var before: TidyCounts?
    @State private var chosen: Set<String> = []
    @State private var asking: Batch?
    @State private var working = false
    @State private var result: String?

    /// One kind of delete, saved with one commit.
    enum Batch: String, Identifiable {
        case events = "calendar.deleteMany"
        case calendars = "calendar.deleteCalendars"
        case reminders = "reminders.deleteMany"
        case lists = "reminders.deleteLists"
        var id: String { rawValue }
        var nouns: (String, String) {
            switch self {
            case .events: ("event", "events")
            case .calendars: ("calendar", "calendars")
            case .reminders: ("reminder", "reminders")
            case .lists: ("list", "lists")
            }
        }
    }

    var body: some View {
        Form {
            if !model.sources.calendarAllowed && !model.sources.remindersAllowed {
                EmptyState(title: "Nothing to look through", systemImage: "calendar",
                           message: "Turn on Calendars or Reminders in Connections, and allow full access when iOS asks.")
            } else if let findings, let library {
                found(findings, library: library)
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking through your calendars and reminders")
                }
            }
        }
        .navigationTitle("Tidy")
        .task { await scan() }
        .confirmationDialog(asking.map(question) ?? "", isPresented: Binding(
            get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { batch in
            Button(label(batch), role: .destructive) { Task { await run(batch) } }
        } message: { batch in
            Text(warning(batch))
        }
    }

    @ViewBuilder
    private func found(_ findings: TidyFindings, library: TidyLibrary) -> some View {
        Section {
            counts(findings.counts)
            if let result { Text(result) }
        } header: {
            Text(before == nil ? "On this device" : "Now").foregroundStyle(Color.primary)
        } footer: {
            if let before { FooterText("Before: " + summary(before)) }
        }

        if findings.isEmpty {
            EmptyState(title: "Nothing to tidy", systemImage: "checkmark.circle",
                       message: "No duplicate events, unused calendars, reminders ticked off over a year ago or empty lists.")
        }

        if !findings.duplicates.isEmpty {
            Section {
                selectAll(findings.duplicateExtras.map(\.id))
                ForEach(findings.duplicates) { set in
                    Toggle(isOn: binding(for: set.extras.map(\.id))) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(set.kept.title.isEmpty ? "Untitled" : set.kept.title)
                            Text(when(set.kept) + ". Keeps the one in " + calendarTitle(set.kept.calendarID, library)).font(.footnote)
                        }
                    }
                }
                deleteButton(.events, ids: findings.duplicateExtras.map(\.id), allowed: canWrite(.calendar))
            } header: {
                Text("Duplicate events: \(findings.duplicateExtras.count)").foregroundStyle(Color.primary)
            } footer: {
                FooterText("The same title at the same times. Repeating events, and events in read-only, subscribed or birthday calendars, are left alone.")
            }
        }

        if !findings.staleCalendars.isEmpty {
            Section {
                ForEach(findings.staleCalendars) { calendar in
                    Toggle(isOn: binding(for: [calendar.id])) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(calendar.title)
                            Text(calendar.isSubscribed ? "Subscribed, \(calendar.accountTitle)" : calendar.accountTitle).font(.footnote)
                        }
                    }
                }
                deleteButton(.calendars, ids: findings.staleCalendars.map(\.id), allowed: canWrite(.calendar))
            } header: {
                Text("Unused calendars: \(findings.staleCalendars.count)").foregroundStyle(Color.primary)
            } footer: {
                FooterText("Nothing in them from a year ago to a year ahead. Your default calendar and each account's last calendar stay. If iOS won't remove a subscribed calendar, Inglenook shows you where to do it.")
            }
        }

        if !findings.oldReminders.isEmpty {
            Section {
                selectAll(findings.oldReminders.map(\.id))
                ForEach(findings.oldReminders) { reminder in
                    Toggle(isOn: binding(for: [reminder.id])) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reminder.title.isEmpty ? "Untitled" : reminder.title)
                            Text(completedText(reminder, library)).font(.footnote)
                        }
                    }
                }
                deleteButton(.reminders, ids: findings.oldReminders.map(\.id), allowed: canWrite(.reminders))
            } header: {
                Text("Ticked off over a year ago: \(findings.oldReminders.count)").foregroundStyle(Color.primary)
            } footer: {
                FooterText("Repeating reminders and read-only lists are left alone. A shared list changes for everyone in it.")
            }
        }

        if !findings.emptyLists.isEmpty {
            Section {
                ForEach(findings.emptyLists) { list in
                    Toggle(isOn: binding(for: [list.id])) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(list.title)
                            Text(list.accountTitle).font(.footnote)
                        }
                    }
                }
                deleteButton(.lists, ids: findings.emptyLists.map(\.id), allowed: canWrite(.reminders))
            } header: {
                Text("Empty lists: \(findings.emptyLists.count)").foregroundStyle(Color.primary)
            } footer: {
                FooterText("No reminders in them, open or ticked off. Your default list and each account's last list stay. A shared list goes for everyone in it.")
            }
        }

        if !canWrite(.calendar) || !canWrite(.reminders) {
            Section {
                FooterText("To delete, set Calendars or Reminders to Read and write in Connections.")
            }
        }
    }

    private func counts(_ counts: TidyCounts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.sources.calendarAllowed {
                Text(TidyRules.count(counts.events, "event", "events") + " from a year ago to a year ahead")
                Text(TidyRules.count(counts.calendars, "calendar", "calendars"))
            }
            if model.sources.remindersAllowed {
                Text(TidyRules.count(counts.completedReminders, "reminder", "reminders") + " ticked off")
                Text(TidyRules.count(counts.lists, "list", "lists"))
            }
        }
    }

    private func summary(_ counts: TidyCounts) -> String {
        var parts: [String] = []
        if model.sources.calendarAllowed {
            parts += [TidyRules.count(counts.events, "event", "events"), TidyRules.count(counts.calendars, "calendar", "calendars")]
        }
        if model.sources.remindersAllowed {
            parts += [TidyRules.count(counts.completedReminders, "reminder", "reminders") + " ticked off",
                      TidyRules.count(counts.lists, "list", "lists")]
        }
        return parts.joined(separator: ", ") + "."
    }

    private func deleteButton(_ batch: Batch, ids: [String], allowed: Bool) -> some View {
        let count = chosen.intersection(ids).count
        return Button(label(batch, count: count), role: .destructive) { asking = batch }
            .disabled(count == 0 || working || !allowed)
    }

    private func label(_ batch: Batch) -> String { label(batch, count: picked(batch).count) }

    private func label(_ batch: Batch, count: Int) -> String {
        "Delete " + TidyRules.count(count, batch.nouns.0, batch.nouns.1)
    }

    private func question(_ batch: Batch) -> String { label(batch) + "?" }

    private func warning(_ batch: Batch) -> String {
        switch batch {
        case .events, .reminders: "They go from every device signed in to the same account. Inglenook can't bring them back."
        case .calendars, .lists: "They go from every device signed in to the same account."
        }
    }

    /// The ids chosen in this batch's section, as they are now.
    private func picked(_ batch: Batch) -> [String] {
        guard let findings else { return [] }
        let ids: [String] = switch batch {
        case .events: findings.duplicateExtras.map(\.id)
        case .calendars: findings.staleCalendars.map(\.id)
        case .reminders: findings.oldReminders.map(\.id)
        case .lists: findings.emptyLists.map(\.id)
        }
        return ids.filter { chosen.contains($0) }
    }

    private func run(_ batch: Batch) async {
        let ids = picked(batch)
        guard !ids.isEmpty else { return }
        working = true
        if before == nil { before = findings?.counts }
        result = await model.tidy(batch.rawValue, ids: ids)
        chosen.subtract(ids)
        await scan()
        working = false
    }

    private func scan() async {
        let read = await model.sources.tidyLibrary()
        library = read
        findings = TidyRules.findings(in: read, now: Date())
        let offered = Set((findings?.duplicateExtras.map(\.id) ?? []) + (findings?.staleCalendars.map(\.id) ?? [])
                          + (findings?.oldReminders.map(\.id) ?? []) + (findings?.emptyLists.map(\.id) ?? []))
        chosen.formIntersection(offered)
    }

    private func canWrite(_ id: ConnectorID) -> Bool { model.vault.policy.allows(.write, on: id) }

    private func selectAll(_ ids: [String]) -> some View {
        let all = Set(ids).isSubset(of: chosen)
        return Button(all ? "Choose none" : "Choose all") {
            if all { chosen.subtract(ids) } else { chosen.formUnion(ids) }
        }
    }

    private func binding(for ids: [String]) -> Binding<Bool> {
        Binding(
            get: { !ids.isEmpty && Set(ids).isSubset(of: chosen) },
            set: { on in if on { chosen.formUnion(ids) } else { chosen.subtract(ids) } })
    }

    private func calendarTitle(_ id: String, _ library: TidyLibrary) -> String {
        library.calendars.first { $0.id == id }?.title ?? "a calendar"
    }

    private func when(_ event: TidyEvent) -> String {
        event.isAllDay
            ? event.start.formatted(date: .abbreviated, time: .omitted) + ", all day"
            : event.start.formatted(date: .abbreviated, time: .shortened)
    }

    private func completedText(_ reminder: TidyReminder, _ library: TidyLibrary) -> String {
        let list = library.lists.first { $0.id == reminder.listID }?.title ?? "a list"
        let date = reminder.completed.map { ", ticked off " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""
        return list + date
    }
}
