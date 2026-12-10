import Foundation

// The rules for the family channel (docs/plans/family.md, sections 2 and 5): what may be shared,
// who may approve a device, what happens when someone leaves, how conflicts settle, and that a
// request from another phone is only ever a proposal. Plain functions, so the tests prove them.

public enum FamilyRuleDecision: Sendable, Equatable {
    case allowed
    case refused(String)
}

public enum FamilyRules {
    // MARK: What may be shared

    /// Everything someone might try to send to the family.
    public enum Content: String, Sendable, CaseIterable {
        // The first set to share.
        case member, personTag, choreAssignee, sharedFact, request
        // Never, or not in version 1.
        case personalMemory, calendarContents, reminderContents, mail, photos
        case privateKey, accessPolicy, brainKey, skill
    }

    /// Who wants to share it.
    public enum Sharer: Sendable, Equatable {
        /// The user, with a tap.
        case user
        /// A brain, a skill or an AI app on the Mac.
        case assistant
    }

    /// Only the first set leaves the phone, and only when the user shares it. Personal memory
    /// never does: a fact reaches the family only when the user marks it shared.
    public static func mayShare(_ content: Content, by sharer: Sharer) -> FamilyRuleDecision {
        switch content {
        case .personalMemory:
            return .refused("Personal memory stays on this phone. Mark a fact as shared to send it.")
        case .calendarContents, .reminderContents:
            return .refused("Shared calendars and lists reach your family through iCloud already. Inglenook doesn't copy them.")
        case .mail, .photos:
            return .refused("Mail and photos are never shared with your family through Inglenook.")
        case .privateKey, .accessPolicy, .brainKey:
            return .refused("Keys and settings stay on this phone.")
        case .skill:
            return .refused("Sharing skills comes in a later version.")
        case .member, .personTag, .choreAssignee, .sharedFact, .request:
            // Sharing leaves the house, so it always takes the user's tap (rule 4).
            return sharer == .user ? .allowed : .refused("Only you can share with your family.")
        }
    }

    // MARK: Joining

    public enum Role: String, Sendable, Codable, CaseIterable {
        case adult
        case child
    }

    /// Any approved device may approve a new one, once both people have compared the safety
    /// code. Children join in a later version, and then read only.
    public static func mayApprove(joining device: UUID, role: Role, by approver: UUID,
                                  approvedDevices: Set<UUID>, removedDevices: Set<UUID>,
                                  safetyCodeCompared: Bool) -> FamilyRuleDecision {
        guard role == .adult else { return .refused("Children can't join yet. They come in a later version, read only.") }
        guard approvedDevices.contains(approver) else { return .refused("Only a device already in the family can approve another.") }
        guard approver != device else { return .refused("A device can't approve itself.") }
        guard !approvedDevices.contains(device) else { return .refused("This device is already in the family.") }
        guard !removedDevices.contains(device) else {
            return .refused("This device was removed. It can join again with a new invite and a new key.")
        }
        guard safetyCodeCompared else { return .refused("Compare the safety code on both devices first.") }
        return .allowed
    }

    // MARK: Leaving, removal and keys

    public enum MembershipChange: Sendable, Equatable {
        /// A device was approved.
        case deviceApproved(UUID)
        /// An approved device lost its key and made a new one.
        case deviceReplacedKey(UUID)
        /// The organiser removed these devices, one or a whole member's.
        case removed([UUID])
        /// A member left by deleting the share, with their devices.
        case left([UUID])
        /// The organiser stopped the family.
        case organiserStopped
    }

    public enum KeyPlan: Sendable, Equatable {
        /// Keep the epoch; wrap the current key for these devices.
        case wrapCurrent(for: [UUID])
        /// Make a new key in this epoch, wrap it for the devices that stay, and seal every live
        /// item again. Devices that left can't open anything sealed from now on.
        case newEpoch(UInt32, wrapFor: [UUID])
        /// The family has ended for everyone: delete the family cache and keys on each phone.
        case end
    }

    /// What happens to the family key after a change. Anyone leaving, for whatever reason,
    /// moves the family to a new epoch.
    public static func keyPlan(after change: MembershipChange, epoch: UInt32, devices: Set<UUID>) -> KeyPlan {
        switch change {
        case .deviceApproved(let id), .deviceReplacedKey(let id):
            return .wrapCurrent(for: [id])
        case .removed(let gone), .left(let gone):
            let staying = devices.subtracting(gone)
            guard !staying.isEmpty, epoch < .max else { return .end }
            return .newEpoch(epoch + 1, wrapFor: staying.sorted { $0.uuidString < $1.uuidString })
        case .organiserStopped:
            return .end
        }
    }

    /// What the phone that left does. Its personal data stays.
    public struct Departure: Sendable, Equatable {
        public let deleteFamilyItems: Bool
        public let deleteFamilyKeys: Bool
        public let keepPersonalData: Bool
        public let notice: String
    }

    public static let departure = Departure(
        deleteFamilyItems: true, deleteFamilyKeys: true, keepPersonalData: true,
        notice: "You've left the family. Inglenook has deleted what your family shared and the family keys from this phone. Your own calendars, reminders and memory stay. Inglenook can't take back what your family already saw.")

    /// Shown to the organiser before they stop the family.
    public static let stopWarning = "Stopping the family ends it for everyone. Each phone deletes what was shared. This can't be handed to someone else."

    // MARK: "Please add this" requests

    /// Requests only ask to add. They never delete, complete or send.
    public static let requestTools: Set<String> = ["calendar.create", "reminders.create"]

    /// Checks a request that arrived from another family member's phone. It is checked against
    /// this phone's own grants and always waits for a tap: never `.run` or `.runAndTell`.
    public static func decide(request action: ProposedAction, policy: AccessPolicy) -> ActionDecision {
        guard policy.allows(.read, on: .family) else { return .denied("Family is off") }
        guard requestTools.contains(action.tool) else { return .denied("A family request can't ask for \(action.tool)") }
        return ActionValidator.decide(action, policy: policy, from: .family)
    }

    public enum RequestState: String, Sendable, Codable, CaseIterable {
        case pending, accepted, declined
    }

    /// Requests are append-only. Only the person a request went to can accept or decline it,
    /// and only while it is pending.
    public static func mayMove(_ state: RequestState, to next: RequestState, by actor: UUID, recipient: UUID) -> FamilyRuleDecision {
        guard actor == recipient else { return .refused("Only the person it was sent to can answer it.") }
        guard state == .pending else { return .refused("This request has already been answered.") }
        guard next != .pending else { return .refused("A request can't go back to waiting.") }
        return .allowed
    }
}

/// Settles two versions of one record, as `serverRecordChanged` hands them over. Every phone
/// picks the same winner whichever version it holds.
public enum FamilyMerge {
    /// What each sealed payload carries for this.
    public struct Stamp: Sendable, Equatable {
        public var counter: UInt64
        public var deviceID: UUID
        public var deleted: Bool

        public init(counter: UInt64, deviceID: UUID, deleted: Bool = false) {
            self.counter = counter
            self.deviceID = deviceID
            self.deleted = deleted
        }
    }

    public enum Winner: Sendable, Equatable { case local, server }

    /// A delete beats an edit. Otherwise the higher counter wins, and a tie goes to the higher
    /// device id. Identical stamps keep the server's copy.
    public static func resolve(local: Stamp, server: Stamp) -> Winner {
        if local.deleted != server.deleted { return local.deleted ? .local : .server }
        if local.counter != server.counter { return local.counter > server.counter ? .local : .server }
        return local.deviceID.uuidString > server.deviceID.uuidString ? .local : .server
    }
}
