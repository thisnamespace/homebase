import InglenookCore
import SwiftUI

/// Old screenshots, burst extras, near-duplicates and blurry shots, found on the device. The person picks
/// what goes; nothing is chosen for them. What the scans found is held here only while the screen is open.
struct PhotoCleanupView: View {
    @Environment(AppModel.self) private var model
    @State private var findings: PhotoCleanupFindings?
    @State private var failure: String?
    @State private var chosen: Set<String> = []
    @State private var moving = false
    @State private var result: String?
    @State private var looks: PhotoLibrarySource.LookScan?
    @State private var looksFailure: String?
    @State private var looked = (done: 0, total: 0)

    var body: some View {
        Form {
            if let failure {
                EmptyState(title: "Couldn't look through your photos", systemImage: "photo.on.rectangle", message: failure)
            } else if let findings {
                found(findings)
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Looking through your photos")
                }
            }
        }
        .navigationTitle("Clean up")
        .task {
            await scan()
            await scanLooks()
        }
    }

    @ViewBuilder
    private func found(_ findings: PhotoCleanupFindings) -> some View {
        if findings.isEmpty, looks?.findings.isEmpty == true {
            EmptyState(title: "Nothing to clean up", systemImage: "checkmark.circle",
                       message: "No screenshots older than 30 days, extra burst shots, near-duplicates or blurry shots.")
        }

        if !findings.oldScreenshots.isEmpty {
            Section {
                selectAll(findings.oldScreenshots.map(\.id))
                ForEach(findings.oldScreenshots) { photo in
                    Toggle(isOn: binding(for: [photo.id])) {
                        Text(photo.created.map { "Screenshot, " + $0.formatted(date: .abbreviated, time: .omitted) } ?? "Screenshot")
                    }
                }
            } header: {
                Text("Screenshots older than 30 days: \(findings.oldScreenshots.count)").foregroundStyle(Color.primary)
            }
        }

        if !findings.bursts.isEmpty {
            Section {
                selectAll(findings.burstExtras.map(\.id))
                ForEach(findings.bursts) { burst in
                    Toggle(isOn: binding(for: burst.extras.map(\.id))) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(burstTitle(burst))
                            Text("\(burst.extras.count) extra, keeps \(burst.kept.count)").font(.footnote)
                        }
                    }
                }
            } header: {
                Text("Extra shots in bursts: \(findings.burstExtras.count)").foregroundStyle(Color.primary)
            } footer: {
                FooterText("Each burst keeps the photo you picked in Photos, or else its favourite or edited one. Favourites and hidden photos are never offered.")
            }
        }

        lookSections()

        Section {
            Button(PhotoCleanupRules.moveLabel(chosen.count), role: .destructive) {
                Task { await move() }
            }
            .disabled(chosen.isEmpty || moving || !canMove)
            if let result { Text(result) }
        } footer: {
            FooterText(footerText(findings))
        }

        if !findings.isEmpty || looks?.findings.isEmpty == false {
            PhotoShareSection(ids: chosen)
        }
    }

    @ViewBuilder
    private func lookSections() -> some View {
        if let looks {
            let found = looks.findings
            if !found.nearDuplicates.isEmpty {
                Section {
                    selectAll(found.duplicateExtras.map(\.id))
                    ForEach(found.nearDuplicates) { group in
                        Toggle(isOn: binding(for: group.extras.map(\.id))) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(similarTitle(group))
                                Text("\(group.extras.count) extra, keeps \(group.kept.count)").font(.footnote)
                            }
                        }
                    }
                } header: {
                    Text("Near-duplicates: \(found.duplicateExtras.count)").foregroundStyle(Color.primary)
                } footer: {
                    FooterText("Photos taken within 10 minutes of each other that look the same. Each set keeps a favourite or edited photo, or else the sharpest.")
                }
            }
            if !found.blurry.isEmpty {
                Section {
                    selectAll(found.blurry.map(\.id))
                    ForEach(found.blurry) { photo in
                        Toggle(isOn: binding(for: [photo.id])) {
                            Text(photo.created.map { "Blurry photo, " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "Blurry photo")
                        }
                    }
                } header: {
                    Text("Blurry shots: \(found.blurry.count)").foregroundStyle(Color.primary)
                } footer: {
                    FooterText("Inglenook keeps at least one photo from each moment, even when they are all blurred.")
                }
            }
            Section {
                Text(looks.summary.text)
            }
        } else if let looksFailure {
            Section {
                Text("Couldn't look for near-duplicates and blurry shots. \(looksFailure)")
            }
        } else {
            Section {
                if looked.total > 0 {
                    ProgressView(value: Double(looked.done), total: Double(looked.total)) {
                        Text("Looking for near-duplicates and blurry shots")
                    } currentValueLabel: {
                        Text("\(looked.done) of \(looked.total) photos taken close together")
                    }
                } else {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for near-duplicates and blurry shots")
                    }
                }
            } footer: {
                FooterText("This runs while Clean up is open, on this device.")
            }
        }
    }

    private func similarTitle(_ group: SimilarShots) -> String {
        let date = (group.kept + group.extras).compactMap(\.created).min()
        let size = group.kept.count + group.extras.count
        return "\(size) similar photos" + (date.map { ", " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
    }

    private func selectAll(_ ids: [String]) -> some View {
        let all = Set(ids).isSubset(of: chosen)
        return Button(all ? "Choose none" : "Choose all") {
            if all { chosen.subtract(ids) } else { chosen.formUnion(ids) }
        }
    }

    private func binding(for ids: [String]) -> Binding<Bool> {
        Binding(
            get: { Set(ids).isSubset(of: chosen) },
            set: { on in if on { chosen.formUnion(ids) } else { chosen.subtract(ids) } })
    }

    private func burstTitle(_ burst: BurstExtras) -> String {
        let date = (burst.kept + burst.extras).compactMap(\.created).min()
        let size = burst.kept.count + burst.extras.count
        return "Burst of \(size)" + (date.map { ", " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
    }

    private var canMove: Bool { model.vault.policy.allows(.write, on: .photos) }

    private func footerText(_ findings: PhotoCleanupFindings) -> String {
        var lines: [String] = []
        if !canMove { lines.append("Set Photos to Read and write to move photos.") }
        lines.append("Photos asks before anything moves. You can get them back from Recently Deleted in Photos.")
        if findings.skippedInICloud + (looks?.skippedInICloud ?? 0) > 0 {
            let count = findings.skippedInICloud + (looks?.skippedInICloud ?? 0)
            lines.append("\(count) \(count == 1 ? "photo is" : "photos are") only in iCloud, so Inglenook left \(count == 1 ? "it" : "them") out.")
        }
        if model.photos.access == .limited {
            lines.append("Inglenook can see only the photos you chose for it. You can change this in the Settings app, under Privacy, Photos.")
        }
        return lines.joined(separator: " ")
    }

    private func scan() async {
        do {
            findings = try await model.photos.scan()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        dropChoicesForGonePhotos()
    }

    /// Near-duplicates and blur. Run once per visit: after a move, photos that are gone are dropped
    /// rather than scanning again.
    private func scanLooks() async {
        do {
            looks = try await model.photos.scanLooks { done, total in
                Task { @MainActor in looked = (done, total) }
            }
            looksFailure = nil
        } catch is CancellationError {
            return
        } catch {
            looksFailure = error.localizedDescription
        }
    }

    private func dropChoicesForGonePhotos() {
        var offered = Set((findings?.oldScreenshots ?? []).map(\.id) + (findings?.burstExtras ?? []).map(\.id))
        offered.formUnion(looks?.findings.offeredIDs ?? [])
        chosen.formIntersection(offered)
    }

    private func move() async {
        moving = true
        let asked = Array(chosen)
        result = await model.movePhotosToRecentlyDeleted(asked)
        moving = false
        if let current = looks {
            let gone = Set(asked).subtracting(model.photos.existing(asked))
            looks?.findings = current.findings.removing(gone)
        }
        await scan()
    }
}
