import Foundation
import InglenookCore
import ImageIO
import Photos
import UniformTypeIdentifiers

/// Copies of photos for the share sheet, and albums. A copy is the photo as it looks in Photos, edits
/// included, written to a temporary folder with where it was taken removed (`PhotoLocation`), unless the
/// person turned "Remove location" off. The folder is deleted when the share sheet closes, and any left
/// from before is deleted the next time. Nothing downloads from iCloud, and nothing about the photos is kept.
extension PhotoLibrarySource {
    /// Copies ready for the share sheet.
    struct ShareCopies: Identifiable {
        let folder: URL
        let files: [URL]
        /// Photos left out because their original is only in iCloud.
        let skippedInICloud: Int
        var id: URL { folder }
    }

    enum ShareError: LocalizedError {
        case nothingOnDevice
        case locationStayed

        var errorDescription: String? {
            switch self {
            case .nothingOnDevice: "These photos are only in iCloud, so there is nothing on this device to share. Open them in Photos first."
            case .locationStayed: "Inglenook couldn't take the location out of a photo, so it shared nothing."
            }
        }
    }

    /// Where share copies live until the share sheet closes.
    nonisolated static var shareRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("InglenookShare", isDirectory: true)
    }

    /// Copies of these photos for the share sheet. With `removeLocation`, every copy is checked after it is
    /// written, and if any location is left, nothing is shared.
    func shareCopies(_ ids: [String], removeLocation: Bool) async throws -> ShareCopies {
        guard allowed else { throw DeviceSourceError.notAllowed("your photos") }
        guard !ids.isEmpty else { throw DeviceSourceError.badArgument("list of photos") }
        return try await Task.detached(priority: .userInitiated) {
            Self.discardShareCopies()
            let folder = Self.shareRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            do {
                var files: [URL] = []
                var skipped = 0
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
                for index in 0..<assets.count {
                    guard let original = Self.imageData(assets.object(at: index)) else {
                        skipped += 1
                        continue
                    }
                    let data = removeLocation ? try Self.withoutLocation(original.data) : original.data
                    let ext = UTType(original.type)?.preferredFilenameExtension ?? "jpg"
                    let file = folder.appendingPathComponent("Photo \(files.count + 1).\(ext)")
                    try data.write(to: file, options: .atomic)
                    files.append(file)
                }
                guard !files.isEmpty else { throw ShareError.nothingOnDevice }
                return ShareCopies(folder: folder, files: files, skippedInICloud: skipped)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }.value
    }

    /// Deletes every share copy. Called when the share sheet closes and before new copies are made.
    nonisolated static func discardShareCopies() {
        try? FileManager.default.removeItem(at: shareRoot)
    }

    // MARK: Albums

    /// An album in Photos that can take photos. Read live; never stored.
    struct Album: Identifiable, Hashable {
        let id: String
        let title: String
    }

    /// The person's own albums that photos can be added to, by name.
    func albums() -> [Album] {
        guard allowed else { return [] }
        var albums: [Album] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
            .enumerateObjects { collection, _, _ in
                guard collection.canPerform(.addContent) else { return }
                albums.append(Album(id: collection.localIdentifier, title: collection.localizedTitle ?? "Untitled album"))
            }
        return albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Adds the photos to an album, or to a new album with this name. Only from the person's own tap on
    /// Clean up, after the Photos grant is checked for writes.
    func add(_ ids: [String], toAlbum album: Album?, newTitle: String) async throws -> String {
        guard allowed else { throw DeviceSourceError.notAllowed("your photos") }
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ids.isEmpty, album != nil || !title.isEmpty else { throw DeviceSourceError.badArgument("album") }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        let collection = album.flatMap {
            PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0.id], options: nil).firstObject
        }
        if album != nil, collection == nil { throw DeviceSourceError.invalid("That album is no longer in Photos.") }
        try await PHPhotoLibrary.shared().performChanges {
            let request = collection.map { PHAssetCollectionChangeRequest(for: $0) }
                ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            request?.addAssets(assets)
        }
        let name = collection?.localizedTitle ?? title
        return assets.count == 1 ? "Added 1 photo to \(name)." : "Added \(assets.count) photos to \(name)."
    }

    // MARK: Reading and writing copies. Plain functions, run off the main thread.

    /// The photo as it looks in Photos, from this device only. Nil when it is only in iCloud.
    nonisolated private static func imageData(_ asset: PHAsset) -> (data: Data, type: String)? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        var result: (Data, String)?
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, type, _, _ in
            if let data, let type { result = (data, type) }
        }
        return result
    }

    /// The same image with its location removed. First a lossless copy with the GPS and place fields left
    /// out; if a file type won't copy that way, the image is written again with the cleaned metadata.
    /// Either way the result is read back and checked.
    nonisolated static func withoutLocation(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) else { throw ShareError.locationStayed }
        if let copied = losslessCopy(source, type: type), hasNoLocation(copied) { return copied }
        if let written = rewritten(source, type: type), hasNoLocation(written) { return written }
        throw ShareError.locationStayed
    }

    nonisolated private static func losslessCopy(_ source: CGImageSource, type: CFString) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type, CGImageSourceGetCount(source), nil) else { return nil }
        var options: [CFString: Any] = [kCGImageMetadataShouldExcludeGPS: true]
        if let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            options[kCGImageDestinationMetadata] = cleaned(metadata)
            options[kCGImageDestinationMergeMetadata] = false
        }
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil) else { return nil }
        return output as Data
    }

    nonisolated private static func rewritten(_ source: CGImageSource, type: CFString) -> Data? {
        let count = CGImageSourceGetCount(source)
        let output = NSMutableData()
        guard count > 0, let destination = CGImageDestinationCreateWithData(output, type, count, nil) else { return nil }
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
            var properties = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]).map(PhotoLocation.removing) ?? [:]
            properties[kCGImageDestinationLossyCompressionQuality as String] = 0.95
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// The XMP metadata without the fields `PhotoLocation` calls place.
    nonisolated private static func cleaned(_ metadata: CGImageMetadata) -> CGImageMetadata {
        guard let mutable = CGImageMetadataCreateMutableCopy(metadata) else { return metadata }
        for path in placePaths(metadata) {
            CGImageMetadataRemoveTagWithPath(mutable, nil, path as CFString)
        }
        return mutable
    }

    nonisolated private static func placePaths(_ metadata: CGImageMetadata) -> [String] {
        let tags = (CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag]) ?? []
        return tags.compactMap { tag in
            guard let prefix = CGImageMetadataTagCopyPrefix(tag) as String?,
                  let name = CGImageMetadataTagCopyName(tag) as String?,
                  PhotoLocation.isPlace(xmpPrefix: prefix, name: name) else { return nil }
            return "\(prefix):\(name)"
        }
    }

    /// True when no image in the file has a GPS or place field left, in its properties or its XMP.
    nonisolated private static func hasNoLocation(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return false }
        for index in 0..<count {
            let properties = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]) ?? [:]
            guard PhotoLocation.found(in: properties).isEmpty else { return false }
            if let metadata = CGImageSourceCopyMetadataAtIndex(source, index, nil), !placePaths(metadata).isEmpty { return false }
        }
        return true
    }
}
