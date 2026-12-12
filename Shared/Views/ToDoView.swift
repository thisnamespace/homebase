import InglenookCore
import SwiftUI

/// What the reminder form starts from, wrapped so a sheet can be presented for it.
struct ReminderSeed: Identifiable {
    let id = UUID()
    /// Nil for a new reminder.
    var existing: FamilyReminder?
    /// For a new reminder: whose list to offer first.
    var person: String?
    /// For a new reminder from Siri: what was said, and how often it repeats.
    var title: String?
    var repeats: ReminderRepeat?
}

/// Reminders and chores, read from the device's Reminders and sorted by when they are due.
/// Everything here is the user's own action: no brain, nothing to confirm.
struct ToDoView: View {
    @Environment(AppModel.self) private var model
    /// Goes up each time Find is chosen from the menu or with Command-F.
    var findRequest = 0
    @State private var person: String?
    @State private var seed: ReminderSeed?
    @State private var error: String?
    @State private var search = ""
    @State private var findHandled = 0
    @FocusState private var searchFocused: Bool

    /// The board's sections with only the reminders that match the search, by title or by whose they are.
    private func matching(_ sections: [ToDoBoard.Section]) -> [ToDoBoard.Section] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return sections }
        return sections.compactMap { section in
            var section = section
            section.items = section.items.filter {
                $0.title.localizedStandardContains(query) || ($0.person ?? $0.listTitle).localizedStandardContains(query)
            }
            return section.items.isEmpty ? nil : section
        }
    }

    var body: some View {
        let filters = ToDoBoardBuilder.filters(people: model.vault.people, reminders: model.reminders)
        // A filter that no longer applies, such as after the last of someone's reminders is done, falls back to All.
        let shown = person.flatMap { filters.contains($0) ? $0 : nil }
        let board = model.toDoBoard(for: shown)
        let sections = matching(board.sections)

        NavigationStack {
            List {
                if !model.remindersOn {
                    Section {
                        EmptyState(
                            title: "Reminders are off",
                            systemImage: "checklist",
                            message: "Turn them on in Settings, Connections. Inglenook reads them on this device only.")
                    }
                } else {
                    if !board.sections.isEmpty || !search.isEmpty {
                        Section { searchField }
                    }

                    if !filters.isEmpty {
                        Section {
                            Picker("Show", selection: Binding(get: { shown }, set: { person = $0 })) {
                                Text("All").tag(String?.none)
                                ForEach(filters, id: \.self) { name in
                                    Text(name).tag(String?.some(name))
                                }
                            }
                        }
                    }

                    if board.sections.isEmpty {
                        Section {
                            EmptyState(
                                title: "Nothing to do",
                                systemImage: "checkmark.circle",
                                message: model.canWriteReminders
                                    ? "Add a reminder or a chore with the plus button."
                                    : "Reminders you add in Apple's Reminders app show here.")
                        }
                    }

                    if !board.sections.isEmpty && sections.isEmpty {
                        Section {
                            EmptyState(title: "No matches", systemImage: "magnifyingglass",
                                       message: "No reminder or chore matches \u{201C}\(search)\u{201D}.")
                        }
                    }

                    ForEach(sections) { section in
                        Section(section.kind.title) {
                            ForEach(section.items) { reminder in
                                ReminderRow(
                                    reminder: reminder,
                                    onEdit: { seed = ReminderSeed(existing: reminder) },
                                    onError: { error = $0 })
                            }
                        }
                    }

                    if !model.canWriteReminders {
                        Section {
                            Label("Reminders are set to read only in Inglenook, so nothing can be added or ticked off here. Change it in Settings, Connections.",
                                  systemImage: "lock")
                        }
                    }
                }
            }
            .navigationTitle("To do")
            .toolbar {
                if model.canWriteReminders {
                    Button {
                        seed = ReminderSeed(person: shown == ToDoBoardBuilder.everyone ? nil : shown)
                    } label: {
                        Label("Add reminder", systemImage: "plus")
                    }
                    .keyboardShortcut("n")
                }
            }
            .sheet(item: $seed) { seed in
                ReminderEditorView(seed: seed)
            }
            .refreshable { await model.refreshReminders() }
            // Find from the menu, or Command-F, puts the cursor in the search field. The view may be
            // new, so look at the first value too, and act on each request once.
            .onChange(of: findRequest, initial: true) { _, request in
                guard request != findHandled else { return }
                findHandled = request
                searchFocused = true
            }
            // From Siri's "Add a chore". The form opens filled in; nothing is saved until you tap Add.
            .onChange(of: IntentInbox.shared.pendingChore, initial: true) { _, chore in
                guard let chore else { return }
                IntentInbox.shared.pendingChore = nil
                if model.canWriteReminders {
                    seed = ReminderSeed(title: chore, repeats: .weekly)
                } else {
                    error = "Inglenook can't add reminders. Set Reminders to Read and write in Settings, Connections."
                }
            }
            .alert("That didn't work", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }
}

extension ToDoView {
    /// Inglenook's own field, not `.searchable`: the system's field clips its text at the largest
    /// sizes, and Apple's accessibility audit fails it (as with `EmptyState`).
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search", text: $search)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
        }
    }
}

/// One reminder: a circle to tick it off, its title, then when it's due, whose it is and how
/// often it repeats.
struct ReminderRow: View {
    @Environment(AppModel.self) private var model
    let reminder: FamilyReminder
    /// Set where tapping the title should open the form.
    var onEdit: (() -> Void)?
    let onError: (String) -> Void

    private var detail: String {
        var parts: [String] = []
        if let due = ToDoBoardBuilder.dueLabel(for: reminder, now: Date(), calendar: .current) { parts.append(due) }
        if let person = reminder.person {
            parts.append(person)
        } else if !reminder.listTitle.isEmpty {
            parts.append(reminder.listTitle)
        }
        if reminder.isChore { parts.append(reminder.repeats.label) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button(action: toggleDone) {
                Image(systemName: reminder.isDone ? "checkmark.circle.fill" : "circle")
                    .imageScale(.large)
                    .symbolEffect(.bounce, value: reminder.isDone)
            }
            .sensoryFeedback(trigger: reminder.isDone) { _, done in done ? .success : nil }
            .buttonStyle(.borderless)
            .disabled(!model.canWriteReminders)
            .accessibilityLabel(reminder.isDone ? "Mark \(reminder.title) as not done" : "Mark \(reminder.title) as done")

            if let onEdit, model.canWriteReminders, !reminder.isDone {
                Button(action: onEdit) { text }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens it to change")
            } else {
                text
            }
        }
        // Swipe right to tick off, as in Apple's Reminders.
        .swipeActions(edge: .leading) {
            if model.canWriteReminders {
                Button(reminder.isDone ? "Not done" : "Done", systemImage: reminder.isDone ? "circle" : "checkmark.circle",
                       action: toggleDone)
                    .tint(.accentColor)
            }
        }
        // No full swipe: deleting a chore removes every repeat of it.
        .swipeActions(allowsFullSwipe: false) {
            if model.canWriteReminders {
                Button("Delete", role: .destructive, action: delete)
            }
        }
        // The same actions as the swipes, for a long press or a right click.
        .contextMenu {
            if model.canWriteReminders {
                Button(reminder.isDone ? "Mark as not done" : "Mark as done",
                       systemImage: reminder.isDone ? "circle" : "checkmark.circle", action: toggleDone)
                if let onEdit, !reminder.isDone {
                    Button("Edit", systemImage: "pencil", action: onEdit)
                }
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            }
        }
    }

    private func toggleDone() {
        do { try model.setReminder(reminder, done: !reminder.isDone) } catch { onError(error.localizedDescription) }
    }

    private func delete() {
        do { try model.deleteReminder(reminder) } catch { onError(error.localizedDescription) }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(reminder.title)
                .strikethrough(reminder.isDone)
            if !detail.isEmpty {
                Text(detail).font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The form for a new reminder or chore, or for changing one.
struct ReminderEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let existing: FamilyReminder?
    let person: String?
    @State private var title: String
    @State private var hasDue: Bool
    @State private var hasTime: Bool
    @State private var due: Date
    @State private var repeats: ReminderRepeat
    @State private var listID: String
    @State private var error: String?

    init(seed: ReminderSeed) {
        existing = seed.existing
        person = seed.person
        _title = State(initialValue: seed.existing?.title ?? seed.title ?? "")
        _hasDue = State(initialValue: seed.existing?.due != nil)
        _hasTime = State(initialValue: seed.existing?.dueHasTime ?? false)
        _due = State(initialValue: seed.existing?.due ?? QuickEntry.nextHour(after: Date(), calendar: .current))
        _repeats = State(initialValue: seed.existing?.repeats ?? seed.repeats ?? .never)
        _listID = State(initialValue: seed.existing?.listID ?? "")
    }

    private var draft: ReminderDraft {
        ReminderDraft(title: title, due: hasDue ? due : nil, dueHasTime: hasDue && hasTime, repeats: repeats)
    }

    /// The usual choices, plus "Repeats" when this reminder already has a rule Inglenook doesn't offer.
    private var repeatChoices: [ReminderRepeat] {
        ReminderRepeat.choices + (existing?.repeats == .other ? [.other] : [])
    }

    var body: some View {
        let lists = model.sources.writableReminderLists()
        NavigationStack {
            Form {
                if !model.canWriteReminders {
                    Section {
                        Label("Reminders aren't set to read and write in Inglenook. Change it in Settings, Connections.",
                              systemImage: "lock")
                    }
                }

                Section {
                    TextField("Title", text: $title)
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue {
                        Toggle("At a time", isOn: $hasTime)
                        DatePicker("Due", selection: $due, displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                    }
                }

                Section {
                    Picker("Repeats", selection: $repeats) {
                        ForEach(repeatChoices, id: \.self) { choice in
                            Text(choice.label).tag(choice)
                        }
                    }
                    if repeats != .never && !hasDue {
                        Label("Something that repeats needs a first date.", systemImage: "exclamationmark.triangle")
                    }
                } footer: {
                    FooterText("A chore is a reminder that repeats.")
                }

                if !lists.isEmpty {
                    Section {
                        Picker("List", selection: $listID) {
                            ForEach(lists) { list in
                                Text(label(for: list)).tag(list.id)
                            }
                        }
                    } footer: {
                        FooterText("A list you share in Apple's Reminders app reaches the family through iCloud. Inglenook sends nothing itself.")
                    }
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.octagon") }
                }
            }
            .navigationTitle(existing == nil ? "New reminder" : "Reminder")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Add" : "Save") { save() }
                        .disabled(!model.canWriteReminders || !draft.problems.isEmpty)
                }
            }
            .onAppear {
                if listID.isEmpty {
                    listID = model.sources.reminderListID(forPerson: person, personTags: model.vault.personTags) ?? ""
                }
            }
            // Picking a repeat turns the date on, since a repeat needs one.
            .onChange(of: repeats) { _, new in
                if new != .never { hasDue = true }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }

    private func label(for list: DeviceSources.CalendarInfo) -> String {
        if let name = model.vault.personTags[list.id] { return "\(list.title) (\(name))" }
        return list.title
    }

    private func save() {
        do {
            _ = try model.saveReminder(draft, listID: listID.isEmpty ? nil : listID, id: existing?.id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
