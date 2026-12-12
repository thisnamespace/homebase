import CoreTransferable
import InglenookCore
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

/// Paste, pick or drop a school letter, a screenshot or some text, and Inglenook proposes the events
/// and reminders in it. Plain code reads the dates, then Apple's model too when it's the chosen brain.
/// A cloud brain reads it only after you tap Ask and see what goes. Nothing is kept: the text and the
/// drafts go when the sheet closes, and only what you add is written, to Calendar and Reminders (rule 6).
/// Every Add is your own tap, whichever brain found it (rule 4).
struct CaptureView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var drafts: [CaptureDraft] = []
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var hasRead = false
    @State private var note: String?
    /// What you handed over, in memory only while the sheet is open, for a brain to read.
    @State private var captured = ""
    @State private var readingOnDevice = false
    @State private var askingCloud = false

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
                    FooterText("Or drop a picture, text or a link here. Inglenook reads it on this device and keeps none of it. Links are never opened: a link goes in the event's notes.")
                }

                if reading {
                    Section { ProgressView("Reading") }
                }

                if readingOnDevice {
                    Section { ProgressView("Apple's model is reading it on this device") }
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
                                   message: "Inglenook looks for dates such as Friday 9 January or 9/1/2027.")
                    }
                }

                if !captured.isEmpty && model.vault.brain.kind.leavesDevice {
                    askSection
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
            // From "Read this in Inglenook", once unlocked.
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
            .sheet(isPresented: $askingCloud) {
                if case .success(let share) = model.captureShare(for: captured) {
                    CaptureAskSheet(text: captured, share: share) { found in merge(found) }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }

    /// "Ask Claude": shown when a cloud brain is chosen. It opens a sheet showing exactly what goes.
    @ViewBuilder private var askSection: some View {
        let brain = model.vault.brain.kind
        let share = model.captureShare(for: captured)
        Section {
            Button("Ask \(brain.name)") { askingCloud = true }
                .disabled((try? share.get()) == nil)
        } footer: {
            switch share {
            case .success(let share):
                FooterText("You see what goes before anything is sent: \(share.visibility == .full ? "all the text" : "only the lines with a date"), never the picture. What it finds waits for your Add, like the rest.")
            case .failure(let refusal):
                FooterText(refusal.message)
            }
        }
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
        // The same limit as a file handed over by Shortcuts.
        guard data.count <= CaptureHandover.maxFileBytes else {
            hasRead = true
            note = CaptureHandover.Problem.tooLarge.message
            return
        }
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

    /// The text stays in memory while the sheet is open, so a brain can read it; it goes when the sheet closes.
    private func read(_ text: String) {
        note = nil
        hasRead = true
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        captured = String((captured.isEmpty ? text : captured + "\n" + text).prefix(CaptureReader.maxCharacters))
        merge(model.captureDrafts(from: text))
        if model.captureReadsOnDevice { Task { await readOnDevice(text) } }
    }

    /// Apple's model reads it after plain code, and adds anything plain code missed.
    private func readOnDevice(_ text: String) async {
        readingOnDevice = true
        defer { readingOnDevice = false }
        do {
            merge(try await model.captureDraftsOnDevice(from: text))
        } catch {
            note = "Apple's model couldn't read it, so these are from Inglenook's own reading. \(error.localizedDescription)"
        }
    }

    /// Adds drafts not already listed. A plain-code draft and a brain's draft of the same thing match by title and time.
    private func merge(_ found: [CaptureDraft]) {
        hasRead = true
        var known = Set(drafts.map(\.id))
        for draft in found where known.insert(draft.id).inserted {
            drafts.append(draft)
        }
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
                if let readBy = draft.readBy {
                    Text("Found by \(readBy)").font(.footnote)
                }
            }
            .accessibilityElement(children: .combine)
            HStack {
                Button(draft.kind == .event ? "Add event" : "Add reminder", action: onAdd)
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Brand.onTile)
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
