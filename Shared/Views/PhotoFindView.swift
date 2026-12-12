import InglenookCore
import SwiftUI

/// Look photos up by a typed line: "screenshots last week", "dog", "photos from Saturday", "\"invoice\"".
/// Dates, types and favourites come from metadata. Things in photos and words in them are looked for on
/// this device with Vision, over the line's dates or a range the person picks. Results live here only while
/// the screen is open (rule 6). Chosen photos go through the same move as Clean up.
struct PhotoFindView: View {
    @Environment(AppModel.self) private var model
    @State private var line = ""
    @State private var range: PhotoLookRange = .month
    @State private var query: PhotoQuery?
    /// "Taken near a photo from 13 Mar 2027" when the results are a near search.
    @State private var nearTitle: String?
    @State private var found: [FoundPhoto]?
    @State private var note: String?
    @State private var progress = (done: 0, total: 0)
    @State private var searching: Task<Void, Never>?
    @State private var failure: String?
    @State private var chosen: Set<String> = []
    @State private var moving = false
    @State private var result: String?

    /// More than this and the list asks for a narrower search.
    private let shown = 300

    var body: some View {
        Form {
            Section {
                TextField("Find photos", text: $line, prompt: Text("Screenshots last week, dog, \"invoice\""))
                    .autocorrectionDisabled()
                    .onSubmit(start)
                Picker("Look inside photos from", selection: $range) {
                    ForEach(PhotoLookRange.allCases) { Text($0.title).tag($0) }
                }
                Button("Find", action: start)
                    .disabled(line.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: {
                FooterText("Dates, screenshots, selfies and favourites are found across your photos. Things in photos, like a dog or a beach, and words in them are looked for on this device, over the dates you type or else the range above. Inglenook doesn't recognise faces or look up places.")
            }

            if let failure {
                EmptyState(title: "Couldn't look through your photos", systemImage: "photo.on.rectangle", message: failure)
            } else if searching != nil {
                searchingSection
            } else if let found {
                results(found)
            }
        }
        .navigationTitle("Find")
        .onDisappear { searching?.cancel() }
    }

    // MARK: Searching

    private var searchingSection: some View {
        Section {
            if progress.total > 0 {
                ProgressView(value: Double(progress.done), total: Double(progress.total)) {
                    Text("Looking inside your photos")
                } currentValueLabel: {
                    Text("\(progress.done) of \(progress.total) photos")
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking through your photos")
                }
            }
            Button("Stop") { searching?.cancel() }
        } footer: {
            FooterText("This runs on this device while Find is open.")
        }
    }

    private func start() {
        let typed = line.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return }
        let parsed = PhotoQuery.parse(typed, now: Date())
        let chosenRange = range
        begin(title: nil, query: parsed) { progress in
            let search = try await model.photos.search(parsed, range: chosenRange, progress: progress)
            var notes: [String] = []
            if parsed.needsLooking {
                let time = Int(search.seconds.rounded())
                notes.append("Looked inside \(search.lookedInside) \(search.lookedInside == 1 ? "photo" : "photos") in \(time < 1 ? "under a second" : "\(time) \(time == 1 ? "second" : "seconds")").")
            }
            if search.skippedInICloud > 0 {
                notes.append("\(search.skippedInICloud) \(search.skippedInICloud == 1 ? "photo is" : "photos are") only in iCloud, so Inglenook didn't look inside \(search.skippedInICloud == 1 ? "it" : "them").")
            }
            return (search.photos, notes)
        }
    }

    private func findNear(_ photo: FoundPhoto) {
        let title = "Taken near a photo" + (photo.created.map { " from " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "")
        begin(title: title, query: nil) { _ in
            let nearby = try await model.photos.near(photo.id)
            return (nearby, nearby.isEmpty ? ["That photo has no place saved, or nothing else was taken within a kilometre."] : [])
        }
    }

    private func begin(title: String?, query: PhotoQuery?,
                       _ work: @escaping @MainActor (@escaping @Sendable (Int, Int) -> Void) async throws -> ([FoundPhoto], [String])) {
        searching?.cancel()
        failure = nil
        result = nil
        progress = (0, 0)
        self.query = query
        nearTitle = title
        searching = Task {
            do {
                let (photos, notes) = try await work { done, total in
                    Task { @MainActor in progress = (done, total) }
                }
                found = photos
                note = notes.isEmpty ? nil : notes.joined(separator: " ")
                chosen.formIntersection(photos.map(\.id))
            } catch is CancellationError {
                // Stopped: keep what was there before.
            } catch {
                failure = error.localizedDescription
            }
            searching = nil
        }
    }

    // MARK: Results

    @ViewBuilder
    private func results(_ photos: [FoundPhoto]) -> some View {
        Section {
            if photos.isEmpty {
                Text("No photos found.")
            } else {
                selectAll(photos.prefix(shown).map(\.id))
                ForEach(photos.prefix(shown)) { photo in row(photo) }
                if photos.count > shown {
                    Text("Showing the newest \(shown). Add a date or a word to narrow the search.")
                }
            }
        } header: {
            Text(header(photos)).foregroundStyle(Color.primary)
        } footer: {
            if let note { FooterText(note) }
        }

        if !photos.isEmpty {
            Section {
                Button(PhotoCleanupRules.moveLabel(chosen.count), role: .destructive) {
                    Task { await move() }
                }
                .disabled(chosen.isEmpty || moving || !canMove)
                if let result { Text(result) }
            } footer: {
                FooterText((canMove ? "" : "Set Photos to Read and write to move photos. ")
                           + "Photos asks before anything moves. Favourites, hidden photos and the last photo of a burst always stay.")
            }
        }
    }

    private func header(_ photos: [FoundPhoto]) -> String {
        let count = "\(photos.count) \(photos.count == 1 ? "photo" : "photos")"
        if let nearTitle { return "\(nearTitle): \(count)" }
        if let summary = query?.summary, !summary.isEmpty { return "\(summary.prefix(1).uppercased() + summary.dropFirst()): \(count)" }
        return count
    }

    private func row(_ photo: FoundPhoto) -> some View {
        let isChosen = chosen.contains(photo.id)
        return HStack(spacing: 12) {
            Button {
                if isChosen { chosen.remove(photo.id) } else { chosen.insert(photo.id) }
            } label: {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Choose")
            .accessibilityValue(isChosen ? "Chosen" : "Not chosen")

            NavigationLink {
                FoundPhotoView(photo: photo, chosen: $chosen) { findNear(photo) }
            } label: {
                HStack(spacing: 12) {
                    PhotoThumbnail(id: photo.id, side: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.dateText(photo))
                        if !photo.labelText.isEmpty { Text(photo.labelText).font(.footnote) }
                    }
                }
            }
        }
    }

    static func dateText(_ photo: FoundPhoto) -> String {
        photo.created.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "No date"
    }

    private func selectAll(_ ids: [String]) -> some View {
        let all = Set(ids).isSubset(of: chosen)
        return Button(all ? "Choose none" : "Choose all") {
            if all { chosen.subtract(ids) } else { chosen.formUnion(ids) }
        }
    }

    private var canMove: Bool { model.vault.policy.allows(.write, on: .photos) }

    private func move() async {
        moving = true
        let asked = Array(chosen)
        result = await model.movePhotosToRecentlyDeleted(asked)
        let gone = Set(asked).subtracting(model.photos.existing(asked))
        found?.removeAll { gone.contains($0.id) }
        chosen.subtract(gone)
        moving = false
    }
}

/// One found photo, larger, from this device only.
private struct FoundPhotoView: View {
    let photo: FoundPhoto
    @Binding var chosen: Set<String>
    let findNear: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                PhotoThumbnail(id: photo.id, side: 1024, fill: false)
                    .frame(maxWidth: .infinity)
                ValueRow("Taken", value: PhotoFindView.dateText(photo))
                if !photo.labelText.isEmpty { ValueRow("Found as", value: photo.labelText) }
            }
            Section {
                Toggle("Chosen", isOn: Binding(
                    get: { chosen.contains(photo.id) },
                    set: { on in if on { chosen.insert(photo.id) } else { chosen.remove(photo.id) } }))
                Button("Photos taken near this") {
                    findNear()
                    dismiss()
                }
            } footer: {
                FooterText("Near means within a kilometre of where this photo was taken. The place stays on this device and is never shown or sent.")
            }
        }
        .navigationTitle("Photo")
    }
}

/// A small preview read from this device when the row appears. Photos only in iCloud show an icon instead.
private struct PhotoThumbnail: View {
    @Environment(AppModel.self) private var model
    let id: String
    let side: CGFloat
    var fill = true
    @State private var image: CGImage?
    @State private var loaded = false

    var body: some View {
        Group {
            if let image {
                if fill {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .frame(width: side, height: side).clipped()
                } else {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .frame(maxHeight: 360)
                }
            } else {
                Image(systemName: loaded ? "icloud" : "photo")
                    .foregroundStyle(.secondary)
                    .frame(width: fill ? side : nil, height: fill ? side : 120)
            }
        }
        .accessibilityHidden(true)
        .task(id: id) {
            image = await model.photos.image(id, side: fill ? side * 2 : side)
            loaded = true
        }
    }
}
