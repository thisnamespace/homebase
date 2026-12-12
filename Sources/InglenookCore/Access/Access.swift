import Foundation

/// What Inglenook itself may do with a source. Everything starts at `.off`.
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

/// How much of a source a cloud brain may see. The on-device brain sees whatever Inglenook can read.
public enum CloudVisibility: String, Codable, Sendable, CaseIterable, Comparable {
    /// The cloud brain never sees this source.
    case none
    /// Titles and times only, no notes, bodies, attendees or locations.
    /// For Photos: dates, counts and labels, never pixels, places or text found in a photo.
    case summary
    /// Everything Inglenook can read from the source.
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

/// How a change the brain proposes is approved. Set per kind of action.
public enum Approval: String, Codable, Sendable, CaseIterable {
    /// Waits under "Waiting for you" until the user taps Confirm. The default.
    case ask
    /// Runs straight away, then Inglenook says what it did and offers undo.
    case allowAndTell
    /// The brain can't do this at all.
    case never

    public var label: String {
        switch self {
        case .ask: "Ask each time"
        case .allowAndTell: "Allow and tell me"
        case .never: "Never"
        }
    }
}

/// The user's decision for one source.
public struct Grant: Codable, Sendable, Hashable {
    public var access: AccessLevel
    public var cloudVisibility: CloudVisibility
    /// The choice for each write action, keyed by tool id. A missing entry is `.ask`.
    /// "Allow and tell me" applies to Apple's on-device brain; see `cloudMayAct`.
    public var approvals: [String: Approval]
    /// When true, "Allow and tell me" also applies to cloud brains. Off by default.
    public var cloudMayAct: Bool
    /// Set when a vault saved before approvals had "Ask before every change" off.
    /// `AccessPolicy` turns it into choices when it decodes, and it is never written back.
    var legacyAskedNothing = false

    public init(access: AccessLevel = .off, cloudVisibility: CloudVisibility = .none,
                approvals: [String: Approval] = [:], cloudMayAct: Bool = false) {
        self.access = access
        self.cloudVisibility = cloudVisibility
        self.approvals = approvals
        self.cloudMayAct = cloudMayAct
    }

    public static let off = Grant()

    public func approval(for tool: String) -> Approval { approvals[tool] ?? .ask }

    enum CodingKeys: String, CodingKey { case access, cloudVisibility, approvals, cloudMayAct, confirmWrites }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        access = try c.decodeIfPresent(AccessLevel.self, forKey: .access) ?? .off
        cloudVisibility = try c.decodeIfPresent(CloudVisibility.self, forKey: .cloudVisibility) ?? .none
        // A choice this version doesn't know is read as Ask each time, never as something looser.
        let raw = try c.decodeIfPresent([String: String].self, forKey: .approvals) ?? [:]
        approvals = raw.mapValues { Approval(rawValue: $0) ?? .ask }
        cloudMayAct = try c.decodeIfPresent(Bool.self, forKey: .cloudMayAct) ?? false
        if c.contains(.confirmWrites), !c.contains(.approvals) {
            legacyAskedNothing = try c.decode(Bool.self, forKey: .confirmWrites) == false
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(access, forKey: .access)
        try c.encode(cloudVisibility, forKey: .cloudVisibility)
        try c.encode(approvals, forKey: .approvals)
        try c.encode(cloudMayAct, forKey: .cloudMayAct)
    }

    public static func == (lhs: Grant, rhs: Grant) -> Bool {
        lhs.access == rhs.access && lhs.cloudVisibility == rhs.cloudVisibility
            && lhs.approvals == rhs.approvals && lhs.cloudMayAct == rhs.cloudMayAct
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(access)
        hasher.combine(cloudVisibility)
        hasher.combine(approvals)
        hasher.combine(cloudMayAct)
    }
}

/// All grants, keyed by connector. A connector with no entry is off.
public struct AccessPolicy: Codable, Sendable, Hashable {
    public private(set) var grants: [ConnectorID: Grant]
    /// The Shortcuts the user named in Settings. `shortcuts.run` opens only these, by name.
    public private(set) var allowedShortcuts: [String]
    /// Whether Inglenook may learn facts from each source, and if it asks first (rule 6).
    public var learning: LearningSettings

    public init(grants: [ConnectorID: Grant] = [:], allowedShortcuts: [String] = [], learning: LearningSettings = .standard) {
        self.grants = grants
        self.allowedShortcuts = []
        self.learning = learning
        setAllowedShortcuts(allowedShortcuts)
    }

    enum CodingKeys: String, CodingKey { case grants, allowedShortcuts, learning }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var grants = try c.decodeIfPresent([ConnectorID: Grant].self, forKey: .grants) ?? [:]
        // Carry over "Ask before every change" from before approvals: on stays Ask each time;
        // off becomes Allow and tell me for the on-device brain, on the actions that may have it.
        for (connector, grant) in grants where grant.legacyAskedNothing {
            var next = grant
            for tool in ToolDescriptor.all where tool.connector == connector && tool.mayRunWithoutAsking {
                next.approvals[tool.id] = .allowAndTell
            }
            next.legacyAskedNothing = false
            grants[connector] = next
        }
        self.grants = grants
        allowedShortcuts = []
        learning = try c.decodeIfPresent(LearningSettings.self, forKey: .learning) ?? .standard
        setAllowedShortcuts(try c.decodeIfPresent([String].self, forKey: .allowedShortcuts) ?? [])
    }

    /// Keeps each name once, trimmed, in the order given. Blank names are dropped.
    public mutating func setAllowedShortcuts(_ names: [String]) {
        var kept: [String] = []
        for name in names.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !name.isEmpty {
            if !kept.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { kept.append(name) }
        }
        allowedShortcuts = kept
    }

    /// The name as the user typed it, if it is on their list. Case doesn't matter; spelling does.
    public func allowedShortcut(named name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return allowedShortcuts.first { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The grant as it applies. The caps are applied here as well as in `set`, so a vault
    /// saved before a cap existed can't get round it.
    public func grant(for connector: ConnectorID) -> Grant {
        Self.capped(grants[connector] ?? .off, for: connector)
    }

    /// How much of a source a brain that leaves the device may see. Nothing unless Inglenook can read it.
    /// - Parameter yourKey: true for Claude, ChatGPT or Gemini on the user's own key. False for
    ///   Private Cloud Compute, Ollama, the Claude app and AI apps through the Mac connector.
    public func cloudVisibility(for connector: ConnectorID, yourKey: Bool) -> CloudVisibility {
        let grant = grant(for: connector)
        guard grant.access >= .read else { return .none }
        let manifest = ConnectorManifest.manifest(for: connector)
        return min(grant.cloudVisibility, yourKey ? manifest.ownKeyMaxCloudVisibility : manifest.maxCloudVisibility)
    }

    public mutating func set(_ grant: Grant, for connector: ConnectorID) {
        grants[connector] = Self.capped(grant, for: connector)
    }

    private static func capped(_ grant: Grant, for connector: ConnectorID) -> Grant {
        var grant = grant
        let manifest = ConnectorManifest.manifest(for: connector)
        grant.access = min(grant.access, manifest.maxAccess)
        // A source Inglenook cannot read can't be shown to a cloud brain either.
        if grant.access == .off { grant.cloudVisibility = .none }
        // Some sources never reach a cloud brain in full, whatever the user picks. The grant keeps
        // the user's choice up to what a brain on their own key may see; `cloudVisibility(for:yourKey:)`
        // cuts it further for every other brain.
        grant.cloudVisibility = min(grant.cloudVisibility, manifest.ownKeyMaxCloudVisibility)
        // "Allow and tell me" is only kept on actions that may have it (rule 4). Unknown ids are dropped.
        for (tool, choice) in grant.approvals {
            guard let descriptor = ToolDescriptor.descriptor(tool), descriptor.connector == connector else {
                grant.approvals[tool] = nil
                continue
            }
            if choice == .allowAndTell && !descriptor.mayRunWithoutAsking { grant.approvals[tool] = .ask }
        }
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
