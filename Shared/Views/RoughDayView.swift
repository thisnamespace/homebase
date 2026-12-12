import InglenookCore
import SwiftUI

/// "Rough day?": everything that could wait is listed, ticked to move. Untick what to keep, then
/// one confirm moves the to-dos to tomorrow and skips the check-ins for today. Undo follows.
struct RoughDaySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let proposal: RoughDayProposal
    @State private var keep: Set<String> = []
    @State private var done: AppModel.RoughDayDone?
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                if let done {
                    Section {
                        Text(done.summary)
                        Button("Undo") {
                            Task {
                                await model.undoRoughDay(done)
                                dismiss()
                            }
                        }
                    }
                } else {
                    content
                }
            }
            .navigationTitle("Rough day")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if done == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Move") { confirm() }.disabled(chosenCount == 0 || working)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        Section {
            Text("Keep what matters today. Everything ticked moves to tomorrow.")
        }
        if !proposal.moves.isEmpty {
            Section {
                ForEach(proposal.moves) { move in
                    Toggle(isOn: binding(move.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(move.reminder.title)
                            Text("To tomorrow" + (move.reminder.dueHasTime ? ", \(move.to.formatted(date: .omitted, time: .shortened))" : ""))
                                .font(.footnote)
                        }
                    }
                }
            } header: {
                SectionHeader("To do")
            } footer: {
                if !model.canWriteReminders {
                    FooterText("To move to-dos, let Inglenook change Reminders in Settings, Connections.")
                }
            }
            .disabled(!model.canWriteReminders)
        }
        if !proposal.skips.isEmpty {
            Section {
                ForEach(proposal.skips) { checkIn in
                    Toggle(model.checkInTitle(checkIn), isOn: binding("checkin:" + checkIn.id))
                }
            } header: {
                SectionHeader("Check-ins to skip today")
            }
        }
        if !proposal.kept.isEmpty {
            Section {
                ForEach(proposal.kept, id: \.self) { Text($0) }
            } header: {
                SectionHeader("Staying")
            } footer: {
                FooterText("Medication check-ins always stay. Repeating chores stay too: they come round again.")
            }
        }
    }

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { !keep.contains(id) }, set: { move in if move { keep.remove(id) } else { keep.insert(id) } })
    }

    private var chosenMoves: [RoughDayProposal.Move] {
        model.canWriteReminders ? proposal.moves.filter { !keep.contains($0.id) } : []
    }

    private var chosenSkips: [CheckIn] { proposal.skips.filter { !keep.contains("checkin:" + $0.id) } }

    private var chosenCount: Int { chosenMoves.count + chosenSkips.count }

    private func confirm() {
        working = true
        Task {
            done = await model.applyRoughDay(moves: chosenMoves, skips: chosenSkips)
            working = false
        }
    }
}
