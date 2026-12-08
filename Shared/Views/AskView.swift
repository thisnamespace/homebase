import HomebaseCore
import SwiftUI

struct AskView: View {
    @Environment(AppModel.self) private var model
    @State private var question = ""
    @State private var working = false
    @State private var result: AppModel.AskResult?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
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
                            Text("\(result.proposedSkills) new skill\(result.proposedSkills == 1 ? "" : "s") proposed. Review in Skills.")
                        }
                    }
                }
            }
            .navigationTitle("Ask")
            // From Siri's "Add a family event": the brain works it out, and it waits for you to confirm.
            .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
                guard let phrase else { return }
                IntentInbox.shared.pendingPhrase = nil
                question = "Add this to the calendar: \(phrase)"
                Task { await send() }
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
