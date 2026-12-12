import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// What a family shares, as plain data (docs/plans/family.md, section 2). Each item is one record,
// sealed before it leaves the phone. Nothing here holds calendar, reminder, email or photo
// contents (rule 6): a chore is named by the reminder's external identifier, never its title.

public enum FamilyModelError: Error, Equatable, Sendable {
    case tooLarge(Int)
    case unsupportedVersion(Int)
    case unknownKind(String)
    case invalid(String)
}

/// A member's colour, by its system colour name. The app maps it to the matching SwiftUI colour.
public enum FamilyColour: String, Codable, Sendable, CaseIterable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown
}

/// One of a member's phones, iPads or Macs. Only the public half of its key is shared.
public struct FamilyDevice: Codable, Sendable, Hashable, Identifiable {
    /// A Curve25519 public key, raw.
    public static let publicKeyLength = 32
    public static let maxNameLength = 60

    public var id: UUID
    /// What the owner calls it, such as "Sam's iPhone".
    public var name: String
    public var publicKey: Data

    public init(id: UUID = UUID(), name: String, publicKey: Data) {
        self.id = id
        self.name = name
        self.publicKey = publicKey
    }

    func validate() throws {
        try FamilyLimits.text(name, max: Self.maxNameLength, what: "Device name")
        guard publicKey.count == Self.publicKeyLength else { throw FamilyModelError.invalid("Device key is not \(Self.publicKeyLength) bytes") }
    }
}

public struct FamilyMember: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 40
    public static let maxDevices = 6

    public var id: UUID
    public var name: String
    public var colour: FamilyColour
    public var devices: [FamilyDevice]

    public init(id: UUID = UUID(), name: String, colour: FamilyColour, devices: [FamilyDevice] = []) {
        self.id = id
        self.name = name
        self.colour = colour
        self.devices = devices
    }

    func validate() throws {
        try FamilyLimits.text(name, max: Self.maxNameLength, what: "Name")
        guard devices.count <= Self.maxDevices else { throw FamilyModelError.invalid("More than \(Self.maxDevices) devices") }
        guard Set(devices.map(\.id)).count == devices.count else { throw FamilyModelError.invalid("A device is listed twice") }
        for device in devices { try device.validate() }
    }
}

/// A shared calendar or reminders list, and whose it is. Identifiers differ between phones, so the
/// tag names the collection by its title and account, and each phone confirms the match once.
public struct SharedPersonTag: Codable, Sendable, Hashable, Identifiable {
    public enum Collection: String, Codable, Sendable { case calendar, reminderList }
    public static let maxTitleLength = 100

    public var id: UUID
    public var memberID: UUID
    public var collection: Collection
    public var title: String
    /// The account the collection lives in, such as "iCloud".
    public var account: String

    public init(id: UUID = UUID(), memberID: UUID, collection: Collection, title: String, account: String) {
        self.id = id
        self.memberID = memberID
        self.collection = collection
        self.title = title
        self.account = account
    }

    /// True when a calendar or list on this phone has the same kind, title and account.
    /// Case, accents and spaces at either end are ignored.
    public func matches(_ local: LocalCollection) -> Bool {
        local.collection == collection
            && Self.folded(local.title) == Self.folded(title)
            && Self.folded(local.account) == Self.folded(account)
    }

    /// The calendars or lists on this phone that could be this tag, for the user to confirm.
    public func candidates(in locals: [LocalCollection]) -> [LocalCollection] {
        locals.filter(matches)
    }

    static func folded(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    func validate() throws {
        try FamilyLimits.text(title, max: Self.maxTitleLength, what: "Title")
        try FamilyLimits.text(account, max: Self.maxTitleLength, what: "Account")
    }
}

/// A calendar or reminders list as this phone sees it. Never shared: its identifier only means
/// something on this device.
public struct LocalCollection: Sendable, Hashable {
    public var identifier: String
    public var collection: SharedPersonTag.Collection
    public var title: String
    public var account: String

    public init(identifier: String, collection: SharedPersonTag.Collection, title: String, account: String) {
        self.identifier = identifier
        self.collection = collection
        self.title = title
        self.account = account
    }
}

/// Which shared tags this phone has confirmed, and the calendar or list each one is here.
/// Kept on this phone only.
public struct PersonTagConfirmations: Codable, Sendable, Hashable {
    public static let currentVersion = 1

    public var version: Int
    /// Shared tag id to this phone's calendar or list identifier.
    public private(set) var localIdentifiers: [UUID: String]

    public init() {
        version = Self.currentVersion
        localIdentifiers = [:]
    }

    /// Confirms a tag as one of this phone's calendars or lists. The user may pick one whose title
    /// differs, but never one of another kind.
    public mutating func confirm(_ tag: SharedPersonTag, as local: LocalCollection) throws {
        guard local.collection == tag.collection else {
            throw FamilyModelError.invalid("A calendar tag can't be confirmed as a list, or the other way round")
        }
        localIdentifiers[tag.id] = local.identifier
    }

    public mutating func forget(_ tagID: UUID) {
        localIdentifiers[tagID] = nil
    }

    /// The person tags these confirmations add, in the vault's form: local identifier to name.
    /// Tags for members no longer in the family are left out.
    public func personTags(tags: [SharedPersonTag], members: [FamilyMember]) -> [String: String] {
        let names = Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var result: [String: String] = [:]
        for tag in tags {
            guard let identifier = localIdentifiers[tag.id], let name = names[tag.memberID] else { continue }
            result[identifier] = name
        }
        return result
    }
}

/// Who does a chore. Keyed on the reminder's external identifier, which is the same on every
/// phone, and never its title (rule 6). Apple's Reminders app can assign a reminder, but
/// EventKit can't read that, so Inglenook keeps its own.
public struct ChoreAssignment: Codable, Sendable, Hashable {
    public static let maxIdentifierLength = 256

    public var reminderExternalID: String
    public var memberID: UUID

    public init(reminderExternalID: String, memberID: UUID) {
        self.reminderExternalID = reminderExternalID
        self.memberID = memberID
    }

    func validate() throws {
        try FamilyLimits.text(reminderExternalID, max: Self.maxIdentifierLength, what: "Reminder identifier")
    }
}

/// A fact the user chose to share, such as "Ella's swimming kit goes in on Tuesdays".
/// Personal memory stays on the phone; only facts marked shared become one of these.
public struct SharedFact: Codable, Sendable, Hashable, Identifiable {
    public static let maxTextLength = 500

    public var id: UUID
    public var text: String
    public var sharedBy: UUID

    public init(id: UUID = UUID(), text: String, sharedBy: UUID) {
        self.id = id
        self.text = text
        self.sharedBy = sharedBy
    }

    func validate() throws {
        try FamilyLimits.text(text, max: Self.maxTextLength, what: "Fact")
    }
}

/// "Please add this": one parent asks another to add an event or reminder. It reaches the other
/// phone as a proposal and waits for their tap (rule 4).
public struct FamilyRequest: Codable, Sendable, Hashable, Identifiable {
    /// Only adding. A request can't delete, complete or send anything.
    public static let allowedTools: Set<String> = ["calendar.create", "reminders.create"]
    public static let maxArgumentLength = 500

    public var id: UUID
    public var from: UUID
    public var to: UUID
    /// The action asked for: one of `allowedTools`, with its arguments.
    public var tool: String
    public var arguments: [String: String]
    public var createdAt: Date

    public init(id: UUID = UUID(), from: UUID, to: UUID, tool: String, arguments: [String: String], createdAt: Date) {
        self.id = id
        self.from = from
        self.to = to
        self.tool = tool
        self.arguments = arguments
        self.createdAt = createdAt
    }

    /// The proposal it becomes on the receiving phone, with the request's id.
    public var proposedAction: ProposedAction {
        ProposedAction(id: id, tool: tool, arguments: arguments)
    }

    func validate() throws {
        guard from != to else { throw FamilyModelError.invalid("A request must go to someone else") }
        guard Self.allowedTools.contains(tool), let descriptor = ToolDescriptor.descriptor(tool) else {
            throw FamilyModelError.invalid("A request can't ask for \(tool)")
        }
        for (key, value) in arguments {
            guard descriptor.arguments[key] != nil else { throw FamilyModelError.invalid("Unknown argument \(key)") }
            guard value.count <= Self.maxArgumentLength else { throw FamilyModelError.invalid("\(key) is too long") }
        }
    }
}

public enum FamilyItemKind: String, Codable, Sendable, CaseIterable {
    case member, personTag, chore, fact, request
}

/// One shared item. Each is stored as its own record, so two phones editing different
/// items never conflict.
public enum FamilyItem: Sendable, Hashable {
    case member(FamilyMember)
    case personTag(SharedPersonTag)
    case chore(ChoreAssignment)
    case fact(SharedFact)
    case request(FamilyRequest)

    public var kind: FamilyItemKind {
        switch self {
        case .member: .member
        case .personTag: .personTag
        case .chore: .chore
        case .fact: .fact
        case .request: .request
        }
    }

    /// The record's name, the same on every phone. A chore's is a hash of the reminder's external
    /// identifier, so both parents assigning the same chore edit one record and Apple doesn't see it.
    public var recordName: String {
        switch self {
        case .member(let member): "member.\(member.id.uuidString)"
        case .personTag(let tag): "tag.\(tag.id.uuidString)"
        case .chore(let chore):
            "chore." + SHA256.hash(data: Data(chore.reminderExternalID.utf8)).map { String(format: "%02x", $0) }.joined()
        case .fact(let fact): "fact.\(fact.id.uuidString)"
        case .request(let request): "request.\(request.id.uuidString)"
        }
    }

    func validate() throws {
        switch self {
        case .member(let member): try member.validate()
        case .personTag(let tag): try tag.validate()
        case .chore(let chore): try chore.validate()
        case .fact(let fact): try fact.validate()
        case .request(let request): try request.validate()
        }
    }
}

/// An item with what the sync needs to settle conflicts: the higher counter wins, a tie goes
/// to the device id, and a delete beats an edit. This is the plain text that gets sealed.
public struct FamilyRecord: Sendable, Hashable {
    public static let currentVersion = 1
    /// The plan's records are a few hundred bytes; anything this size is refused unread.
    public static let maxEncodedBytes = 16 * 1024

    public var version: Int
    public var item: FamilyItem
    public var counter: UInt64
    public var deviceID: UUID
    public var deleted: Bool

    public init(item: FamilyItem, counter: UInt64, deviceID: UUID, deleted: Bool = false) {
        self.version = Self.currentVersion
        self.item = item
        self.counter = counter
        self.deviceID = deviceID
        self.deleted = deleted
    }

    /// The bytes to seal. Refuses an item that breaks a limit, so a bad one never leaves the phone.
    public func encoded() throws -> Data {
        try item.validate()
        let data = try Self.encoder.encode(Wire(self))
        guard data.count <= Self.maxEncodedBytes else { throw FamilyModelError.tooLarge(data.count) }
        return data
    }

    /// Reads bytes another phone sent. Oversized data, a newer version, an unknown kind or an
    /// item that breaks a limit is refused, never half read.
    public static func decode(_ data: Data) throws -> FamilyRecord {
        guard data.count <= maxEncodedBytes else { throw FamilyModelError.tooLarge(data.count) }
        let header: Header
        do { header = try decoder.decode(Header.self, from: data) } catch { throw FamilyModelError.invalid("Not a family record") }
        guard header.v == currentVersion else { throw FamilyModelError.unsupportedVersion(header.v) }
        guard let kind = FamilyItemKind(rawValue: header.kind) else { throw FamilyModelError.unknownKind(header.kind) }
        let record: FamilyRecord
        do { record = try decoder.decode(Wire.self, from: data).record(kind: kind) } catch {
            throw FamilyModelError.invalid("A \(kind.rawValue) record is malformed")
        }
        try record.item.validate()
        return record
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    private struct Header: Decodable {
        let v: Int
        let kind: String
    }

    private struct Wire: Codable {
        let v: Int
        let kind: String
        let counter: UInt64
        let device: UUID
        let deleted: Bool
        let member: FamilyMember?
        let personTag: SharedPersonTag?
        let chore: ChoreAssignment?
        let fact: SharedFact?
        let request: FamilyRequest?

        init(_ record: FamilyRecord) {
            v = record.version
            kind = record.item.kind.rawValue
            counter = record.counter
            device = record.deviceID
            deleted = record.deleted
            if case .member(let value) = record.item { member = value } else { member = nil }
            if case .personTag(let value) = record.item { personTag = value } else { personTag = nil }
            if case .chore(let value) = record.item { chore = value } else { chore = nil }
            if case .fact(let value) = record.item { fact = value } else { fact = nil }
            if case .request(let value) = record.item { request = value } else { request = nil }
        }

        func record(kind: FamilyItemKind) throws -> FamilyRecord {
            let item: FamilyItem? = switch kind {
            case .member: member.map(FamilyItem.member)
            case .personTag: personTag.map(FamilyItem.personTag)
            case .chore: chore.map(FamilyItem.chore)
            case .fact: fact.map(FamilyItem.fact)
            case .request: request.map(FamilyItem.request)
            }
            guard let item else { throw FamilyModelError.invalid("No \(kind.rawValue) in the record") }
            return FamilyRecord(item: item, counter: counter, deviceID: device, deleted: deleted)
        }
    }
}

enum FamilyLimits {
    static func text(_ value: String, max: Int, what: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw FamilyModelError.invalid("\(what) is empty") }
        guard value.count <= max else { throw FamilyModelError.invalid("\(what) is longer than \(max) characters") }
    }
}
