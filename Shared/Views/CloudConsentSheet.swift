import InglenookCore
import SwiftUI

/// Shown before the first send to a brain off the device, and again if it would see more than you
/// agreed to (Apple's guideline 5.1.2(i)). It says who gets your data, which sources at what level,
/// and what they keep. Nothing goes until Agree and send.
struct CloudConsentSheet: View {
    @Environment(AppModel.self) private var model
    let summary: ConsentSummary

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(lead)
                } footer: {
                    FooterText("Inglenook has no server and sees none of it.")
                }
                Section {
                    if summary.shares.isEmpty {
                        Text("Nothing from your sources, only what you ask")
                    } else {
                        ForEach(summary.shares) { share in
                            ValueRow(share.name, value: share.visibility.label)
                        }
                    }
                    Text("The names of your family and today's date")
                } header: {
                    Text("With each question")
                } footer: {
                    FooterText("Change what each brain sees in Settings, Connections. Each send is listed in Settings, Sent log, without the text.")
                }
                Section {
                    ForEach(summary.keeps, id: \.self) { Text($0) }
                } header: {
                    Text("What \(summary.recipient) keeps")
                } footer: {
                    FooterText(summary.brain == .ollama
                        ? "You can take this back in Settings, Brain."
                        : "These are \(summary.recipient)'s terms, not Inglenook's. You can take this back in Settings, Brain.")
                }
            }
            .navigationTitle("Send to \(summary.recipient)?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Don't send") { model.answerConsent(false) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Agree and send") { model.answerConsent(true) }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 440)
        #endif
    }

    private var lead: String {
        switch summary.brain {
        case .privateCloud:
            "Your question goes to Apple's servers, one question at a time."
        case .ollama:
            "Your question goes to \(summary.destination), on your network."
        default:
            "Your question goes to \(summary.recipient), at \(summary.destination), with your own key."
        }
    }
}

extension View {
    /// Shows the consent sheet when a send from this screen is waiting for it.
    func cloudConsentSheet(for origin: AppModel.ConsentOrigin, model: AppModel) -> some View {
        sheet(item: Binding(
            get: { model.consentRequest?.origin == origin ? model.consentRequest : nil },
            // Swiping the sheet away counts as Don't send.
            set: { if $0 == nil { model.answerConsent(false) } }
        )) { request in
            CloudConsentSheet(summary: request.summary)
                .environment(model)
        }
    }
}
