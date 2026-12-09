import HomebaseCore
import SwiftUI

struct AskView: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var working = false
    @State private var result: AppModel.AskResult?
    @State private var error: String?
    @State private var editor: EditorSeed?

    var body: some View {
        NavigationStack {
            Form {
                if model.brainAvailable {
                    Section {
                        TextField("For example: what's on this week, and does anything clash?", text: $question, axis: .vertical)
                            .lineLimit(2...6)
                        Button {
                            Task { await send() }
                        } label: {
                            if working { ProgressView() } else { Text("Ask") }
                        }
                        .disabled(working || question.trimmingCharacters(in: .whitespaces).isEmpty)
                    } footer: {
                        FooterText(whereItGoes)
                    }
                } else {
                    // No AI model on this phone: a typed line still becomes an event, read by plain code.
                    Section {
                        TextField("For example: Swimming Tuesday 5pm for Ella", text: $question, axis: .vertical)
                            .lineLimit(2...6)
                        Button("Add to calendar") { quickAdd(question) }
                            .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                    } header: {
                        Text("Quick add")
                    } footer: {
                        FooterText("This phone can't run Apple's on-device AI, so Homebase reads the date and time itself and shows you the event to check before it's added. For questions, choose another brain in Settings.")
                    }
                }

                if let error {
                    Section { Label(error, systemImage: "exclamationmark.octagon") }
                }

                if let result {
                    Section("Answer") {
                        Text(result.reply.isEmpty ? "No answer." : result.reply)
                            .textSelection(.enabled)
                    }
                    if !result.done.isEmpty {
                        Section("Done") { ForEach(result.done, id: \.self) { Text($0) } }
                    }
                    if !model.pending.isEmpty {
                        Section("Waiting for you") {
                            ForEach(model.pending) { item in
                                PendingRow(item: item) { message in
                                    self.result?.done.append(message)
                                }
                            }
                        }
                    }
                    if !result.refused.isEmpty {
                        Section("Not allowed") { ForEach(result.refused, id: \.self) { Text($0) } }
                    }
                    if result.proposedSkills > 0 {
                        Section {
                            Text("\(result.proposedSkills) new skill\(result.proposedSkills == 1 ? "" : "s") proposed. Review in Settings, Skills.")
                        }
                    }
                }
            }
            .navigationTitle("Ask")
            .sheet(item: $editor) { seed in
                EventEditorView(seed: seed)
            }
            // From Siri's "Add a family event". With a brain, it works the event out and it waits for
            // you to confirm. Without one, the form opens filled in by plain code.
            .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
                guard let phrase else { return }
                IntentInbox.shared.pendingPhrase = nil
                if model.brainAvailable {
                    question = "Add this to the calendar: \(phrase)"
                    Task { await send() }
                } else {
                    quickAdd(phrase)
                }
            }
        }
    }

    private var whereItGoes: String {
        let brain = model.vault.brain
        if brain.kind == .onDevice {
            return "Answered on this device by Apple's model. Nothing is sent anywhere."
        }
        let hosts = brain.hosts.joined(separator: ", ")
        return "Answered by \(brain.kind.name). Your question and only the sources you've shared with it are sent to \(hosts). Every send is listed in Settings, Sent log."
    }

    private func quickAdd(_ phrase: String) {
        editor = EditorSeed(draft: PlainParser.draft(from: phrase, people: model.vault.people))
        question = ""
    }

    private func send() async {
        working = true
        error = nil
        defer { working = false }
        do {
            result = try await model.ask(question)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
