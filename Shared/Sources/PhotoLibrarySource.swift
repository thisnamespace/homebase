import CoreGraphics
import Foundation
import HomebaseCore
import Photos
import Vision
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// The photo library, read live with PhotoKit on the device. Homebase reads dates, types, burst marks,
/// favourites and whether a photo is on this device, and for near-duplicates and blur, small local
/// previews measured with Vision. Never places, and it downloads nothing from iCloud. What it finds
/// stays in memory while the Clean up screen is open (rule 6).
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

    /// `photos.find`: ids, dates and labels only.
    func find(_ arguments: [String: String]) async throws -> String {
        let findings = try await scan()
        return PhotoCleanupRules.findReply(findings, query: arguments["query"] ?? "")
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
            throw DeviceSourceError.invalid("Homebase didn't move anything: favourites, hidden photos and the last photo of a burst always stay.")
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

    /// A preview about 512 pixels across, from what is on this device. Never downloads.
    nonisolated private static func preview(of asset: PHAsset) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        var preview: CGImage?
        PHImageManager.default().requestImage(
            for: asset, targetSize: CGSize(width: 512, height: 512), contentMode: .aspectFit, options: options
        ) { image, _ in
            #if os(iOS)
            preview = image?.cgImage
            #elseif os(macOS)
            preview = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            #endif
        }
        return preview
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
