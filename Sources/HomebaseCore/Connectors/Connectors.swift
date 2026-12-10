import Foundation

public enum ConnectorID: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    case calendar
    case reminders
    case memory
    case photos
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
    /// The most a cloud brain, or an AI app through the Mac connector, may ever see of this source.
    /// `AccessPolicy` holds every grant to it, whatever the user picks. Gmail is Nothing: no mail
    /// leaves the device for a brain.
    public let maxCloudVisibility: CloudVisibility
    /// The most Homebase itself may do with this source. Capture only reads what you hand it:
    /// what it adds goes through Calendars and Reminders, under their own grants.
    public let maxAccess: AccessLevel

    init(id: ConnectorID, name: String, reads: String, writes: String, hosts: [String],
         userSuppliedHost: Bool, status: Status, maxCloudVisibility: CloudVisibility = .full,
         maxAccess: AccessLevel = .readWrite) {
        self.id = id
        self.name = name
        self.reads = reads
        self.writes = writes
        self.hosts = hosts
        self.userSuppliedHost = userSuppliedHost
        self.status = status
        self.maxCloudVisibility = maxCloudVisibility
        self.maxAccess = maxAccess
    }

    public static let all: [ConnectorManifest] = [
        ConnectorManifest(
            id: .calendar, name: "Calendars",
            reads: "Events from every calendar account on this device, iCloud and Google included",
            writes: "New events and deletes",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .reminders, name: "Reminders",
            reads: "Reminders and lists, shared lists included",
            writes: "New reminders and completing them",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .memory, name: "Memory",
            reads: "Facts and preferences Homebase has saved",
            writes: "New facts the brain proposes",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .photos, name: "Photos",
            reads: "Dates, places, types and small previews of photos on this device, to find duplicates and blurry shots and to look photos up. Photos only in iCloud are not downloaded.",
            writes: "Moves photos you confirm to Recently Deleted (iOS asks too), favourites, and albums you name.",
            // Read on the device with PhotoKit and Vision, so no host. A cloud brain gets dates, counts
            // and labels at most: never pixels, places or text found in a photo. No Private Cloud Compute.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary),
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
            reads: "Chores, skills and memory other family members chose to share with you",
            writes: "The items you choose to share, sent to the people you pick",
            // Nearby mode goes device to device with no server. The iCloud mode is a separate switch,
            // end-to-end encrypted, and its traffic is iOS's, so it is listed here when it is built.
            hosts: [], userSuppliedHost: false, status: .planned),
        ConnectorManifest(
            id: .capture, name: "Capture",
            reads: "Only the text, photo or link you paste, pick or drop on the Capture sheet. Text in a photo is read on this device. Nothing is kept: it is dropped when you close the sheet.",
            writes: "Nothing itself. Events and reminders you add from it go through Calendars and Reminders.",
            // Links are never fetched, so no host. Until a brain can read captures (build step 3),
            // no cloud brain sees any of it.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read)
    ]

    /// What the cloud brain picker offers: nothing above this source's cap.
    public var cloudVisibilityChoices: [CloudVisibility] {
        CloudVisibility.allCases.filter { $0 <= maxCloudVisibility }
    }

    /// What the access picker offers: nothing above this source's cap.
    public var accessChoices: [AccessLevel] {
        AccessLevel.allCases.filter { $0 <= maxAccess }
    }

    /// The picker's wording for this source. A photo has no title or time, so its summary is named for what it holds.
    public func label(for visibility: CloudVisibility) -> String {
        if id == .photos && visibility == .summary { return "Dates, counts and labels" }
        return visibility.label
    }

    public static func manifest(for id: ConnectorID) -> ConnectorManifest {
        // `all` lists every case, so this cannot fail; the test suite checks it.
        all.first { $0.id == id }!
    }
}
