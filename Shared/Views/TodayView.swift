import InglenookCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var message: String?
    @State private var editor: EditorSeed?
    @State private var capturing = false
    @State private var captureOff = false
    @State private var checkIn: CheckIn?
    @State private var now = Date()
    @State private var roughDay: RoughDayProposal?
    /// Set after each Confirm: success when it ran, a warning when it was refused or failed.
    @State private var confirmFeedback: ConfirmFeedback?
    /// The event waiting for its delete to be confirmed.
    @State private var deleting: FamilyEvent?

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }

    var body: some View {
        NavigationStack {
            List {
                CheckInSection(open: $checkIn)

                if !model.pending.isEmpty {
                    Section {
                        ForEach(model.pending) { item in
                            PendingRow(item: item) { result, refused in
                                confirmFeedback = ConfirmFeedback(refused: refused)
                                message = result
                            }
                        }
                    } header: {
                        // The ember dot: something is waiting for you. The words say it; the dot supports them.
                        HStack(spacing: 6) {
                            Circle().fill(Brand.ember).frame(width: 8, height: 8).accessibilityHidden(true)
                            Text("Waiting for you")
                        }
                    }
                }

                if !model.clashes.isEmpty {
                    Section("Clashes") {
                        ForEach(model.clashes) { clash in
                            VStack(alignment: .leading, spacing: 4) {
                                Label {
                                    Text(clash.person).font(.headline)
                                } icon: {
                                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
                                }
                                Text("\(clash.first.title) overlaps \(clash.second.title)")
                                Text(clash.second.start, format: .dateTime.weekday(.wide).hour().minute())
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }

                if !toDoNow.isEmpty {
                    Section("To do") {
                        ForEach(toDoNow.prefix(maxToDo)) { reminder in
                            ReminderRow(reminder: reminder, onError: { message = $0 })
                        }
                        if toDoNow.count > maxToDo {
                            Text("\(toDoNow.count - maxToDo) more in To do")
                                .contentTransition(.numericText())
                        }
                    }
                }

                if !model.roughDayProposal(now: now).isEmpty {
                    Section {
                        Button {
                            roughDay = model.roughDayProposal()
                        } label: {
                            Label("Rough day? Move things to tomorrow", systemImage: "arrow.uturn.forward")
                        }
                    }
                }

                if calendarOn {
                    ForEach(days, id: \.self) { day in
                        Section(day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                            let list = model.events.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
                            if list.isEmpty {
                                Text("Nothing on")
                            }
                            let nowAt = DayTimeline.nowIndex(list, day: day, now: now, calendar: .current)
                            ForEach(Array(list.enumerated()), id: \.element.id) { index, event in
                                if index == nowAt { NowLine(now: now) }
                                EventRow(event: event,
                                         countdown: DayTimeline.countdown(event, now: now, calendar: .current))
                                    .modifier(EventActions(event: event, canChange: model.canChange(event),
                                                           onEdit: { editor = EditorSeed(editing: event) },
                                                           onDelete: { deleting = event }))
                            }
                            if let nowAt, nowAt == list.count, !list.isEmpty { NowLine(now: now) }
                        }
                    }
                } else {
                    Section {
                        EmptyState(
                            title: "Calendars are off",
                            systemImage: "calendar.badge.exclamationmark",
                            message: "Turn them on in Settings, Connections. Inglenook reads them on this device only.")
                    }
                }
            }
            .navigationTitle("Today")
            // Moves the now line and the countdowns along while Today is on screen.
            .task {
                now = Date()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    now = Date()
                }
            }
            .toolbar {
                if model.captureOn {
                    Button {
                        capturing = true
                    } label: {
                        Label("Capture", systemImage: "text.viewfinder")
                    }
                }
                if calendarOn {
                    Button {
                        editor = EditorSeed(draft: model.blankDraft())
                    } label: {
                        Label("Add event", systemImage: "plus")
                    }
                    .keyboardShortcut("n")
                }
            }
            .sheet(item: $editor) { seed in
                EventEditorView(seed: seed)
            }
            .sheet(isPresented: $capturing) { CaptureView() }
            .sheet(item: $checkIn) { item in CheckInSheet(checkIn: item) }
            .sheet(item: $roughDay) { proposal in RoughDaySheet(proposal: proposal) }
            // "Read this in Inglenook": Capture picks the item up. If Capture is off, it is dropped unread.
            .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
                guard pending else { return }
                if model.captureOn {
                    capturing = true
                } else {
                    IntentInbox.shared.pendingCapture = nil
                    captureOff = true
                }
            }
            .alert("Capture is off", isPresented: $captureOff) {
                Button("OK") {}
            } message: {
                Text("Inglenook didn't read what you shared and hasn't kept it. To use Read this in Inglenook, turn on Capture in Settings, Connections.")
            }
            .refreshable { await model.refresh() }
            // Deleting always takes a second tap: shared calendars lose it on every device too.
            .confirmationDialog("Delete \(deleting?.title ?? "event")?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { event in
                Button("Delete event", role: .destructive) {
                    Task { message = await model.deleteEvent(event) }
                }
            } message: { event in
                Text("It goes from \(event.calendarTitle.isEmpty ? "its calendar" : event.calendarTitle), on every device that shares it. If it repeats, only this one goes.")
            }
            // Here, not on the row: the row leaves the list as soon as Confirm is tapped.
            .sensoryFeedback(trigger: confirmFeedback) { _, feedback in
                feedback.map { $0.refused ? .warning : .success }
            }
            .alert("Done", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    private let maxToDo = 5

    /// Overdue and due today, for everyone.
    private var toDoNow: [FamilyReminder] {
        let board = model.toDoBoard()
        return board.items(.overdue) + board.items(.today)
    }

    private var days: [Date] {
        let start = Calendar.current.startOfDay(for: Date())
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }
}

/// Edit and Delete on an event's row, by swipe and by long press or right click. Only for an event
/// Inglenook may change.
struct EventActions: ViewModifier {
    let event: FamilyEvent
    let canChange: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    func body(content: Content) -> some View {
        if canChange {
            content
                .swipeActions(allowsFullSwipe: false) {
                    // Red, without the destructive role, so the row stays put until the dialog is answered.
                    Button("Delete", action: onDelete).tint(.red)
                    Button("Edit", action: onEdit)
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil", action: onEdit)
                    Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                }
        } else {
            content
        }
    }
}

struct EventRow: View {
    let event: FamilyEvent
    /// In Ask, where an answer can span the week, the day goes above the time.
    var showsDay = false
    /// "In 25 minutes" or "On now", on Today's own day.
    var countdown: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                if showsDay {
                    Text(event.start, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                }
                if event.isAllDay {
                    Text("All day")
                } else {
                    Text(event.start, format: .dateTime.hour().minute())
                }
            }
            .font(.subheadline.monospacedDigit())
            .frame(minWidth: 56, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                if let person = event.person {
                    Text(person).font(.footnote)
                }
                if let countdown {
                    Text(countdown).font(.footnote.weight(.semibold))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The line for now in today's events, with the time.
struct NowLine: View {
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Text("Now, \(now.formatted(date: .omitted, time: .shortened))")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tint)
            Capsule().fill(.tint).frame(height: 2)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PendingRow: View {
    @Environment(AppModel.self) private var model
    let item: AppModel.PendingAction
    /// What happened, and whether it was refused or failed.
    let onResult: (String, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.summary)
            if let from = item.from {
                Text("From: \(from)").font(.footnote)
            }
            // A message, an email, an invite or a Shortcut leaves the device once you send it.
            if let destination = ToolDescriptor.descriptor(item.action.tool)?.leavesDeviceTo {
                BoundaryBadge(leavesTo: destination)
            }
            HStack {
                Button("Confirm", action: confirm)
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Brand.onTile)
                Button("Skip", role: .cancel) { model.skip(item) }
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
        // The same two choices as the buttons, each still the user's own tap.
        .swipeActions(allowsFullSwipe: false) {
            Button("Skip") { model.skip(item) }
        }
        .contextMenu {
            Button("Confirm", systemImage: "checkmark", action: confirm)
            Button("Skip", systemImage: "xmark") { model.skip(item) }
        }
    }

    private func confirm() {
        Task {
            let result = await model.confirm(item)
            onResult(result.message, result.refused)
        }
    }
}

/// One Confirm's haptic. A new value each time, so two confirms in a row both play.
struct ConfirmFeedback: Equatable {
    let id = UUID()
    let refused: Bool
}
