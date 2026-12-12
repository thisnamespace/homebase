import InglenookCore
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var message: String?
    @State private var editor: EditorSeed?
    @State private var capturing = false
    @State private var captureOff = false
    /// Set after each Confirm: success when it ran, a warning when it was refused or failed.
    @State private var confirmFeedback: ConfirmFeedback?

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }

    var body: some View {
        NavigationStack {
            List {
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

                if calendarOn {
                    ForEach(days, id: \.self) { day in
                        Section(day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                            let list = model.events.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
                            if list.isEmpty {
                                Text("Nothing on")
                            }
                            ForEach(list) { event in EventRow(event: event) }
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
            .frame(minWidth: 56, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                if let person = event.person {
                    Text(person).font(.footnote)
                }
            }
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
