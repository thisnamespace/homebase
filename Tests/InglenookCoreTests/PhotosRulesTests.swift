import Foundation
import Testing
@testable import InglenookCore

/// The rules agreed for Photos before any PhotoKit code exists: off until switched on, no network,
/// cloud brains capped at dates, counts and labels (on the user's own key too), deletes always confirmed,
/// nothing kept.
@Suite("Photos rules")
struct PhotosRulesTests {
    static let delete = ProposedAction(tool: "photos.delete", arguments: ["photoIDs": "p1,p2,p3"])

    @Test func photosStartOff() {
        #expect(AccessPolicy().grant(for: .photos) == .off)
        #expect(Vault.fresh.policy.grant(for: .photos) == .off)
        #expect(!Vault.fresh.policy.enabledConnectors.contains(.photos))
    }

    @Test func photosNeverUseTheNetwork() {
        let manifest = ConnectorManifest.manifest(for: .photos)
        #expect(manifest.hosts.isEmpty)
        #expect(!manifest.userSuppliedHost)

        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .photos)
        #expect(NetworkGuard(policy: policy, brain: .onDevice).allowedHosts.isEmpty)
        // With a cloud brain, the only host is that brain's own.
        #expect(NetworkGuard(policy: policy, brain: BrainSettings(kind: .claude)).allowedHosts == ["api.anthropic.com"])
    }

    @Test func manifestSaysWhatItReadsAndWrites() {
        let manifest = ConnectorManifest.manifest(for: .photos)
        #expect(manifest.reads.contains("Photos only in iCloud are not downloaded"))
        #expect(manifest.writes.contains("Recently Deleted"))
        #expect(manifest.maxCloudVisibility == .summary)
        #expect(manifest.ownKeyMaxCloudVisibility == .summary)
    }

    // MARK: Cloud brains

    @Test(arguments: CloudVisibility.allCases)
    func brainsNotOnYourKeyNeverSeeMoreThanSummary(asked: CloudVisibility) {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: asked), for: .photos)
        #expect(policy.cloudVisibility(for: .photos, yourKey: false) <= .summary)
        #expect(MCPHandler.visibility(.photos, policy) <= .summary)
        #expect(policy.cloudVisibility(for: .photos, yourKey: true) <= .summary)
    }

    @Test func theCapOnlyAppliesToPhotos() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .calendar)
        #expect(policy.grant(for: .calendar).cloudVisibility == .full)
    }

    @Test func aSavedGrantAboveTheCapIsStillCapped() throws {
        // A vault written by hand, or before the cap existed, asking for everything.
        let json = #"{"grants":{"photos":{"access":"readWrite","cloudVisibility":"full","confirmWrites":false}}}"#
        let policy = try JSONDecoder().decode(AccessPolicy.self, from: Data(json.utf8))
        #expect(policy.cloudVisibility(for: .photos, yourKey: false) == .summary)
        #expect(MCPHandler.visibility(.photos, policy) == .summary)
    }

    @Test(arguments: BrainKind.allCases.filter(\.leavesDevice))
    func cloudBrainsGetNoPlaceOrText(kind: BrainKind) throws {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read, cloudVisibility: .full), for: .photos)
        let photo = ContextItem(id: "p1", source: .photos, title: "3 photos: beach, dog", when: "Sat 14 Aug 2027",
                                detail: "Seaview Bay; sign reads Kiosk 4")
        let seen = try #require(ContextGate.filter([photo], policy: policy, brain: kind).first)
        #expect(seen.title == "3 photos: beach, dog")
        #expect(seen.when == "Sat 14 Aug 2027")
        #expect(seen.detail == nil)
    }

    @Test func theOnDeviceBrainSeesWhatInglenookCanRead() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .photos)
        let photo = ContextItem(id: "p1", source: .photos, title: "beach", detail: "Seaview Bay")
        #expect(ContextGate.filter([photo], policy: policy, brain: .onDevice) == [photo])
    }

    // MARK: Tools and deletes

    @Test func toolsAreDeclared() throws {
        let find = try #require(ToolDescriptor.descriptor("photos.find"))
        #expect(find.connector == .photos)
        #expect(find.effect == .read)
        #expect(!find.alwaysConfirm)

        let delete = try #require(ToolDescriptor.descriptor("photos.delete"))
        #expect(delete.connector == .photos)
        #expect(delete.effect == .write)
        #expect(delete.alwaysConfirm)
    }

    @Test func everyPhotosWriteAlwaysConfirms() {
        let writes = ToolDescriptor.all.filter { $0.connector == .photos && $0.effect == .write }
        #expect(!writes.isEmpty)
        #expect(writes.allSatisfy { $0.alwaysConfirm })
    }

    @Test(arguments: [true, false])
    func deleteWaitsForConfirmWhateverTheSwitch(confirmWrites: Bool) {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary, approvals: confirmWrites ? [:] : ["photos.delete": .allowAndTell]), for: .photos)
        #expect(ActionValidator.decide(Self.delete, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func deleteNeedsReadAndWrite() {
        var policy = AccessPolicy()
        #expect(ActionValidator.decide(Self.delete, policy: policy, from: .onDeviceBrain) == .denied("Photos is not set to allow this"))
        policy.set(Grant(access: .read), for: .photos)
        #expect(ActionValidator.decide(Self.delete, policy: policy, from: .onDeviceBrain) == .denied("Photos is not set to allow this"))
    }

    @Test func otherWritesStillFollowTheSwitch() {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, approvals: ["calendar.create": .allowAndTell]), for: .calendar)
        let create = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming"])
        #expect(ActionValidator.decide(create, policy: policy, from: .onDeviceBrain) == .runAndTell)
    }

    @Test func brainHearsOfPhotosToolsOnlyWhenAllowed() {
        let utc = TimeZone(identifier: "UTC")!
        var policy = AccessPolicy()
        #expect(!PromptBuilder.system(policy: policy, people: [], now: Date(), timeZone: utc).contains("photos."))

        policy.set(Grant(access: .read), for: .photos)
        let read = PromptBuilder.system(policy: policy, people: [], now: Date(), timeZone: utc)
        #expect(read.contains("photos.find"))
        #expect(!read.contains("photos.delete"))

        policy.set(Grant(access: .readWrite), for: .photos)
        #expect(PromptBuilder.system(policy: policy, people: [], now: Date(), timeZone: utc).contains("photos.delete"))
    }

    @Test func aiAppsOnTheMacCanOnlyQueueADelete() async throws {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary, approvals: ["photos.delete": .allowAndTell]), for: .photos)
        let source = FakeSource(ConnectorSnapshot(enabled: true, policy: policy))
        let line = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"inglenook_propose_action","arguments":{"tool":"photos.delete","arguments":{"photoIDs":"p1,p2"}}}}"#
        let reply = try #require(await MCPHandler(source: source).handle(line))
        #expect(!reply.contains("\"isError\":true"))
        #expect(await source.queued.map(\.tool) == ["photos.delete"])
    }

    // MARK: Nothing kept

    @Test func theVaultHasNoPlaceForPhotos() throws {
        // Rule 6: photo contents are read live, never stored. The only mention of photos the vault
        // may hold is the user's grant.
        let fields = Mirror(reflecting: Vault.fresh).children.compactMap(\.label)
        #expect(!fields.contains { $0.localizedCaseInsensitiveContains("photo") })

        var vault = Vault.fresh
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .summary), for: .photos)
        vault.memory.append(MemoryItem(text: "Ella has swimming on Tuesdays", origin: .user))
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(vault))
        #expect(Self.mentions("photo", in: json, at: []) == ["policy.grants.photos"])
    }

    /// The path of every key that contains the word, and every string value that does,
    /// so a photo field, id or label stored anywhere in the vault shows up.
    static func mentions(_ word: String, in value: Any, at path: [String]) -> [String] {
        switch value {
        case let object as [String: Any]:
            return object.flatMap { key, child in
                let here = path + [key]
                let own = key.localizedCaseInsensitiveContains(word) ? [here.joined(separator: ".")] : []
                return own + mentions(word, in: child, at: here)
            }
        case let array as [Any]:
            return array.flatMap { mentions(word, in: $0, at: path) }
        case let string as String:
            return string.localizedCaseInsensitiveContains(word) ? [string] : []
        default:
            return []
        }
    }
}
