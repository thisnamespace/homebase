import InglenookCore
import SwiftUI
#if os(iOS)
import MessageUI
import UIKit
#elseif os(macOS)
import AppKit
#endif

// iOS's own sheets for actions that leave the house (roadmap 2.7). Inglenook only fills them in after
// the user's Confirm tap; the message, email or invite goes only when they tap Send in the sheet.

/// What this device can hand over, and opening a link with the system. Opening a link is not a
/// network request: the system opens Mail or Shortcuts, which do any sending themselves.
@MainActor
enum SystemHandOff {
    static var canSendText: Bool {
        #if os(iOS)
        MFMessageComposeViewController.canSendText()
        #else
        false
        #endif
    }

    static var canSendMail: Bool {
        #if os(iOS)
        MFMailComposeViewController.canSendMail()
        #else
        false
        #endif
    }

    /// Opens a mailto: or shortcuts:// link in the app that handles it. False when none does.
    static func open(_ url: URL) async -> Bool {
        #if os(iOS)
        await UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.open(url)
        #endif
    }
}

extension View {
    /// Presents the draft waiting in `AppModel.outbound`, wherever the user confirmed it.
    func outboundSheet() -> some View { modifier(OutboundSheet()) }
}

private struct OutboundSheet: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content.sheet(item: $model.outbound, onDismiss: { model.finishOutbound() }) { item in
            switch item.kind {
            #if os(iOS)
            case .message(let draft):
                MessageComposer(draft: draft) { model.outbound = nil }
                    .ignoresSafeArea()
            case .email(let draft):
                MailComposer(draft: draft) { model.outbound = nil }
                    .ignoresSafeArea()
            case .invite(let file):
                ShareSheet(file: file) { model.outbound = nil }
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            #else
            case .message, .email:
                // The Mac hands an email to the mail app with a link, and has no Messages sheet.
                EmptyView()
            case .invite(let file):
                MacShareInvite(file: file) { model.outbound = nil }
            #endif
            }
        }
    }
}

#if os(iOS)
/// Messages' own sheet, filled in. Nothing goes until the user taps Send in it.
private struct MessageComposer: UIViewControllerRepresentable {
    let draft: OutgoingMessage
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.messageComposeDelegate = context.coordinator
        controller.recipients = draft.addresses
        controller.body = draft.body
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            onFinish()
        }
    }
}

/// Mail's own sheet, filled in. Nothing goes until the user taps Send in it.
private struct MailComposer: UIViewControllerRepresentable {
    let draft: OutgoingEmail
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients(draft.addresses)
        controller.setSubject(draft.subject)
        controller.setMessageBody(draft.body, isHTML: false)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish()
        }
    }
}

/// The share sheet with the invite file. The user picks who it goes to and how.
private struct ShareSheet: UIViewControllerRepresentable {
    let file: URL
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onFinish() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#else
/// The Mac has no share sheet to present on its own, so this sheet holds the system's Share button.
private struct MacShareInvite: View {
    let file: URL
    let onFinish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Share the invite").font(.headline)
            Text("Pick who it goes to and how. Nothing is sent until you do.")
            HStack {
                ShareLink(item: file) { Label("Share", systemImage: "square.and.arrow.up") }
                Spacer()
                Button("Done") { onFinish() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(minWidth: 360)
    }
}
#endif
