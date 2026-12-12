import Foundation
import InglenookCore

/// Reads and writes the sealed vault file. The file is encrypted with AES-GCM by InglenookCore,
/// protected by iOS file protection on iPhone and iPad, and kept out of iCloud, computer and
/// Time Machine backups.
struct VaultStore {
    let fileURL: URL

    init(fileManager: FileManager = .default) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        fileURL = support.appendingPathComponent("Inglenook", isDirectory: true).appendingPathComponent("vault.sealed")
    }

    func load(key: Data) throws -> Vault {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .fresh }
        let sealed = try Data(contentsOf: fileURL)
        return try VaultCrypto.open(sealed, key: key)
    }

    func save(_ vault: Vault, key: Data) throws {
        let folder = fileURL.deletingLastPathComponent()
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
        #else
        let attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        #endif
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var folderURL = folder
        try folderURL.setResourceValues(excluded)

        let sealed = try VaultCrypto.seal(vault, key: key)
        #if os(iOS)
        try sealed.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        // macOS has no per-file protection classes: the sealed bytes and the sandbox protect it.
        try sealed.write(to: fileURL, options: [.atomic])
        #endif
        var fileURLCopy = fileURL
        try fileURLCopy.setResourceValues(excluded)
    }

    /// Wipes the vault file. The Keychain key is left alone; without the file it protects nothing.
    func erase() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
