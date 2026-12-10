import HomebaseCore
import SwiftUI

/// Old screenshots and burst extras, found on the device. The person picks what goes; nothing is chosen
/// for them. What the scan found is held here only while the screen is open.
struct PhotoCleanupView: View {
    @Environment(AppModel.self) private var model
    @State private var findings: PhotoCleanupFindings?
    @State private var failure: String?
    @State private var chosen: Set<String> = []
    @State private var moving = false
    @State private var result: String?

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
        .task { await scan() }
    }

    @ViewBuilder
    private func found(_ findings: PhotoCleanupFindings) -> some View {
        if findings.isEmpty {
            EmptyState(title: "Nothing to clean up", systemImage: "checkmark.circle",
                       message: "No screenshots older than 30 days and no extra burst shots.")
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

        Section {
            Button(PhotoCleanupRules.moveLabel(chosen.count), role: .destructive) {
                Task { await move() }
            }
            .disabled(chosen.isEmpty || moving || !canMove)
            if let result { Text(result) }
        } footer: {
            FooterText(footerText(findings))
        }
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
        if findings.skippedInICloud > 0 {
            let count = findings.skippedInICloud
            lines.append("\(count) \(count == 1 ? "photo is" : "photos are") only in iCloud, so Homebase left \(count == 1 ? "it" : "them") out.")
        }
        if model.photos.access == .limited {
            lines.append("Homebase can see only the photos you chose for it. You can change this in the Settings app, under Privacy, Photos.")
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
        // Drop choices for photos that are gone.
        let offered = Set((findings?.oldScreenshots ?? []).map(\.id) + (findings?.burstExtras ?? []).map(\.id))
        chosen.formIntersection(offered)
    }

    private func move() async {
        moving = true
        result = await model.movePhotosToRecentlyDeleted(Array(chosen))
        moving = false
        await scan()
    }
}
