import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Everything Inglenook keeps between launches. Calendar and reminder data are not copied in:
/// they are read live from the device each time.
public struct Vault: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public static let maxLedgerRecords = 500
    /// Inglenook reads the last 30 days of mail, so this many ids covers a busy inbox.
    public static let maxHandledMailIDs = 2000

    public var version: Int
    public var policy: AccessPolicy
    public var brain: BrainSettings
    public var homeAssistantHost: String
    /// Calendar or reminder list identifier mapped to a family member's name.
    public var personTags: [String: String]
    public var skills: [Skill]
    public var memory: [MemoryItem]
    public private(set) var ledger: [EgressRecord]
    /// Changes made without asking, newest first. No titles or names (rule 6).
    public private(set) var actionLog: [ActionRecord]
    /// Mac only: lets AI apps on this Mac, such as Claude Desktop, use Inglenook as a connector.
    /// They see each source at its cloud visibility, as a cloud brain would. Off by default.
    public var localConnectorEnabled: Bool
    /// What may show outside Inglenook's lock: the morning notification, the widget and Siri. Off by default.
    public var briefing: BriefingSettings
    /// Reads answers in Ask aloud with the voice on this device. Off by default.
    public var readAnswersAloud: Bool
    /// The voice answers are read in, and where the speaking mark rests.
    public var voice: VoiceSettings
    /// Ids of emails the user has added from or skipped, newest first, so they aren't offered again.
    /// The only thing from mail the vault keeps: never a sender, subject, snippet or draft (rule 6).
    public private(set) var handledMailIDs: [String]
    /// Which nudges to send, worded at the briefing level. All off by default.
    public var nudges: NudgeSettings
    /// Opaque keys of nudges already sent, so none repeats. No titles or names.
    public var nudgeHistory: NudgeHistory
    /// Takes where each photo was taken out of the copies Inglenook shares. On by default; the only thing
    /// about photos the vault keeps.
    public var removeLocationWhenSharing: Bool
    /// Questions Inglenook asks on the days they apply, and what was answered. None by default.
    public var checkIns: [CheckIn]
    public var checkInLog: CheckInLog
    /// Brains off the device the user has agreed to send to, with what each was shown. Withdrawn
    /// in Settings, Brain. No text, no names.
    public private(set) var cloudConsents: [CloudConsent]
    /// API keys for Claude, ChatGPT and Gemini, by brain. Sealed with the rest of the vault, so
    /// they can only be read after Face ID, Touch ID or the passcode, like everything else here.
    public private(set) var brainKeys: [String: String]
    /// Identifiers of the calendars and reminder lists the user says people outside the family
    /// add to. iOS can't tell Inglenook which lists are shared, so the user marks them. What is
    /// in them counts as other people's words: a brain shown one has its actions wait (rule 4).
    public var sharedWithOthers: Set<String>

    public init(
        policy: AccessPolicy = AccessPolicy(),
        brain: BrainSettings = .onDevice,
        homeAssistantHost: String = "",
        personTags: [String: String] = [:],
        skills: [Skill] = [],
        memory: [MemoryItem] = [],
        ledger: [EgressRecord] = [],
        localConnectorEnabled: Bool = false,
        briefing: BriefingSettings = .off,
        readAnswersAloud: Bool = false,
        voice: VoiceSettings = .automatic,
        nudges: NudgeSettings = .off,
        nudgeHistory: NudgeHistory = .empty,
        removeLocationWhenSharing: Bool = true,
        checkIns: [CheckIn] = [],
        checkInLog: CheckInLog = .empty
    ) {
        self.version = Vault.currentVersion
        self.policy = policy
        self.brain = brain
        self.homeAssistantHost = homeAssistantHost
        self.personTags = personTags
        self.skills = skills
        self.memory = memory
        self.ledger = ledger
        self.actionLog = []
        self.localConnectorEnabled = localConnectorEnabled
        self.briefing = briefing
        self.readAnswersAloud = readAnswersAloud
        self.voice = voice
        self.handledMailIDs = []
        self.nudges = nudges
        self.nudgeHistory = nudgeHistory
        self.removeLocationWhenSharing = removeLocationWhenSharing
        self.checkIns = checkIns
        self.checkInLog = checkInLog
        self.cloudConsents = []
        self.brainKeys = [:]
        self.sharedWithOthers = []
    }

    enum CodingKeys: String, CodingKey {
        case version, policy, brain, homeAssistantHost, personTags, skills, memory, ledger, localConnectorEnabled, briefing
        case readAnswersAloud, handledMailIDs, nudges, nudgeHistory, actionLog
        case removeLocationWhenSharing, voice, checkIns, checkInLog, cloudConsents, brainKeys, sharedWithOthers
    }

    /// Fields added after the first release are optional, so older vault files still open.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Vault.currentVersion
        policy = try c.decodeIfPresent(AccessPolicy.self, forKey: .policy) ?? AccessPolicy()
        brain = try c.decodeIfPresent(BrainSettings.self, forKey: .brain) ?? .onDevice
        homeAssistantHost = try c.decodeIfPresent(String.self, forKey: .homeAssistantHost) ?? ""
        personTags = try c.decodeIfPresent([String: String].self, forKey: .personTags) ?? [:]
        skills = try c.decodeIfPresent([Skill].self, forKey: .skills) ?? []
        memory = try c.decodeIfPresent([MemoryItem].self, forKey: .memory) ?? []
        ledger = try c.decodeIfPresent([EgressRecord].self, forKey: .ledger) ?? []
        actionLog = try c.decodeIfPresent([ActionRecord].self, forKey: .actionLog) ?? []
        localConnectorEnabled = try c.decodeIfPresent(Bool.self, forKey: .localConnectorEnabled) ?? false
        briefing = try c.decodeIfPresent(BriefingSettings.self, forKey: .briefing) ?? .off
        readAnswersAloud = try c.decodeIfPresent(Bool.self, forKey: .readAnswersAloud) ?? false
        voice = try c.decodeIfPresent(VoiceSettings.self, forKey: .voice) ?? .automatic
        handledMailIDs = try c.decodeIfPresent([String].self, forKey: .handledMailIDs) ?? []
        nudges = try c.decodeIfPresent(NudgeSettings.self, forKey: .nudges) ?? .off
        nudgeHistory = try c.decodeIfPresent(NudgeHistory.self, forKey: .nudgeHistory) ?? .empty
        removeLocationWhenSharing = try c.decodeIfPresent(Bool.self, forKey: .removeLocationWhenSharing) ?? true
        checkIns = try c.decodeIfPresent([CheckIn].self, forKey: .checkIns) ?? []
        checkInLog = try c.decodeIfPresent(CheckInLog.self, forKey: .checkInLog) ?? .empty
        // One record this build can't read (a brain or source from a newer one) is dropped, so it
        // asks again, rather than stopping the vault opening.
        cloudConsents = (try? c.decodeIfPresent([Lenient<CloudConsent>].self, forKey: .cloudConsents))?
            .compactMap(\.value) ?? []
        brainKeys = try c.decodeIfPresent([String: String].self, forKey: .brainKeys) ?? [:]
        sharedWithOthers = try c.decodeIfPresent(Set<String>.self, forKey: .sharedWithOthers) ?? []
    }

    /// The saved key for a brain on the user's own account, or nil.
    public func brainKey(for kind: BrainKind) -> String? {
        guard kind.needsAPIKey, let key = brainKeys[kind.rawValue], !key.isEmpty else { return nil }
        return key
    }

    /// Saves a key, or removes it when `key` is nil or blank. Only for brains that take one.
    public mutating func setBrainKey(_ key: String?, for kind: BrainKind) {
        guard kind.needsAPIKey else { return }
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        brainKeys[kind.rawValue] = trimmed.isEmpty ? nil : trimmed
    }

    /// A new install: every connector off, the on-device brain, nothing stored.
    public static let fresh = Vault()

    public var people: [String] {
        Array(Set(personTags.values)).sorted()
    }

    /// The cut-down copy that may sit outside the vault for the widget and Siri.
    public var lockScreenSettings: LockScreenSettings {
        LockScreenSettings.make(
            briefing: briefing,
            calendarReadable: policy.grant(for: .calendar).access >= .read,
            personTags: personTags,
            remindersReadable: policy.grant(for: .reminders).access >= .read,
            clashNudges: nudges.newClash ? nudgeHistory.lockScreenCopy : nil)
    }

    public var networkGuard: NetworkGuard {
        NetworkGuard(policy: policy, brain: brain, homeAssistantHost: homeAssistantHost)
    }

    public mutating func record(_ record: EgressRecord) {
        ledger.insert(record, at: 0)
        if ledger.count > Vault.maxLedgerRecords { ledger.removeLast(ledger.count - Vault.maxLedgerRecords) }
    }

    public mutating func clearLedger() { ledger.removeAll() }

    public mutating func record(_ action: ActionRecord) {
        actionLog.insert(action, at: 0)
        if actionLog.count > Vault.maxLedgerRecords { actionLog.removeLast(actionLog.count - Vault.maxLedgerRecords) }
    }

    public mutating func markUndone(_ id: ActionRecord.ID) {
        guard let index = actionLog.firstIndex(where: { $0.id == id }) else { return }
        actionLog[index].undone = true
    }

    public mutating func clearActionLog() { actionLog.removeAll() }

    /// True when a send to the chosen brain must wait for the consent sheet.
    public var needsCloudConsent: Bool {
        ConsentBook.needsConsent(policy: policy, settings: brain, consents: cloudConsents)
    }

    /// Keeps the user's Agree on this summary, replacing anything agreed for that brain before.
    public mutating func agree(to summary: ConsentSummary, at date: Date = Date()) {
        cloudConsents.removeAll { $0.brain == summary.brain }
        cloudConsents.append(ConsentBook.consent(to: summary, at: date))
    }

    /// The next send to this brain shows the consent sheet again.
    public mutating func withdrawConsent(for brain: BrainKind) {
        cloudConsents.removeAll { $0.brain == brain }
    }

    /// Remembers that the user dealt with this email. Takes the id alone, so nothing else from the
    /// message can be stored with it.
    public mutating func markMailHandled(_ messageID: String) {
        handledMailIDs.removeAll { $0 == messageID }
        handledMailIDs.insert(messageID, at: 0)
        if handledMailIDs.count > Vault.maxHandledMailIDs {
            handledMailIDs.removeLast(handledMailIDs.count - Vault.maxHandledMailIDs)
        }
    }

    public func isMailHandled(_ messageID: String) -> Bool { handledMailIDs.contains(messageID) }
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
            return try decoder.decode(Vault.self, from: plain)
        } catch {
            throw VaultError.cannotOpen
        }
    }
}

/// Decodes a value, or nil if this build can't read it.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}
