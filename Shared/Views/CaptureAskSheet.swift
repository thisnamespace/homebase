import InglenookCore
import SwiftUI

/// What a cloud brain gets for one capture, shown in full before anything goes. Nothing is sent
/// until you tap Send, and the send is listed in Settings, Sent log, without the text.
/// What comes back is a list of drafts on the Capture sheet, each waiting for your Add (rule 4).
struct CaptureAskSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let text: String
    let share: CaptureBrain.Share
    let onFound: ([CaptureDraft]) -> Void

    @State private var sending = false
    @State private var error: String?

    var body: some View {
        let brain = model.vault.brain
        NavigationStack {
            List {
                Section {
                    Text(share.text)
                        .font(.callout.monospaced())
                } header: {
                    Text(share.visibility == .full ? "The text" : "Only the lines with a date")
                } footer: {
                    FooterText("Goes to \(brain.hosts.first ?? brain.kind.name) with your key. Never the picture.")
                }
                Section {
                    Text("Today's date and your time zone")
                    if !share.people.isEmpty {
                        Text("Family names: \(share.people.joined(separator: ", "))")
                    }
                    Text("Instructions to treat the text as data and find the dates in it. It is given no actions.")
                } header: {
                    Text("Also sent")
                } footer: {
                    FooterText("The send is listed in Settings, Sent log, without the text.")
                }
                if let error {
                    Section { Text(error) }
                }
            }
            .navigationTitle("Ask \(brain.kind.name)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        Button("Send") { Task { await send() } }
                    }
                }
            }
        }
        .cloudConsentSheet(for: .capture, model: model)
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 400)
        #endif
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            let found = try await model.askCloud(aboutCapture: text, shown: share)
            onFound(found)
            if found.isEmpty {
                error = "\(model.vault.brain.kind.name) found no dates in it."
            } else {
                dismiss()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
