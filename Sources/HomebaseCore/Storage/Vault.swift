import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Everything Homebase keeps between launches. Calendar and reminder data are not copied in:
/// they are read live from the device each time.
public struct Vault: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public static let maxLedgerRecords = 500

    public var version: Int
    public var policy: AccessPolicy
    public var brain: BrainSettings
    public var homeAssistantHost: String
    /// Calendar or reminder list identifier mapped to a family member's name.
    public var personTags: [String: String]
    public var skills: [Skill]
    public var memory: [MemoryItem]
    public private(set) var ledger: [EgressRecord]

    public init(
        policy: AccessPolicy = AccessPolicy(),
        brain: BrainSettings = .onDevice,
        homeAssistantHost: String = "",
        personTags: [String: String] = [:],
        skills: [Skill] = [],
        memory: [MemoryItem] = [],
        ledger: [EgressRecord] = []
    ) {
        self.version = Vault.currentVersion
        self.policy = policy
        self.brain = brain
        self.homeAssistantHost = homeAssistantHost
        self.personTags = personTags
        self.skills = skills
        self.memory = memory
        self.ledger = ledger
    }

    /// A new install: every connector off, the on-device brain, nothing stored.
    public static let fresh = Vault()

    public var people: [String] {
        Array(Set(personTags.values)).sorted()
    }

    public var networkGuard: NetworkGuard {
        NetworkGuard(policy: policy, brain: brain, homeAssistantHost: homeAssistantHost)
    }

    public mutating func record(_ record: EgressRecord) {
        ledger.insert(record, at: 0)
        if ledger.count > Vault.maxLedgerRecords { ledger.removeLast(ledger.count - Vault.maxLedgerRecords) }
    }

    public mutating func clearLedger() { ledger.removeAll() }
}

public enum VaultError: Error, Equatable, Sendable {
    case wrongKeySize
    case cannotOpen
}

/// AES-256-GCM over the vault's JSON. The key lives in the Keychain behind Face ID or Touch ID;
/// this type only ever sees it in memory while the app is unlocked.
public enum VaultCrypto {
    public static func newKey() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    public static func seal(_ vault: Vault, key: Data) throws -> Data {
        guard key.count == 32 else { throw VaultError.wrongKeySize }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let plain = try encoder.encode(vault)
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: key))
        guard let combined = box.combined else { throw VaultError.cannotOpen }
        return combined
    }

    public static func open(_ sealed: Data, key: Data) throws -> Vault {
        guard key.count == 32 else { throw VaultError.wrongKeySize }
        do {
            let box = try AES.GCM.SealedBox(combined: sealed)
            let plain = try AES.GCM.open(box, using: SymmetricKey(data: key))
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Vault.self, from: plain)
        } catch {
            throw VaultError.cannotOpen
        }
    }
}
