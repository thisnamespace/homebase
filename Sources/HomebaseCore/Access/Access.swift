import Foundation

/// What Homebase itself may do with a source. Everything starts at `.off`.
public enum AccessLevel: String, Codable, Sendable, CaseIterable, Comparable {
    case off
    case read
    case readWrite

    private var rank: Int {
        switch self {
        case .off: 0
        case .read: 1
        case .readWrite: 2
        }
    }

    public static func < (lhs: AccessLevel, rhs: AccessLevel) -> Bool { lhs.rank < rhs.rank }

    public var label: String {
        switch self {
        case .off: "Off"
        case .read: "Read only"
        case .readWrite: "Read and write"
        }
    }
}

/// How much of a source a cloud brain may see. The on-device brain sees whatever Homebase can read.
public enum CloudVisibility: String, Codable, Sendable, CaseIterable, Comparable {
    /// The cloud brain never sees this source.
    case none
    /// Titles and times only, no notes, bodies, attendees or locations.
    /// For Photos: dates, counts and labels, never pixels, places or text found in a photo.
    case summary
    /// Everything Homebase can read from the source.
    case full

    private var rank: Int {
        switch self {
        case .none: 0
        case .summary: 1
        case .full: 2
        }
    }

    public static func < (lhs: CloudVisibility, rhs: CloudVisibility) -> Bool { lhs.rank < rhs.rank }

    public var label: String {
        switch self {
        case .none: "Nothing"
        case .summary: "Titles and times"
        case .full: "Everything"
        }
    }
}

/// The user's decision for one source.
public struct Grant: Codable, Sendable, Hashable {
    public var access: AccessLevel
    public var cloudVisibility: CloudVisibility
    /// When true, every write waits for the user to tap Confirm.
    public var confirmWrites: Bool

    public init(access: AccessLevel = .off, cloudVisibility: CloudVisibility = .none, confirmWrites: Bool = true) {
        self.access = access
        self.cloudVisibility = cloudVisibility
        self.confirmWrites = confirmWrites
    }

    public static let off = Grant()
}

/// All grants, keyed by connector. A connector with no entry is off.
public struct AccessPolicy: Codable, Sendable, Hashable {
    public private(set) var grants: [ConnectorID: Grant]

    public init(grants: [ConnectorID: Grant] = [:]) {
        self.grants = grants
    }

    /// The grant as it applies. The caps are applied here as well as in `set`, so a vault
    /// saved before a cap existed can't get round it.
    public func grant(for connector: ConnectorID) -> Grant {
        Self.capped(grants[connector] ?? .off, for: connector)
    }

    public mutating func set(_ grant: Grant, for connector: ConnectorID) {
        grants[connector] = Self.capped(grant, for: connector)
    }

    private static func capped(_ grant: Grant, for connector: ConnectorID) -> Grant {
        var grant = grant
        // A source Homebase cannot read can't be shown to a cloud brain either.
        if grant.access == .off { grant.cloudVisibility = .none }
        // Some sources never reach a cloud brain in full, whatever the user picks.
        grant.cloudVisibility = min(grant.cloudVisibility, ConnectorManifest.manifest(for: connector).maxCloudVisibility)
        return grant
    }

    public func allows(_ effect: ToolEffect, on connector: ConnectorID) -> Bool {
        switch effect {
        case .read: grant(for: connector).access >= .read
        case .write: grant(for: connector).access >= .readWrite
        }
    }

    public var enabledConnectors: [ConnectorID] {
        grants.filter { $0.value.access > .off }.map(\.key).sorted { $0.rawValue < $1.rawValue }
    }
}
