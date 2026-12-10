import Foundation

public enum ConnectorID: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    case calendar
    case reminders
    case memory
    case photos
    case gmail
    case homeAssistant
    case family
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
    /// The most a cloud brain or an AI app on the Mac may ever see of this source, whatever the
    /// user's grant says. Gmail is Nothing: no mail leaves the device for a brain.
    public var cloudCeiling: CloudVisibility = .full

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
            reads: "Photo metadata and pixels, to find duplicates and blurry shots",
            writes: "Deletes you confirm in the iOS dialog",
            hosts: [], userSuppliedHost: false, status: .planned),
        ConnectorManifest(
            id: .gmail, name: "Gmail",
            reads: "Messages matching a search over the last 30 days",
            writes: "Archive and label, in batches you approve",
            hosts: ["gmail.googleapis.com", "oauth2.googleapis.com", "accounts.google.com"],
            userSuppliedHost: false, status: .planned, cloudCeiling: .none),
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
            hosts: [], userSuppliedHost: false, status: .planned)
    ]

    public static func manifest(for id: ConnectorID) -> ConnectorManifest {
        // `all` lists every case, so this cannot fail; the test suite checks it.
        all.first { $0.id == id }!
    }
}
