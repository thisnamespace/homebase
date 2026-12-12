import Foundation

public enum NetworkGuardError: Error, Equatable, Sendable {
    case hostNotAllowed(String)
    case noHost
}

/// The only door to the network. Every request the app makes goes through `check`,
/// and a host is allowed only while a switched-on connector or the chosen brain declares it.
public struct NetworkGuard: Sendable, Equatable {
    public let allowedHosts: Set<String>

    public init(policy: AccessPolicy, brain: BrainSettings, homeAssistantHost: String = "") {
        var hosts = Set<String>()
        for id in policy.enabledConnectors {
            let manifest = ConnectorManifest.manifest(for: id)
            hosts.formUnion(manifest.hosts)
            if manifest.userSuppliedHost, id == .homeAssistant, let host = HostName.host(of: homeAssistantHost) {
                hosts.insert(host)
            }
        }
        hosts.formUnion(brain.hosts)
        allowedHosts = hosts
    }

    public func check(_ url: URL) throws {
        guard let host = url.host?.lowercased(), !host.isEmpty else { throw NetworkGuardError.noHost }
        guard allowedHosts.contains(host) else { throw NetworkGuardError.hostNotAllowed(host) }
    }
}

/// One line in the Sent log: what left the device, when, and why. Bodies are never stored.
public struct EgressRecord: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var date: Date
    public var host: String
    public var purpose: String
    public var sources: [ConnectorID]
    public var bytesSent: Int

    public init(id: UUID = UUID(), date: Date = Date(), host: String, purpose: String, sources: [ConnectorID], bytesSent: Int) {
        self.id = id
        self.date = date
        self.host = host
        self.purpose = purpose
        self.sources = sources
        self.bytesSent = bytesSent
    }
}
