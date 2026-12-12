import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Share the chosen photos as copies, with where they were taken removed by default, or put them in an
/// album. A section for any list of photos the person can choose from, Clean up first.
struct PhotoShareSection: View {
    @Environment(AppModel.self) private var model
    let ids: Set<String>
    @State private var copies: PhotoLibrarySource.ShareCopies?
    @State private var preparing = false
    @State private var choosingAlbum = false
    @State private var result: String?

    var body: some View {
        Section {
            Toggle("Remove location", isOn: Binding(
                get: { model.vault.removeLocationWhenSharing },
                set: { value in model.update { $0.removeLocationWhenSharing = value } }))
            Button(shareLabel) {
                Task { await prepare() }
            }
            .disabled(ids.isEmpty || preparing)
            BoundaryBadge(leavesTo: "the app you pick")
            Button(ids.count == 1 ? "Put 1 photo in an album" : "Put \(ids.count) photos in an album") {
                choosingAlbum = true
            }
            .disabled(ids.isEmpty || !canWrite)
            if let result { Text(result) }
        } header: {
            Text("Share or put in an album").foregroundStyle(Color.primary)
        } footer: {
            FooterText(footer)
        }
        .sheet(item: $copies, onDismiss: PhotoLibrarySource.discardShareCopies) { copies in
            ShareSheet(copies: copies) { self.copies = nil }
        }
        .sheet(isPresented: $choosingAlbum) {
            AlbumPicker(ids: Array(ids)) { message in
                choosingAlbum = false
                result = message
            }
        }
    }

    private var shareLabel: String {
        if preparing { return "Getting the photos ready" }
        return ids.count == 1 ? "Share 1 photo" : "Share \(ids.count) photos"
    }

    private var canWrite: Bool { model.vault.policy.allows(.write, on: .photos) }

    private var footer: String {
        var lines: [String] = []
        lines.append(model.vault.removeLocationWhenSharing
            ? "Inglenook shares copies with where each photo was taken removed. The photos in your library don't change."
            : "The copies keep where each photo was taken, so whoever gets them can see the place.")
        lines.append("The copies are deleted when the share sheet closes. Photos only in iCloud are left out.")
        if !canWrite { lines.append("Set Photos to Read and write to put photos in an album.") }
        return lines.joined(separator: " ")
    }

    private func prepare() async {
        preparing = true
        defer { preparing = false }
        do {
            let made = try await model.photos.shareCopies(Array(ids), removeLocation: model.vault.removeLocationWhenSharing)
            let count = made.skippedInICloud
            result = count == 0 ? nil : "\(count) \(count == 1 ? "photo is" : "photos are") only in iCloud, so Inglenook left \(count == 1 ? "it" : "them") out."
            copies = made
        } catch {
            result = error.localizedDescription
        }
    }
}

/// The system share sheet for the copies. When it closes, the copies are deleted.
private struct ShareSheet: View {
    let copies: PhotoLibrarySource.ShareCopies
    let done: () -> Void

    var body: some View {
        #if os(iOS)
        ActivityView(items: copies.files, done: done)
            .presentationDetents([.medium, .large])
            .ignoresSafeArea()
        #else
        VStack(alignment: .leading, spacing: 16) {
            Text(copies.files.count == 1 ? "1 copy is ready to share." : "\(copies.files.count) copies are ready to share.")
            BoundaryBadge(leavesTo: "the app you pick")
            HStack {
                ShareLink(items: copies.files) { Label("Share", systemImage: "square.and.arrow.up") }
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: 320)
        #endif
    }
}

#if os(iOS)
private struct ActivityView: UIViewControllerRepresentable {
    let items: [URL]
    let done: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in done() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#endif

/// Pick one of your albums, or name a new one. The album names are read live from Photos.
private struct AlbumPicker: View {
    @Environment(AppModel.self) private var model
    let ids: [String]
    let finished: (String?) -> Void
    @State private var albums: [PhotoLibrarySource.Album] = []
    @State private var newTitle = ""
    @State private var adding = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $newTitle)
                    Button("Make album and add") { Task { await add(to: nil) } }
                        .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || adding)
                } header: {
                    Text("New album").foregroundStyle(Color.primary)
                }
                if !albums.isEmpty {
                    Section {
                        ForEach(albums) { album in
                            Button(album.title) { Task { await add(to: album) } }
                                .disabled(adding)
                        }
                    } header: {
                        Text("Your albums").foregroundStyle(Color.primary)
                    }
                }
                if let failure { Section { Text(failure) } }
            }
            .navigationTitle(ids.count == 1 ? "Put 1 photo in an album" : "Put \(ids.count) photos in an album")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { finished(nil) }
                }
            }
        }
        .task { albums = model.photos.albums() }
    }

    private func add(to album: PhotoLibrarySource.Album?) async {
        // The person's own tap; the Photos grant must still allow writes.
        guard model.vault.policy.allows(.write, on: .photos) else {
            failure = "Set Photos to Read and write to put photos in an album."
            return
        }
        adding = true
        defer { adding = false }
        do {
            finished(try await model.photos.add(ids, toAlbum: album, newTitle: newTitle))
        } catch {
            failure = error.localizedDescription
        }
    }
}
