import CoreGraphics
import CoreLocation
import Foundation
import InglenookCore
import Photos
import Vision
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// The photo library, read live with PhotoKit on the device. Inglenook reads dates, types, burst marks,
/// favourites and whether a photo is on this device, and for near-duplicates, blur and look-up, small
/// local previews measured with Vision. Places are read only to find photos near another photo, and are
/// never shown, sent or looked up. It downloads nothing from iCloud. What it finds stays in memory while
/// the Clean up or Find screen is open (rule 6).
/// Deletes run only after `ActionValidator` and the person's tap, and Photos then asks as well.
@MainActor
final class PhotoLibrarySource {
    enum Access: Equatable {
        case notAsked
        case full
        /// The person chose some photos. Clean-up works on those.
        case limited
        case denied
    }

    var access: Access {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined: .notAsked
        case .authorized: .full
        case .limited: .limited
        default: .denied
        }
    }

    var allowed: Bool { access == .full || access == .limited }

    /// Asks for the whole library; limited access, which the person may choose instead, also works.
    func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    /// Old screenshots and burst extras, decided by `PhotoCleanupRules`.
    func scan(now: Date = Date()) async throws -> PhotoCleanupFindings {
        guard allowed else { throw DeviceSourceError.notAllowed("your photos") }
        return await Task.detached(priority: .userInitiated) {
            var photos = Self.readLibrary()
            // Only the photos the rules would offer are checked for being on the device.
            let offered = PhotoCleanupRules.findings(in: photos, now: now)
            let toCheck = Set((offered.oldScreenshots + offered.burstExtras).map(\.id))
            let assets = Self.assets(Array(toCheck))
            let inICloud = Set(assets.filter { !Self.isOnDevice($0) }.map(\.localIdentifier))
            if !inICloud.isEmpty {
                photos = photos.map { inICloud.contains($0.id) ? Self.facts(for: $0, onDevice: false) : $0 }
            }
            return PhotoCleanupRules.findings(in: photos, now: now)
        }.value
    }

    /// What the look scan found, and how long it took.
    struct LookScan {
        var findings: PhotoLookFindings
        var summary: PhotoScanSummary
        var skippedInICloud: Int
    }

    /// Near-duplicates and blurry shots, decided by `PhotoLookRules`. Reads a preview about 512 pixels
    /// across for each photo taken within 10 minutes of another, from this device only, and measures it
    /// with Vision and a sharpness score. Previews and measures are dropped when the scan ends.
    /// Stops when the task is cancelled, for example when the Clean up screen closes.
    /// - Parameter progress: photos measured so far and the total, called from a background thread.
    func scanLooks(progress: @escaping @Sendable (Int, Int) -> Void) async throws -> LookScan {
        guard allowed else { throw DeviceSourceError.notAllowed("your photos") }
        let work = Task.detached(priority: .userInitiated) { () throws -> LookScan in
            let clock = ContinuousClock()
            let started = clock.now
            // A normal fetch: hidden photos aren't read, and a burst shows only its cover photo.
            var photos: [PhotoFacts] = []
            var assets: [String: PHAsset] = [:]
            PHAsset.fetchAssets(with: .image, options: nil).enumerateObjects { asset, _, _ in
                photos.append(Self.facts(for: asset, onDevice: true))
                assets[asset.localIdentifier] = asset
            }
            let groups = PhotoLookRules.groupsToCompare(photos)
            let total = groups.reduce(0) { $0 + $1.count }
            progress(0, total)

            let request = GenerateImageFeaturePrintRequest()
            var looks: [String: PhotoLook] = [:]
            var skipped = 0
            var done = 0
            for photo in groups.joined() {
                try Task.checkCancellation()
                defer {
                    done += 1
                    progress(done, total)
                }
                guard let asset = assets[photo.id] else { continue }
                guard Self.isOnDevice(asset) else {
                    skipped += 1
                    continue
                }
                guard let image = Self.preview(of: asset),
                      let observation = try? await request.perform(on: image),
                      let print = Self.floats(observation),
                      let grey = Self.greyscale(image) else { continue }
                looks[photo.id] = PhotoLook(
                    id: photo.id, featurePrint: print,
                    sharpness: PhotoLookRules.sharpness(grey: grey.pixels, width: grey.width, height: grey.height))
            }
            let seconds = (clock.now - started) / .seconds(1)
            return LookScan(
                findings: PhotoLookRules.findings(groups: groups, looks: looks),
                summary: PhotoScanSummary(photos: photos.count, compared: total, seconds: seconds),
                skippedInICloud: skipped)
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }

    /// The ids of these photos still in the library, for after a move.
    func existing(_ ids: [String]) -> Set<String> {
        Set(Self.assets(ids).map(\.localIdentifier))
    }

    // MARK: Look up

    /// What a search found, and how much it looked inside.
    struct Search {
        var photos: [FoundPhoto]
        /// Photos whose previews were read to find labels or text.
        var lookedInside: Int
        var skippedInICloud: Int
        var seconds: Double
    }

    /// Photos matching a parsed line. Dates, kinds and marks come from metadata, across the library.
    /// Labels and text need a look inside: a preview from this device, read with Vision, over the line's
    /// own dates or else `range`, newest first, up to `lookLimit` photos. On iOS 27 and macOS 27 a photo's
    /// caption and keywords from Photos count too. Hidden photos are left out. Nothing is kept.
    /// - Parameter progress: photos looked at so far and the total, called from a background thread.
    func search(_ query: PhotoQuery, range: PhotoLookRange, lookLimit: Int? = nil, now: Date = Date(),
                progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> Search {
        guard allowed else { throw DeviceSourceError.notAllowed("your photos") }
        let calendar = Calendar.current
        let work = Task.detached(priority: .userInitiated) { () throws -> Search in
            let clock = ContinuousClock()
            let started = clock.now
            let interval: DateInterval? = query.needsLooking
                ? query.lookInterval(range, now: now, calendar: calendar)
                : (query.hasDates ? DateInterval(start: query.from ?? .distantPast, end: query.until ?? .distantFuture) : nil)

            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            var predicates: [NSPredicate] = []
            if let interval {
                predicates.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@",
                                              interval.start as NSDate, interval.end as NSDate))
            }
            if query.kinds.contains(.favourite) { predicates.append(NSPredicate(format: "isFavorite == YES")) }
            if !predicates.isEmpty { options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates) }
            let selfies = query.kinds.contains(.selfie) ? Self.selfieIDs() : []

            var candidates: [(asset: PHAsset, kinds: Set<PhotoKind>)] = []
            PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
                let kinds = Self.kinds(of: asset, selfies: selfies)
                if query.matches(created: asset.creationDate, kinds: kinds) { candidates.append((asset, kinds)) }
            }
            guard query.needsLooking else {
                let photos = candidates.map {
                    FoundPhoto(id: $0.asset.localIdentifier, created: $0.asset.creationDate, kinds: $0.kinds)
                }
                return Search(photos: photos, lookedInside: 0, skippedInICloud: 0, seconds: (clock.now - started) / .seconds(1))
            }

            if let lookLimit, candidates.count > lookLimit { candidates = Array(candidates.prefix(lookLimit)) }
            progress(0, candidates.count)
            var photos: [FoundPhoto] = []
            var looked = 0
            var skipped = 0
            for (done, candidate) in candidates.enumerated() {
                try Task.checkCancellation()
                defer { progress(done + 1, candidates.count) }
                let asset = candidate.asset
                // The caption and keywords the person wrote in Photos come first: they need no pixels.
                let written = Self.captionAndKeywords(asset)
                var seen = Set(written.keywords)
                let writtenText = ([written.caption ?? ""] + written.keywords).joined(separator: "\n")
                var textFound = query.text.isEmpty || query.matchesText(writtenText)
                var labels = query.matchedLabels(seen)
                if !textFound || labels == nil {
                    guard Self.isOnDevice(asset) else {
                        skipped += 1
                        continue
                    }
                    guard let image = Self.preview(of: asset, side: query.text.isEmpty ? 512 : 1024) else { continue }
                    looked += 1
                    if labels == nil {
                        seen.formUnion(await Self.classify(image))
                        labels = query.matchedLabels(seen)
                        if labels == nil { continue }
                    }
                    if !textFound {
                        textFound = query.matchesText(writtenText + "\n" + (await Self.recogniseText(image)))
                    }
                }
                if textFound, let labels {
                    photos.append(FoundPhoto(id: asset.localIdentifier, created: asset.creationDate,
                                             kinds: candidate.kinds, labels: labels))
                }
            }
            return Search(photos: photos, lookedInside: looked, skippedInICloud: skipped,
                          seconds: (clock.now - started) / .seconds(1))
        }
        return try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            work.cancel()
        }
    }

    /// Photos taken within a kilometre of this one, newest first. Places are compared on the device and
    /// never shown, sent or turned into a name. Empty when the photo has no location.
    func near(_ id: String) async throws -> [FoundPhoto] {
        guard allowed else { throw DeviceSourceError.notAllowed("your photos") }
        return await Task.detached(priority: .userInitiated) { () -> [FoundPhoto] in
            guard let origin = Self.assets([id]).first?.location.map(Self.place) else { return [] }
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            var found: [FoundPhoto] = []
            PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
                guard asset.localIdentifier != id, let location = asset.location,
                      origin.isNear(Self.place(location)) else { return }
                found.append(FoundPhoto(id: asset.localIdentifier, created: asset.creationDate,
                                        kinds: Self.kinds(of: asset, selfies: [])))
            }
            return found
        }.value
    }

    /// A preview of one photo from this device, to show in Find. Never downloads: nil when the photo
    /// is only in iCloud.
    func image(_ id: String, side: CGFloat) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            Self.assets([id]).first.flatMap { Self.preview(of: $0, side: side) }
        }.value
    }

    /// `photos.find`, for any brain: ids, dates and labels only. Kinds and dates across the library; labels
    /// over the line's dates or the last 30 days, at most `PhotoFindReply.brainLookLimit` photos. Never the
    /// text in a photo, never places.
    func find(_ arguments: [String: String]) async throws -> String {
        let query = PhotoQuery.parse(arguments["query"] ?? "", now: Date())
        // Nothing a brain may search by: no kind, date or label. Text alone would hint at what photos say.
        if query.withoutText.isEmpty { return PhotoFindReply.text([], query: query) }
        let result = try await search(query.withoutText, range: PhotoFindReply.brainRange,
                                      lookLimit: PhotoFindReply.brainLookLimit)
        return PhotoFindReply.text(result.photos, query: query)
    }

    /// `photos.delete`. Called only after `ActionValidator` and the person's tap. Photos shows its own alert,
    /// and the photos go to Recently Deleted.
    func delete(ids: [String]) async throws -> String {
        guard allowed else { throw DeviceSourceError.notAllowed("your photos") }
        guard !ids.isEmpty else { throw DeviceSourceError.badArgument("list of photos") }

        let check = await Task.detached(priority: .userInitiated) { () -> (allowed: [String], heldBack: Int) in
            // The photos as they are now, and the rest of their bursts, so the rules see each burst whole.
            let asked = Self.assets(ids)
            let burstIDs = Set(asked.compactMap(\.burstIdentifier))
            var library = asked.map { Self.facts(for: $0, onDevice: true) }
            for burstID in burstIDs {
                library += Self.burstMembers(burstID).map { Self.facts(for: $0, onDevice: true) }
            }
            return PhotoCleanupRules.checkDelete(ids, library: library)
        }.value

        guard !check.allowed.isEmpty else {
            throw DeviceSourceError.invalid("Inglenook didn't move anything: favourites, hidden photos and the last photo of a burst always stay.")
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: check.allowed, options: Self.includingHidden())
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch let error as NSError where error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.userCancelled.rawValue {
            return "Nothing was moved."
        }
        var message = PhotoCleanupRules.movedMessage(check.allowed.count)
        if check.heldBack > 0 {
            message += " \(check.heldBack) stayed: favourites, hidden photos, the last of a burst, or photos no longer there."
        }
        return message
    }

    // MARK: Reading. Plain functions, run off the main thread.

    /// Every screenshot's metadata, and every photo in each burst. Hidden photos are read too, so the rules
    /// can keep them; iOS leaves them out of a normal fetch.
    nonisolated private static func readLibrary() -> [PhotoFacts] {
        var photos: [PhotoFacts] = []
        var burstIDs = Set<String>()
        let all = PHAsset.fetchAssets(with: .image, options: includingHidden())
        all.enumerateObjects { asset, _, _ in
            if let burstID = asset.burstIdentifier {
                burstIDs.insert(burstID)
            } else if asset.mediaSubtypes.contains(.photoScreenshot) {
                photos.append(facts(for: asset, onDevice: true))
            }
        }
        for burstID in burstIDs.sorted() {
            photos += burstMembers(burstID).map { facts(for: $0, onDevice: true) }
        }
        return photos
    }

    nonisolated private static func burstMembers(_ burstID: String) -> [PHAsset] {
        let options = includingHidden()
        options.includeAllBurstAssets = true
        var members: [PHAsset] = []
        PHAsset.fetchAssets(withBurstIdentifier: burstID, options: options).enumerateObjects { asset, _, _ in
            members.append(asset)
        }
        return members
    }

    nonisolated private static func assets(_ ids: [String]) -> [PHAsset] {
        guard !ids.isEmpty else { return [] }
        var result: [PHAsset] = []
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: includingHidden()).enumerateObjects { asset, _, _ in
            result.append(asset)
        }
        return result
    }

    nonisolated private static func includingHidden() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        return options
    }

    nonisolated private static func facts(for asset: PHAsset, onDevice: Bool) -> PhotoFacts {
        PhotoFacts(
            id: asset.localIdentifier,
            created: asset.creationDate,
            isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
            isFavourite: asset.isFavorite,
            isHidden: asset.isHidden,
            isEdited: asset.hasAdjustments,
            burstID: asset.burstIdentifier,
            isBurstUserPick: asset.burstSelectionTypes.contains(.userPick),
            isBurstAutoPick: asset.burstSelectionTypes.contains(.autoPick),
            isOnDevice: onDevice)
    }

    /// Same facts, with `isOnDevice` set. Used once the scan knows a photo is only in iCloud.
    nonisolated private static func facts(for photo: PhotoFacts, onDevice: Bool) -> PhotoFacts {
        PhotoFacts(id: photo.id, created: photo.created, isScreenshot: photo.isScreenshot, isFavourite: photo.isFavourite,
                   isHidden: photo.isHidden, isEdited: photo.isEdited, burstID: photo.burstID,
                   isBurstUserPick: photo.isBurstUserPick, isBurstAutoPick: photo.isBurstAutoPick, isOnDevice: onDevice)
    }

    /// A preview about 512 pixels across, or `side`, from what is on this device. Never downloads.
    nonisolated private static func preview(of asset: PHAsset, side: CGFloat = 512) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        var preview: CGImage?
        PHImageManager.default().requestImage(
            for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options
        ) { image, _ in
            #if os(iOS)
            preview = image?.cgImage
            #elseif os(macOS)
            preview = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            #endif
        }
        return preview
    }

    nonisolated private static func kinds(of asset: PHAsset, selfies: Set<String>) -> Set<PhotoKind> {
        var kinds: Set<PhotoKind> = []
        let subtypes = asset.mediaSubtypes
        if subtypes.contains(.photoScreenshot) { kinds.insert(.screenshot) }
        if subtypes.contains(.photoLive) { kinds.insert(.live) }
        if subtypes.contains(.photoDepthEffect) { kinds.insert(.portrait) }
        if subtypes.contains(.photoPanorama) { kinds.insert(.panorama) }
        if asset.burstIdentifier != nil { kinds.insert(.burst) }
        if asset.isFavorite { kinds.insert(.favourite) }
        if asset.hasAdjustments { kinds.insert(.edited) }
        if selfies.contains(asset.localIdentifier) { kinds.insert(.selfie) }
        return kinds
    }

    /// The ids in Photos' own Selfies album.
    nonisolated private static func selfieIDs() -> Set<String> {
        var ids = Set<String>()
        let albums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumSelfPortraits, options: nil)
        albums.enumerateObjects { album, _, _ in
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        }
        return ids
    }

    nonisolated private static func place(_ location: CLLocation) -> PhotoPlace {
        PhotoPlace(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    /// The caption and keywords the person gave a photo in Photos, from iOS 27 and macOS 27. Keywords lowercased.
    nonisolated private static func captionAndKeywords(_ asset: PHAsset) -> (caption: String?, keywords: [String]) {
        if #available(iOS 27, macOS 27, *) {
            let metadata = asset.extendedMetadata
            return (metadata.caption, metadata.keywords.map { $0.lowercased() })
        }
        return (nil, [])
    }

    /// Vision's labels for a preview, kept only where Vision is confident.
    nonisolated private static func classify(_ image: CGImage) async -> Set<String> {
        guard let observations = try? await ClassifyImageRequest().perform(on: image) else { return [] }
        return Set(observations.filter {
            $0.hasPrecisionRecallCurve ? $0.hasMinimumRecall(0.01, forPrecision: 0.9) : $0.confidence >= 0.5
        }.map(\.identifier))
    }

    /// The text Vision reads in a preview, a line per piece. Used for one comparison, then dropped.
    nonisolated private static func recogniseText(_ image: CGImage) async -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        guard let observations = try? await request.perform(on: image) else { return "" }
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// The feature print as plain numbers, so the core can compare them.
    nonisolated private static func floats(_ observation: FeaturePrintObservation) -> [Float]? {
        switch observation.elementType {
        case .float:
            return observation.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        case .double:
            return observation.data.withUnsafeBytes { $0.bindMemory(to: Double.self).map { Float($0) } }
        @unknown default:
            return nil
        }
    }

    /// The preview drawn into one byte a pixel of grey, for the sharpness score.
    nonisolated private static func greyscale(_ image: CGImage) -> (pixels: [UInt8], width: Int, height: Int)? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (pixels, width, height) : nil
    }

    /// True when the photo's original is on this device. PhotoKit has no public flag for this, so it asks
    /// for the original with network access off and stops at the first bytes: nothing is downloaded,
    /// kept or looked at. PhotoKit answers "network access required" for a photo only in iCloud.
    nonisolated private static func isOnDevice(_ asset: PHAsset) -> Bool {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let original = resources.first(where: { $0.type == .photo }) ?? resources.first else { return false }

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        let answer = OnceAnswer()
        let manager = PHAssetResourceManager.default()
        let requestID = manager.requestData(for: original, options: options) { _ in
            answer.give(true)
        } completionHandler: { error in
            // An error other than "in iCloud" (the cancel above included) leaves the first answer standing.
            let inICloud = (error as NSError?).map {
                $0.domain == PHPhotosErrorDomain && $0.code == PHPhotosError.networkAccessRequired.rawValue
            } ?? false
            answer.give(!inICloud && error == nil)
        }
        let onDevice = answer.wait()
        manager.cancelDataRequest(requestID)
        return onDevice
    }
}

/// The first answer from PhotoKit's callbacks, which arrive on its own queue.
private final class OnceAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var value: Bool?

    @discardableResult
    func give(_ answer: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard value == nil else { return false }
        value = answer
        done.signal()
        return true
    }

    func wait() -> Bool {
        done.wait()
        lock.lock()
        defer { lock.unlock() }
        return value ?? false
    }
}
