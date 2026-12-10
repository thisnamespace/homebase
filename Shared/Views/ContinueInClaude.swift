import HomebaseCore
import SwiftUI

// "Continue in Claude" (roadmap 2.8). A Claude subscription can't sign in to other apps, so on
// iPhone and iPad Homebase hands the conversation over to the Claude app through the share sheet.
// The Claude app is treated as a cloud brain: the hand-over is cut to each source's cloud
// visibility, and the user sees all of it before anything leaves. On the Mac the route is the
// connector instead.

/// Says which side of the device boundary something sits on. System colours only for now.
struct BoundaryBadge: View {
    /// Where it goes, or nil for "On this device".
    let destination: String?

    var body: some View {
        Label(destination.map { "Leaves this device: \($0)" } ?? "On this device",
              systemImage: destination == nil ? "lock" : "arrow.up.right")
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8))
    }
}

#if os(iOS)
/// The two buttons under the conversation: hand it over, and bring Claude's answer back.
struct ContinueInClaudeSection: View {
    @Environment(AppModel.self) private var model
    let disabled: Bool
    @State private var prepared: PreparedHandover?
    @State private var pasting = false

    struct PreparedHandover: Identifiable {
        let id = UUID()
        let handover: Handover
    }

    var body: some View {
        Section {
            Button {
                Task {
                    if let handover = await model.handover() { prepared = PreparedHandover(handover: handover) }
                }
            } label: {
                Label("Continue in Claude", systemImage: "arrow.up.right")
            }
            Button {
                pasting = true
            } label: {
                Label("Paste Claude's answer", systemImage: "doc.on.clipboard")
            }
        } footer: {
            FooterText("Continue in Claude shows you what it would share, then opens the share sheet for the Claude app. Only what you share with cloud brains goes.")
        }
        .disabled(disabled)
        .sheet(item: $prepared) { HandoverPreview(handover: $0.handover) }
        .sheet(isPresented: $pasting) { PasteAnswerSheet() }
    }
}

/// Everything the hand-over holds, shown before it is shared.
struct HandoverPreview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let handover: Handover
    @State private var sharing = false

    private var shared: String {
        guard !handover.sources.isEmpty else { return "Only your words. No calendar, reminder or memory items." }
        let policy = model.vault.policy
        return "From Homebase: " + handover.sources.map { id in
            "\(ConnectorManifest.manifest(for: id).name) (\(policy.grant(for: id).cloudVisibility.label.lowercased()))"
        }.joined(separator: ", ") + "."
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    BoundaryBadge(destination: "Claude app")
                    Text(shared)
                    if !handover.includesAnswers {
                        Text("Homebase's answers are left out: they were worked out on this device and may use more than you share with cloud brains.")
                    }
                } footer: {
                    FooterText("Nothing leaves until you tap Share and choose the Claude app. Claude answers there, on your own Claude account. The Sent log notes where it went and which sources, never the text.")
                }
                Section("What will be shared") {
                    // Not selectable: a copy from here would leave no line in the Sent log. The share
                    // sheet's Copy is logged.
                    Text(handover.text)
                        .font(.callout)
                }
            }
            .navigationTitle("Continue in Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share") { sharing = true }
                }
            }
            .sheet(isPresented: $sharing) {
                ShareSheet(text: handover.text) { destination in
                    sharing = false
                    guard let destination else { return }
                    model.recordHandover(handover, to: destination)
                    dismiss()
                }
                .presentationDetents([.medium, .large])
            }
        }
    }
}

/// The system share sheet. Reports where the text went, or nil if the user cancelled.
struct ShareSheet: UIViewControllerRepresentable {
    let text: String
    let onFinish: (String?) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, completed, _, _ in
            Task { @MainActor in onFinish(completed ? Self.destination(activity) : nil) }
        }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}

    /// A readable name for the Sent log. The Claude app's share extension is Anthropic's.
    static func destination(_ activity: UIActivity.ActivityType?) -> String {
        guard let raw = activity?.rawValue else { return "Share sheet" }
        if raw.localizedCaseInsensitiveContains("anthropic") { return "Claude app" }
        if activity == .copyToPasteboard { return "Copied to the clipboard" }
        return "Share sheet: \(raw)"
    }
}

/// Claude's answer, pasted back. Read by plain code on this device; no brain sees it.
struct PasteAnswerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 200)
                        .accessibilityLabel("Claude's answer")
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in text = strings.joined(separator: "\n") }
                    }
                } footer: {
                    FooterText("Copy Claude's whole answer in the Claude app and paste it here. Homebase reads it on this device without a brain. Any change it suggests waits under Waiting for you until you tap Confirm.")
                }
            }
            .navigationTitle("Paste Claude's answer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.addPastedAnswer(text)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
#endif
