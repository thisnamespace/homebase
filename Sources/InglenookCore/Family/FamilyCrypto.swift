import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Inglenook's own encryption for the family channel (docs/plans/family.md, section 2). iCloud
// shared data is only end-to-end encrypted when every participant has Advanced Data Protection
// on, so Inglenook seals each item itself and only family devices hold the key.
//
// - Each device has a Curve25519 key pair. The private half stays in this device's Keychain.
// - The family key is 256 bits with an epoch number. It is wrapped with HPKE for each approved device.
// - Each item is sealed with AES-GCM. Its record name, record type and epoch are associated data,
//   so a sealed item moved to another record, or replayed under another epoch, fails to open.
// - The safety code is 8 digits worked out from every device's public key. Two people compare it
//   in person or on FaceTime, so no one, Apple included, can slip in a key.
//
// CryptoKit on Apple platforms; swift-crypto's `Crypto` on Linux, which has the same API and HPKE.

public enum FamilyCryptoError: Error, Equatable, Sendable {
    case badKey
    case malformedBox
    /// The sealed item belongs to another epoch than the key offered.
    case wrongEpoch(box: UInt32, key: UInt32)
    /// The wrapped key was made for another device.
    case notForThisDevice
    /// Authentication failed: the wrong key, a moved box, or tampering.
    case cannotOpen
}

/// This device's key pair. Store `rawRepresentation` in the Keychain, this device only.
public struct FamilyDeviceKey: Sendable {
    let privateKey: Curve25519.KeyAgreement.PrivateKey

    public init() {
        privateKey = Curve25519.KeyAgreement.PrivateKey()
    }

    public init(rawRepresentation: Data) throws {
        do { privateKey = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: rawRepresentation) } catch {
            throw FamilyCryptoError.badKey
        }
    }

    /// The private key, for the Keychain only. Never shared or synced.
    public var rawRepresentation: Data { privateKey.rawRepresentation }

    /// The public key, 32 bytes, shared in the member's record.
    public var publicKey: Data { privateKey.publicKey.rawRepresentation }
}

/// The family key for one epoch. A new epoch starts whenever a device leaves or is removed.
public struct FamilyKey: Sendable {
    public static let byteCount = 32

    public let epoch: UInt32
    let key: SymmetricKey

    /// A fresh random key.
    public init(epoch: UInt32) {
        self.epoch = epoch
        key = SymmetricKey(size: .bits256)
    }

    /// A known key, as unwrapped or in a test vector.
    public init(epoch: UInt32, rawRepresentation: Data) throws {
        guard rawRepresentation.count == Self.byteCount else { throw FamilyCryptoError.badKey }
        self.epoch = epoch
        key = SymmetricKey(data: rawRepresentation)
    }

    var rawRepresentation: Data { key.withUnsafeBytes { Data($0) } }

    /// The next epoch's key, wrapped for each device that stays. Devices left out can't open
    /// anything sealed with it. Live items are then sealed again with `reseal`.
    public func rotated(for devices: [UUID: Data]) throws -> (key: FamilyKey, wrapped: [FamilyWrappedKey]) {
        guard epoch < .max else { throw FamilyCryptoError.badKey }
        let next = FamilyKey(epoch: epoch + 1)
        let wrapped = try devices.keys.sorted { $0.uuidString < $1.uuidString }.map { id in
            try next.wrap(forDevice: id, publicKey: devices[id]!)
        }
        return (next, wrapped)
    }

    // MARK: Wrapping

    static let wrapSuite = HPKE.Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .AES_GCM_256)
    // The "homebase-" labels in this file are protocol constants from before the rename, pinned
    // by the test vectors. Nobody sees them; changing one breaks every family's keys.
    static let wrapInfo = Data("homebase-family-key-v1".utf8)

    /// Wraps this key for one approved device with HPKE. Any approved device may do this, for a
    /// new device or one that lost its key.
    public func wrap(forDevice deviceID: UUID, publicKey: Data) throws -> FamilyWrappedKey {
        let recipient: Curve25519.KeyAgreement.PublicKey
        do { recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey) } catch {
            throw FamilyCryptoError.badKey
        }
        var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: Self.wrapSuite, info: Self.wrapInfo)
        let ciphertext = try sender.seal(rawRepresentation, authenticating: FamilyWrappedKey.associatedData(epoch: epoch, deviceID: deviceID))
        return FamilyWrappedKey(epoch: epoch, deviceID: deviceID, encapsulatedKey: sender.encapsulatedKey, ciphertext: ciphertext)
    }

    // MARK: Sealing

    static let boxVersion: UInt8 = 1
    static let nonceLength = 12
    static let tagLength = 16
    static let headerLength = 1 + 4

    /// Seals one item. The result goes in the record's `encryptedValues["box"]`.
    /// Layout: version (1 byte), epoch (4 bytes, big-endian), nonce (12), ciphertext, tag (16).
    public func seal(_ plaintext: Data, recordName: String, recordType: String) throws -> Data {
        try seal(plaintext, recordName: recordName, recordType: recordType, nonce: AES.GCM.Nonce())
    }

    /// With a chosen nonce, for test vectors only. A nonce must never be used twice with one key.
    func seal(_ plaintext: Data, recordName: String, recordType: String, nonce: AES.GCM.Nonce) throws -> Data {
        let aad = Self.associatedData(recordName: recordName, recordType: recordType, epoch: epoch)
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)
        guard let combined = sealed.combined else { throw FamilyCryptoError.malformedBox }
        var box = Data([Self.boxVersion])
        box.append(contentsOf: Self.bigEndian(epoch))
        box.append(combined)
        return box
    }

    /// Opens a sealed item, checking it belongs to this record, this type and this key's epoch.
    public func open(_ box: Data, recordName: String, recordType: String) throws -> Data {
        let boxEpoch = try Self.epoch(of: box)
        guard boxEpoch == epoch else { throw FamilyCryptoError.wrongEpoch(box: boxEpoch, key: epoch) }
        let aad = Self.associatedData(recordName: recordName, recordType: recordType, epoch: epoch)
        do {
            let sealed = try AES.GCM.SealedBox(combined: Data(box.dropFirst(Self.headerLength)))
            return try AES.GCM.open(sealed, using: key, authenticating: aad)
        } catch {
            throw FamilyCryptoError.cannotOpen
        }
    }

    /// Opens an item sealed in an earlier epoch and seals it again with this key.
    public func reseal(_ box: Data, from old: FamilyKey, recordName: String, recordType: String) throws -> Data {
        try seal(old.open(box, recordName: recordName, recordType: recordType), recordName: recordName, recordType: recordType)
    }

    /// Which epoch's key a sealed item needs, read without opening it.
    public static func epoch(of box: Data) throws -> UInt32 {
        let bytes = [UInt8](box)
        guard bytes.count >= headerLength + nonceLength + tagLength, bytes[0] == boxVersion else {
            throw FamilyCryptoError.malformedBox
        }
        return bytes[1...4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// The associated data: a label, then the record type and record name each with a 4-byte
    /// length, then the epoch. Lengths stop one field's bytes being read as another's.
    static func associatedData(recordName: String, recordType: String, epoch: UInt32) -> Data {
        var data = Data("homebase-family-item-v1".utf8)
        for field in [recordType, recordName] {
            let bytes = Data(field.utf8)
            data.append(contentsOf: bigEndian(UInt32(bytes.count)))
            data.append(bytes)
        }
        data.append(contentsOf: bigEndian(epoch))
        return data
    }

    static func bigEndian(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }
}

/// The family key wrapped for one device. Stored in the shared zone; only that device can open it.
public struct FamilyWrappedKey: Codable, Sendable, Hashable {
    public var epoch: UInt32
    public var deviceID: UUID
    public var encapsulatedKey: Data
    public var ciphertext: Data

    public init(epoch: UInt32, deviceID: UUID, encapsulatedKey: Data, ciphertext: Data) {
        self.epoch = epoch
        self.deviceID = deviceID
        self.encapsulatedKey = encapsulatedKey
        self.ciphertext = ciphertext
    }

    /// Opens the wrapped key with this device's private key. The epoch and device id are bound
    /// in, so a wrapped key can't be relabelled for another device or epoch.
    public func unwrap(with deviceKey: FamilyDeviceKey, deviceID: UUID) throws -> FamilyKey {
        guard deviceID == self.deviceID else { throw FamilyCryptoError.notForThisDevice }
        let raw: Data
        do {
            var recipient = try HPKE.Recipient(privateKey: deviceKey.privateKey, ciphersuite: FamilyKey.wrapSuite,
                                               info: FamilyKey.wrapInfo, encapsulatedKey: encapsulatedKey)
            raw = try recipient.open(ciphertext, authenticating: Self.associatedData(epoch: epoch, deviceID: deviceID))
        } catch {
            throw FamilyCryptoError.cannotOpen
        }
        return try FamilyKey(epoch: epoch, rawRepresentation: raw)
    }

    static func associatedData(epoch: UInt32, deviceID: UUID) -> Data {
        var data = Data("homebase-family-key-v1".utf8)
        data.append(contentsOf: FamilyKey.bigEndian(epoch))
        data.append(Data(deviceID.uuidString.utf8))
        return data
    }
}

/// The 8 digits both phones show when a device joins. Worked out from every device's public key,
/// sorted, so the order doesn't matter and changing any key changes the code.
public enum FamilySafetyCode {
    static let label = Data("homebase-safety-code-v1".utf8)

    /// Eight digits, such as "40312597".
    public static func digits(for publicKeys: [Data]) throws -> String {
        guard !publicKeys.isEmpty, publicKeys.allSatisfy({ $0.count == 32 }) else { throw FamilyCryptoError.badKey }
        let sorted = Set(publicKeys).sorted { $0.lexicographicallyPrecedes($1) }
        var input = label
        input.append(contentsOf: FamilyKey.bigEndian(UInt32(sorted.count)))
        for key in sorted { input.append(key) }
        let value = SHA256.hash(data: input).prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let number = String(value % 100_000_000)
        return String(repeating: "0", count: 8 - number.count) + number
    }

    /// For the screen: "4031 2597".
    public static func display(for publicKeys: [Data]) throws -> String {
        let code = try digits(for: publicKeys)
        return "\(code.prefix(4)) \(code.suffix(4))"
    }
}
