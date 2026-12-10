import CoreTransferable
import HomebaseCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Something dropped on the Capture sheet: a picture, a link or some text.
enum CaptureItem: Transferable {
    case text(String)
    case image(Data)

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { CaptureItem.image($0) }
        // Only the link's text is kept. It is never opened (rule 1).
        ProxyRepresentation(importing: { (url: URL) in CaptureItem.text(url.isFileURL ? "" : url.absoluteString) })
        ProxyRepresentation(importing: { (text: String) in CaptureItem.text(text) })
    }
}

/// Paste, pick or drop a school letter, a screenshot or some text, and Homebase proposes the events
/// and reminders in it. Plain code reads the dates. Nothing is kept: the drafts go when the sheet closes,
/// and only what you add is written, to Calendar and Reminders (rule 6). Every Add is your own tap (rule 4).
struct CaptureView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var drafts: [CaptureDraft] = []
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var hasRead = false
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PasteButton(payloadType: String.self) { strings in
                        let text = strings.joined(separator: "\n")
                        Task { @MainActor in read(text) }
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Choose Photo", systemImage: "photo")
                    }
                } footer: {
                    FooterText("Or drop a picture, text or a link here. Homebase reads it on this device and keeps none of it. Links are never opened: a link goes in the event's notes.")
                }

                if reading {
                    Section { ProgressView("Reading") }
                }

                if let note {
                    Section { Text(note) }
                }

                if !drafts.isEmpty {
                    Section {
                        ForEach(drafts) { draft in
                            CaptureDraftRow(draft: draft) { add(draft) } onSkip: { remove(draft) }
                        }
                    } header: {
                        Text("Found")
                    } footer: {
                        FooterText("Nothing is added until you tap Add. Check each date against the letter.")
                    }
                } else if hasRead && !reading {
                    Section {
                        EmptyState(title: "No dates found", systemImage: "calendar.badge.questionmark",
                                   message: "Homebase looks for dates such as Friday 9 January or 9/1/2027.")
                    }
                }
            }
            .navigationTitle("Capture")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .dropDestination(for: CaptureItem.self) { items, _ in
                take(items)
                return !items.isEmpty
            }
            // From "Read this in Homebase", once unlocked.
            .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
                guard pending, let handover = IntentInbox.shared.pendingCapture else { return }
                IntentInbox.shared.pendingCapture = nil
                Task { await readHandover(handover) }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task { await readPhoto(item) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    private func take(_ items: [CaptureItem]) {
        var texts: [String] = []
        for item in items {
            switch item {
            case .text(let text): texts.append(text)
            case .image(let data): Task { await readImage(data) }
            }
        }
        if !texts.isEmpty { read(texts.joined(separator: "\n")) }
    }

    private func readPhoto(_ item: PhotosPickerItem) async {
        reading = true
        defer { reading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw CaptureImageText.Failure.noText }
            await readImage(data)
        } catch {
            note = error.localizedDescription
        }
    }

    private func readImage(_ data: Data) async {
        reading = true
        defer { reading = false }
        do {
            read(try await CaptureImageText.text(in: data))
        } catch {
            hasRead = true
            note = error.localizedDescription
        }
    }

    private func readHandover(_ handover: CaptureHandover) async {
        if let text = handover.text { read(text) }
        guard let file = handover.file else { return }
        switch handover.fileKind {
        case .image: await readImage(file)
        case .pdf:
            reading = true
            defer { reading = false }
            do {
                read(try await CapturePDFText.text(in: file))
            } catch {
                hasRead = true
                note = error.localizedDescription
            }
        case nil: break
        }
    }

    /// The text itself goes out of scope here: only the drafts stay, until you add or skip them.
    private func read(_ text: String) {
        note = nil
        hasRead = true
        let found = model.captureDrafts(from: text)
        let known = Set(drafts.map(\.id))
        drafts += found.filter { !known.contains($0.id) }
    }

    private func add(_ draft: CaptureDraft) {
        Task {
            let result = await model.addCaptured(draft)
            note = result.message
            if result.added { remove(draft) }
        }
    }

    private func remove(_ draft: CaptureDraft) {
        drafts.removeAll { $0.id == draft.id }
    }
}

struct CaptureDraftRow: View {
    let draft: CaptureDraft
    let onAdd: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Label(draft.title, systemImage: draft.kind == .event ? "calendar" : "checklist")
                    .font(.headline)
                Text(when)
                if let person = draft.person {
                    Text("For \(person)").font(.footnote)
                }
                if draft.weekdayDiffers {
                    Label("The text gives a different weekday for this date.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                }
                if let link = draft.link, draft.kind == .event {
                    Text("Link for the notes: \(link)").font(.footnote).lineLimit(1)
                }
                Text("From: \(draft.line)").font(.footnote).lineLimit(3)
            }
            .accessibilityElement(children: .combine)
            HStack {
                Button(draft.kind == .event ? "Add event" : "Add reminder", action: onAdd)
                    .buttonStyle(.borderedProminent)
                Button("Skip", role: .cancel, action: onSkip)
                    .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }

    private var when: String {
        let day = draft.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let prefix = draft.kind == .reminder ? "Due " : ""
        if draft.isAllDay { return prefix + day }
        return prefix + day + ", " + draft.start.formatted(.dateTime.hour().minute())
    }
}
