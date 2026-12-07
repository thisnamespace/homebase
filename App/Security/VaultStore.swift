import Foundation
import HomebaseCore

/// Reads and writes the sealed vault file. The file is encrypted with AES-GCM by HomebaseCore,
/// then also protected by iOS file protection, and kept out of iCloud and computer backups.
struct VaultStore {
    let fileURL: URL

    init(fileManager: FileManager = .default) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        fileURL = support.appendingPathComponent("Homebase", isDirectory: true).appendingPathComponent("vault.sealed")
    }

    func load(key: Data) throws -> Vault {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .fresh }
        let sealed = try Data(contentsOf: fileURL)
        return try VaultCrypto.open(sealed, key: key)
    }

    func save(_ vault: Vault, key: Data) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete])
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var folderURL = folder
        try folderURL.setResourceValues(excluded)

        let sealed = try VaultCrypto.seal(vault, key: key)
        try sealed.write(to: fileURL, options: [.atomic, .completeFileProtection])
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
