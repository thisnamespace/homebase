import Foundation
import InglenookCore
import SwiftUI

/// Reads a date out of a typed or spoken line with the system's date detector. It runs on the
/// device on every iPhone, with no AI model and no network.
enum PlainParser {
    static func draft(from phrase: String, people: [String], now: Date = Date()) -> EventDraft {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        let whole = NSRange(phrase.startIndex..., in: phrase)
        let match = detector?.firstMatch(in: phrase, options: [], range: whole)
        let dateText = match.flatMap { Range($0.range, in: phrase) }.map { String(phrase[$0]) }
        return QuickEntry.draft(
            from: phrase, dateText: dateText, start: match?.date, duration: match?.duration,
            people: people, now: now, calendar: .current)
    }
}

/// Wraps a draft so a sheet can be presented for it.
struct EditorSeed: Identifiable {
    let id = UUID()
    let draft: EventDraft
    /// The event being changed. Nil for a new one.
    var existing: FamilyEvent?

    init(draft: EventDraft) {
        self.draft = draft
    }

    /// Opens the form on an event from the calendar, to change it.
    init(editing event: FamilyEvent) {
        draft = EventDraft(title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay, person: event.person)
        existing = event
    }
}

/// The form to add an event or change one. Everything here is the user's own entry: no brain,
/// nothing to confirm.
struct EventEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let person: String?
    let existing: FamilyEvent?
    @State private var title: String
    @State private var isAllDay: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var calendarID = ""
    @State private var error: String?

    init(seed: EditorSeed) {
        person = seed.draft.person
        existing = seed.existing
        _calendarID = State(initialValue: seed.existing?.calendarID ?? "")
        _title = State(initialValue: seed.draft.title)
        _isAllDay = State(initialValue: seed.draft.isAllDay)
        _start = State(initialValue: seed.draft.start)
        _end = State(initialValue: seed.draft.end)
    }

    private var draft: EventDraft {
        EventDraft(title: title, start: start, end: end, isAllDay: isAllDay, person: person)
    }

    var body: some View {
        let calendars = model.sources.writableEventCalendars()
        NavigationStack {
            Form {
                if !model.canWriteCalendar {
                    Section {
                        Label("Calendars aren't set to read and write in Inglenook. Change it in Settings, Connections, to add events.",
                              systemImage: "lock")
                    }
                }

                Section {
                    TextField("Title", text: $title)
                    Toggle("All day", isOn: $isAllDay)
                    DatePicker("Starts", selection: $start, displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute])
                    DatePicker("Ends", selection: $end, in: start..., displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute])
                }

                if !calendars.isEmpty {
                    Section {
                        Picker("Calendar", selection: $calendarID) {
                            ForEach(calendars) { calendar in
                                Text(label(for: calendar)).tag(calendar.id)
                            }
                        }
                    }
                }

                if existing != nil {
                    Section {
                        EmptyView()
                    } footer: {
                        FooterText("If it repeats, only this one is changed.")
                    }
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.octagon") }
                }
            }
            .navigationTitle(existing == nil ? "New event" : "Event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Add" : "Save") { save() }
                        .disabled(!model.canWriteCalendar || !draft.problems.isEmpty)
                }
            }
            .onAppear {
                if calendarID.isEmpty {
                    calendarID = model.sources.eventCalendarID(forPerson: person, personTags: model.vault.personTags) ?? ""
                }
            }
            // Moving the start keeps the event's length.
            .onChange(of: start) { old, new in
                end = new.addingTimeInterval(max(end.timeIntervalSince(old), 0))
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 380)
        #endif
    }

    private func label(for calendar: DeviceSources.CalendarInfo) -> String {
        if let name = model.vault.personTags[calendar.id] { return "\(calendar.title) (\(name))" }
        return calendar.title
    }

    private func save() {
        do {
            _ = try model.addEvent(draft, calendarID: calendarID.isEmpty ? nil : calendarID, id: existing?.id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
