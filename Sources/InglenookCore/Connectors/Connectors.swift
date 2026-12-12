import Foundation

public enum ConnectorID: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    case calendar
    case reminders
    case memory
    case photos
    case messages
    case mail
    case invites
    case shortcuts
    case gmail
    case homeAssistant
    case family
    case capture
}

/// What a connector is allowed to touch, declared once. The Connections screen, the network guard
/// and the public "what it sends" page all read from these declarations.
public struct ConnectorManifest: Sendable, Hashable, Identifiable {
    public enum Status: String, Sendable { case ready, planned }

    public let id: ConnectorID
    public let name: String
    public let reads: String
    public let writes: String
    /// Hosts this connector may reach when it is on. Empty means it never uses the network.
    public let hosts: [String]
    /// True when the user supplies the host (Home Assistant on their own network).
    public let userSuppliedHost: Bool
    public let status: Status
    /// The most a cloud brain, or an AI app through the Mac connector, may see of this source when
    /// Inglenook chose the brain's limits: Private Cloud Compute, Ollama, the Claude app and Mac apps.
    /// Gmail is Nothing: no mail leaves the device for a brain.
    public let maxCloudVisibility: CloudVisibility
    /// The most a brain on the user's own account (Claude, ChatGPT or Gemini with their key) may see.
    /// The user set that account up and pays for it, so the choice is theirs: Capture can go up to
    /// Everything. Photos and Gmail keep their caps.
    /// `AccessPolicy` holds every grant to this, whatever the user picks.
    public let ownKeyMaxCloudVisibility: CloudVisibility
    /// Where its actions go when they leave the device, for a source that hands them to iOS
    /// rather than using the network itself: "Messages", "Mail", "Shortcuts". Nil when nothing leaves.
    public let leavesDeviceThrough: String?
    /// The most Inglenook itself may do with this source. Capture only reads what you hand it:
    /// what it adds goes through Calendars and Reminders, under their own grants.
    public let maxAccess: AccessLevel

    init(id: ConnectorID, name: String, reads: String, writes: String, hosts: [String],
         userSuppliedHost: Bool, status: Status, maxCloudVisibility: CloudVisibility = .full,
         ownKeyMaxCloudVisibility: CloudVisibility? = nil,
         leavesDeviceThrough: String? = nil, maxAccess: AccessLevel = .readWrite) {
        self.id = id
        self.name = name
        self.reads = reads
        self.writes = writes
        self.hosts = hosts
        self.userSuppliedHost = userSuppliedHost
        self.status = status
        self.maxCloudVisibility = maxCloudVisibility
        self.ownKeyMaxCloudVisibility = max(ownKeyMaxCloudVisibility ?? maxCloudVisibility, maxCloudVisibility)
        self.leavesDeviceThrough = leavesDeviceThrough
        self.maxAccess = maxAccess
    }

    public static let all: [ConnectorManifest] = [
        ConnectorManifest(
            id: .calendar, name: "Calendars",
            reads: "Events from every calendar account on this device, iCloud and Google included",
            writes: "New events, and deletes you confirm: events, duplicates and unused calendars",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .reminders, name: "Reminders",
            reads: "Reminders and lists, shared lists included",
            writes: "New reminders, completing them, and deletes you confirm: old completed reminders and empty lists",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .memory, name: "Memory",
            reads: "Facts and preferences Inglenook has saved",
            writes: "New facts the brain proposes",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .photos, name: "Photos",
            reads: "Dates, places, types and small previews of photos on this device, to find duplicates and blurry shots and to look photos up. Photos only in iCloud are not downloaded.",
            writes: "Moves photos you confirm to Recently Deleted (iOS asks too), favourites, and albums you name.",
            // Read on the device with PhotoKit and Vision, so no host. A cloud brain gets dates, counts
            // and labels at most: never pixels, places or text found in a photo. That's all `photos.find`
            // returns to any brain, so there's nothing more to offer a brain on the user's own key yet.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary),
        // The four below only hand a draft to iOS. They read nothing, so a cloud brain sees nothing of them,
        // and they have no hosts: iOS sends the message, the email or the invite, or runs the Shortcut, itself,
        // and only after the user taps Confirm in Inglenook and then Send (rule 4).
        ConnectorManifest(
            id: .messages, name: "Messages",
            reads: "Nothing",
            writes: "Fills in a message for you to check in Messages. It goes only when you tap Send. iPhone and iPad only",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "Messages"),
        ConnectorManifest(
            id: .mail, name: "Mail",
            reads: "Nothing",
            writes: "Fills in an email for you to check in your mail app. It goes only when you tap Send",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "Mail"),
        ConnectorManifest(
            id: .invites, name: "Event invites",
            reads: "Nothing of its own. It shares an event from Calendars, so Calendars must be on",
            writes: "Shares an event as an invite file through the share sheet, to the people and app you pick",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "the app you pick"),
        ConnectorManifest(
            id: .shortcuts, name: "Shortcuts",
            reads: "Nothing",
            writes: "Opens a Shortcut by name, only one on the list you make here",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "Shortcuts"),
        ConnectorManifest(
            id: .gmail, name: "Gmail",
            reads: "Messages matching a search over the last 30 days",
            writes: "Archive and label, in batches you approve",
            hosts: ["gmail.googleapis.com", "oauth2.googleapis.com", "accounts.google.com"],
            userSuppliedHost: false, status: .planned, maxCloudVisibility: .none),
        ConnectorManifest(
            id: .homeAssistant, name: "Home Assistant",
            reads: "Entity states you pick",
            writes: "Runs scripts you pick",
            hosts: [], userSuppliedHost: true, status: .planned),
        ConnectorManifest(
            id: .family, name: "Family",
            reads: "What your family shares with you: members, person tags, who does each chore, shared facts and \"please add this\" requests",
            writes: "The items you choose to share, sealed on this device with your family's own keys. Your personal memory is never shared.",
            // Sent through iCloud (CloudKit), which iOS runs itself, so there is no host for NetworkGuard.
            // Only sealed items go: Apple sees sizes and times, never the contents. No Inglenook server.
            hosts: [], userSuppliedHost: false, status: .planned),
        ConnectorManifest(
            id: .capture, name: "Capture",
            reads: "Only the text, photo or link you paste, pick or drop on the Capture sheet. Text in a photo is read on this device. Nothing is kept: it is dropped when you close the sheet.",
            writes: "Nothing itself. Events and reminders you add from it go through Calendars and Reminders.",
            // Links are never fetched, so no host. A cloud brain sees a capture only after you tap Ask
            // on it, and then at most the lines with a date in them, or all of it for a brain on the
            // user's own key if they choose Everything. It starts at Nothing, like every source.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary,
            ownKeyMaxCloudVisibility: .full, maxAccess: .read)
    ]

    /// True for a source that only acts and reads nothing, such as Messages.
    public var actsOnly: Bool { leavesDeviceThrough != nil }

    /// What the access picker offers: nothing above this source's cap, and for a source that
    /// reads nothing, only off or on.
    public var accessChoices: [AccessLevel] {
        actsOnly ? [.off, .readWrite] : AccessLevel.allCases.filter { $0 <= maxAccess }
    }

    /// The access picker's wording for this source.
    public func label(for access: AccessLevel) -> String {
        guard actsOnly else { return access.label }
        return access == .off ? "Off" : "On"
    }

    /// What the cloud brain picker offers: nothing above what a brain on the user's own key may see.
    public var cloudVisibilityChoices: [CloudVisibility] {
        CloudVisibility.allCases.filter { $0 <= ownKeyMaxCloudVisibility }
    }

    /// True when choosing this goes further for a brain on the user's own key than for the others.
    public func onlyForYourKey(_ visibility: CloudVisibility) -> Bool { visibility > maxCloudVisibility }

    /// The picker's wording for this source. A photo has no title or time, so its summary is named for what it holds.
    public func label(for visibility: CloudVisibility) -> String {
        if id == .photos && visibility == .summary { return "Dates, counts and labels" }
        // A capture has no titles of its own: it's the lines of the text that hold a date.
        if id == .capture && visibility == .summary { return "Only lines with a date" }
        if id == .capture && visibility == .full { return "All of it" }
        return visibility.label
    }

    public static func manifest(for id: ConnectorID) -> ConnectorManifest {
        // `all` lists every case, so this cannot fail; the test suite checks it.
        all.first { $0.id == id }!
    }
}
