import InglenookCore
import SwiftUI

// Check-ins on screen: "Still to do today" on Today, answering one, adding and editing them in
// Settings, and each one's History. Plain code, no brain.

/// The section at the top of Today. Absent when nothing is due today.
struct CheckInSection: View {
    @Environment(AppModel.self) private var model
    /// The check-in whose sheet is open. Held by Today: a sheet on a section inside a list doesn't present.
    @Binding var open: CheckIn?

    var body: some View {
        let due = model.checkInsToday
        if !due.isEmpty {
            Section {
                ForEach(due) { checkIn in
                    CheckInRow(checkIn: checkIn) { open = checkIn }
                }
            } header: {
                SectionHeader("Still to do today")
            } footer: {
                if let line = model.checkInsTodayLine { FooterText(line) }
            }
        }
    }
}

struct CheckInRow: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn
    let onOpen: () -> Void

    var body: some View {
        let state = model.checkInState(checkIn)
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Image(systemName: CheckInText.symbol(state))
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.checkInTitle(checkIn)).foregroundStyle(Color.primary)
                        if let step = model.checkInStepLine(checkIn) {
                            Text("Now: \(step)").font(.footnote.weight(.semibold)).foregroundStyle(Color.primary)
                        }
                        Text(CheckInText.status(state, checkIn: checkIn)).font(.footnote).foregroundStyle(Color.primary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the answers and history")

            if case .waiting = state {
                Button("Done") { Task { await model.completeStep(checkIn) } }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Done: \(model.checkInStepLine(checkIn) ?? model.checkInTitle(checkIn))")
            }
        }
    }
}

/// Answering a check-in, or seeing when it was done with Undo. Tapping a done row doesn't untick it.
struct CheckInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let checkIn: CheckIn
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                let state = model.checkInState(checkIn)
                Section {
                    Text(model.checkInTitle(checkIn)).font(.headline)
                    Text(CheckInText.status(state, checkIn: checkIn))
                }
                switch state {
                case .waiting:
                    if let current = model.vault.checkInLog.currentStep(of: checkIn, now: Date(), calendar: .current) {
                        Section {
                            ForEach(Array(checkIn.routineSteps.enumerated()), id: \.offset) { index, step in
                                Label(step, systemImage: index < current ? "checkmark.circle.fill"
                                                         : index == current ? "circle.inset.filled" : "circle")
                                    .accessibilityLabel(step + (index < current ? ", done" : index == current ? ", now" : ""))
                            }
                        } header: {
                            SectionHeader("Steps")
                        }
                    }
                    Section {
                        Button(model.checkInStepLine(checkIn).map { "Done: \($0)" } ?? "Done") {
                            Task {
                                if let problem = await model.completeStep(checkIn) {
                                    self.problem = problem
                                } else if case .done = model.checkInState(checkIn) {
                                    dismiss()
                                }
                            }
                        }
                    }
                    Section {
                        Button("In 10 minutes") { answer(.later(until: Date().addingTimeInterval(10 * 60))) }
                        Button("In 30 minutes") { answer(.later(until: Date().addingTimeInterval(30 * 60))) }
                        Button("In 1 hour") { answer(.later(until: Date().addingTimeInterval(60 * 60))) }
                        if let after = model.afterNextEvent() {
                            Button("After my next event, at \(after.formatted(date: .omitted, time: .shortened))") {
                                answer(.later(until: after))
                            }
                        }
                    } header: {
                        SectionHeader("Ask me later")
                    }
                    Section {
                        Button("Skip today") { answer(.skip(at: Date())) }
                    }
                case .done, .skipped:
                    Section {
                        Button("Undo") {
                            Task {
                                await model.undoCheckIn(checkIn)
                                dismiss()
                            }
                        }
                    } footer: {
                        FooterText("Goes back to waiting, and Inglenook asks again.")
                    }
                case .notMarked, .notDue:
                    EmptyView()
                }
                Section {
                    NavigationLink("History") { CheckInHistoryView(checkIn: checkIn) }
                }
            }
            .navigationTitle("Check-in")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .alert("Not recorded", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: {
                Text(problem ?? "")
            }
        }
    }

    private func answer(_ answer: CheckInAnswer) {
        Task {
            if let problem = await model.answer(answer, for: checkIn) {
                self.problem = problem
            } else {
                dismiss()
            }
        }
    }
}

/// Settings, Check-ins: the list, with add, edit and delete.
struct CheckInsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: CheckIn?

    var body: some View {
        List {
            if model.checkIns.isEmpty {
                EmptyState(title: "No check-ins", systemImage: "checkmark.circle",
                           message: "A check-in asks whether something has been done, on the days you choose.")
            }
            Section {
                ForEach(model.checkIns) { checkIn in
                    Button {
                        editing = checkIn
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.checkInTitle(checkIn)).foregroundStyle(Color.primary)
                            Text(CheckInText.schedule(checkIn)).font(.footnote).foregroundStyle(Color.primary)
                        }
                    }
                }
                .onDelete { offsets in
                    let gone = offsets.map { model.checkIns[$0] }
                    Task { for checkIn in gone { await model.deleteCheckIn(checkIn) } }
                }
            } footer: {
                FooterText("Kept in the vault on this device. Deleting a check-in deletes its history.")
            }
        }
        .navigationTitle("Check-ins")
        .toolbar {
            Button {
                editing = CheckIn(subject: .own(question: ""), start: 8 * 60, lastAsk: 11 * 60, created: Date())
            } label: {
                Label("Add a check-in", systemImage: "plus")
            }
        }
        .sheet(item: $editing) { checkIn in CheckInEditor(checkIn: checkIn) }
    }
}

struct CheckInEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var question: String
    @State private var person: String
    @State private var weekdays: Set<Int>
    @State private var start: Date
    @State private var last: Date
    @State private var keepAsking: Bool
    @State private var gap: Int
    @State private var maxTries: Int
    @State private var isMedication: Bool
    @State private var routine: [String]
    private let original: CheckIn
    private let isNew: Bool

    init(checkIn: CheckIn) {
        original = checkIn
        if case .own(let text) = checkIn.subject {
            _question = State(initialValue: text)
            isNew = text.isEmpty
        } else {
            _question = State(initialValue: "")
            isNew = false
        }
        _person = State(initialValue: checkIn.person ?? "")
        _weekdays = State(initialValue: checkIn.weekdays)
        _start = State(initialValue: Self.date(checkIn.start))
        _last = State(initialValue: Self.date(checkIn.lastAsk))
        _keepAsking = State(initialValue: checkIn.keepAsking)
        _gap = State(initialValue: checkIn.gap)
        _maxTries = State(initialValue: checkIn.maxTries)
        _isMedication = State(initialValue: checkIn.isMedication)
        _routine = State(initialValue: checkIn.routineSteps)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if case .reminder = original.subject {
                        Text(model.checkInTitle(original))
                    } else {
                        TextField("Question, such as Have you taken your morning medication?", text: $question, axis: .vertical)
                    }
                    if !model.vault.people.isEmpty {
                        Picker("Whose", selection: $person) {
                            Text("No one in particular").tag("")
                            ForEach(model.vault.people, id: \.self) { Text($0).tag($0) }
                        }
                    }
                }

                Section {
                    ForEach(Self.weekdayOrder, id: \.self) { weekday in
                        Toggle(Calendar.current.weekdaySymbols[weekday - 1], isOn: Binding(
                            get: { weekdays.contains(weekday) },
                            set: { on in if on { weekdays.insert(weekday) } else { weekdays.remove(weekday) } }))
                    }
                } header: {
                    SectionHeader("Days")
                }

                Section {
                    DatePicker("First ask", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Last ask", selection: $last, in: start..., displayedComponents: .hourAndMinute)
                    Toggle("Keep asking until answered", isOn: $keepAsking)
                    if keepAsking {
                        Stepper("Every \(gap) minutes", value: $gap, in: CheckInPlanner.shortestGap...120, step: 5)
                        Stepper("At most \(maxTries) times a day", value: $maxTries, in: 1...20)
                    }
                } footer: {
                    FooterText("After the last ask, an unanswered check-in is Not marked. Tomorrow starts clean.")
                }

                if case .own = original.subject {
                    Section {
                        ForEach(routine.indices, id: \.self) { index in
                            TextField("Step \(index + 1)", text: $routine[index])
                        }
                        .onDelete { routine.remove(atOffsets: $0) }
                        Button("Add a step") { routine.append("") }
                    } header: {
                        SectionHeader("Steps")
                    } footer: {
                        FooterText("Optional. A routine, such as Medication, Breakfast, Teeth, shows one step at a time and is done when the last one is.")
                    }
                }

                Section {
                    Toggle("This is medication", isOn: $isMedication)
                } footer: {
                    FooterText("A medication check-in can't be marked done twice in a day. Inglenook records it and never advises on a dose.")
                }

                Section {
                    EmptyView()
                } footer: {
                    FooterText(lockScreenNote)
                }
            }
            .navigationTitle(isNew ? "New check-in" : "Check-in")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!canSave)
                }
            }
        }
    }

    private var canSave: Bool {
        if case .reminder = original.subject { return !weekdays.isEmpty }
        return !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !weekdays.isEmpty
    }

    private var lockScreenNote: String {
        switch model.vault.lockScreenSettings.level {
        case .details: "On the lock screen it shows the question and whose it is, as your briefing level allows."
        case .summary, .off: "On the lock screen it says only that a check-in is waiting, as your briefing level allows."
        }
    }

    private func save() {
        var checkIn = original
        if case .own = original.subject {
            checkIn.subject = .own(question: question.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let saved = CheckIn(id: checkIn.id, subject: checkIn.subject, person: person.isEmpty ? nil : person,
                            weekdays: weekdays, start: Self.minutes(start), lastAsk: Self.minutes(last), gap: gap,
                            maxTries: maxTries, keepAsking: keepAsking, steps: checkIn.steps,
                            shrinkingGap: checkIn.shrinkingGap, isMedication: isMedication, created: checkIn.created,
                            routine: routine)
        Task {
            await model.saveCheckIn(saved)
            dismiss()
        }
    }

    /// Monday first, as in the UK.
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    static func minutes(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// One check-in's record: a month in symbols, the last 14 due days, one line of fact, and export.
struct CheckInHistoryView: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn
    @State private var correcting: CheckInEntry?

    var body: some View {
        let recent = CheckInPatterns.recent(checkIn, log: model.vault.checkInLog)
        List {
            Section {
                CheckInMonthGrid(checkIn: checkIn)
                if let fact = CheckInPatterns.fact(checkIn, log: model.vault.checkInLog, calendar: .current) {
                    Text(fact)
                }
            } footer: {
                FooterText("Filled: done. Dash: skipped. Dotted: not marked. Empty: not due.")
            }

            Section {
                if recent.isEmpty { Text("Nothing recorded yet") }
                ForEach(recent, id: \.day) { entry in
                    Button {
                        correcting = entry
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CheckInText.day(entry.day)).foregroundStyle(Color.primary)
                            Text(CheckInText.entry(entry)).font(.footnote).foregroundStyle(Color.primary)
                        }
                    }
                    .disabled(entry.day == CheckInPlanner.stamp(Date(), .current))
                    .accessibilityHint("Correct this day")
                }
            } header: {
                SectionHeader("Last \(CheckInPatterns.recentDays) due days")
            }

            Section {
                ShareLink(item: CheckInExport.csv(checkIn, title: model.checkInTitle(checkIn), log: model.vault.checkInLog,
                                                  calendar: .current),
                          preview: SharePreview("Check-in history")) {
                    Label("Export as CSV", systemImage: "square.and.arrow.up")
                        // Takes the row's whole width, so it wraps rather than clips at large text
                        // sizes. On iPad it was drawn at its default width and clipped there.
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } footer: {
                FooterText("Leaves Inglenook only if you share it.")
            }
        }
        .navigationTitle("History")
        .sheet(item: Binding(get: { correcting.map(DayToCorrect.init) }, set: { correcting = $0?.entry })) { item in
            CheckInCorrection(checkIn: checkIn, entry: item.entry)
        }
    }

    private struct DayToCorrect: Identifiable {
        let entry: CheckInEntry
        var id: String { entry.day }
    }
}

/// Correcting a past day: "I did this" with a time, or "I missed this".
struct CheckInCorrection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let checkIn: CheckIn
    let entry: CheckInEntry
    @State private var time: Date

    init(checkIn: CheckIn, entry: CheckInEntry) {
        self.checkIn = checkIn
        self.entry = entry
        let day = CheckInText.date(entry.day) ?? Date()
        let fallback = Calendar.current.date(bySettingHour: checkIn.start / 60, minute: checkIn.start % 60, second: 0,
                                             of: day) ?? day
        _time = State(initialValue: entry.at ?? fallback)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Done at", selection: $time, displayedComponents: .hourAndMinute)
                    Button("I did this") { save(doneAt: onTheDay(time)) }
                }
                Section {
                    Button("I missed this") { save(doneAt: nil) }
                } footer: {
                    FooterText("Shows as Added later.")
                }
            }
            .navigationTitle(CheckInText.day(entry.day))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    /// The picked time on the entry's own day.
    private func onTheDay(_ time: Date) -> Date {
        let day = CheckInText.date(entry.day) ?? Date()
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    private func save(doneAt: Date?) {
        guard let day = CheckInText.date(entry.day) else { return }
        Task {
            await model.correctCheckIn(checkIn, day: day, doneAt: doneAt)
            dismiss()
        }
    }
}

/// This month in symbols, one per day, Monday first.
struct CheckInMonthGrid: View {
    @Environment(AppModel.self) private var model
    let checkIn: CheckIn

    var body: some View {
        let calendar = Calendar.current
        let now = Date()
        let interval = calendar.dateInterval(of: .month, for: now)
        let first = interval?.start ?? now
        let count = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        // Monday is the first column: blanks before the 1st.
        let lead = (calendar.component(.weekday, from: first) + 5) % 7
        let days = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        let states = days.filter { calendar.startOfDay(for: $0) <= calendar.startOfDay(for: now) }
            .map { model.vault.checkInLog.state(of: checkIn, on: $0, now: now, calendar: calendar) }

        VStack(alignment: .leading, spacing: 8) {
            Text(now.formatted(.dateTime.month(.wide).year())).font(.headline)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach(days, id: \.self) { day in
                    let state = model.vault.checkInLog.state(of: checkIn, on: day, now: now, calendar: calendar)
                    let future = calendar.startOfDay(for: day) > calendar.startOfDay(for: now)
                    Image(systemName: future ? "circle" : CheckInText.symbol(state))
                        .foregroundStyle(.tint)
                        .opacity(future || state == .notDue ? 0.35 : 1)
                        // Grows with the text size, so rows never overlap.
                        .frame(minHeight: 24)
                }
            }
            // The line below says the same in words, for VoiceOver and at a glance.
            .accessibilityHidden(true)
            Text(CheckInText.monthSummary(states))
        }
        .padding(.vertical, 4)
    }
}

/// The words and symbols for a check-in's state, in one place.
enum CheckInText {
    static func symbol(_ state: CheckInState) -> String {
        switch state {
        case .done: "checkmark.circle.fill"
        case .skipped: "minus.circle"
        case .notMarked: "circle.dotted"
        case .waiting: "circle"
        case .notDue: "circle"
        }
    }

    static func status(_ state: CheckInState, checkIn: CheckIn) -> String {
        switch state {
        case .done(let at): at.map { "Done at \(time($0))" } ?? "Done"
        case .skipped(let at): at.map { "Skipped at \(time($0))" } ?? "Skipped"
        case .notMarked: "Not marked"
        case .notDue: "Not due"
        case .waiting(let later):
            if let later, later > Date() { "Asks again at \(time(later))" } else { "Asks from \(clock(checkIn.start)) to \(clock(checkIn.lastAsk))" }
        }
    }

    /// "This month so far: 6 done, 1 skipped, 2 not marked".
    static func monthSummary(_ states: [CheckInState]) -> String {
        var done = 0, skipped = 0, notMarked = 0
        for state in states {
            switch state {
            case .done: done += 1
            case .skipped: skipped += 1
            case .notMarked: notMarked += 1
            case .waiting, .notDue: break
            }
        }
        return "This month so far: \(done) done, \(skipped) skipped, \(notMarked) not marked"
    }

    static func entry(_ entry: CheckInEntry) -> String {
        var text: String
        switch entry.outcome {
        case .done: text = entry.at.map { "Done at \(time($0))" } ?? "Done"
        case .skipped: text = entry.at.map { "Skipped at \(time($0))" } ?? "Skipped"
        case .notMarked: text = "Not marked"
        }
        if entry.asks > 0 { text += ", asked \(entry.asks == 1 ? "once" : "\(entry.asks) times")" }
        if entry.putOffs > 0 { text += ", put off \(entry.putOffs == 1 ? "once" : "\(entry.putOffs) times")" }
        if entry.addedLater { text += ". Added later" }
        return text
    }

    static func schedule(_ checkIn: CheckIn) -> String {
        let days: String
        switch checkIn.weekdays {
        case Set(1...7): days = "Every day"
        case Set(2...6): days = "Weekdays"
        default:
            days = CheckInEditor.weekdayOrder.filter(checkIn.weekdays.contains)
                .map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
        }
        return "\(days), \(clock(checkIn.start)) to \(clock(checkIn.lastAsk))" + (checkIn.keepAsking ? ", keeps asking" : "")
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    static func clock(_ minutes: Int) -> String { time(CheckInEditor.date(minutes)) }

    static func date(_ stamp: String) -> Date? {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func day(_ stamp: String) -> String {
        date(stamp)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? stamp
    }
}

/// A section header at full contrast: iOS's own header grey only nearly passes the audit.
struct SectionHeader: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(Color.primary) }
}
