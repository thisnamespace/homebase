import Foundation
import Testing
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
@testable import InglenookCore

/// Roadmap 5.2: the family's own encryption, with fixed test vectors. The device keys are
/// RFC 7748's X25519 examples, so the public keys are checked against the RFC. The safety code
/// and associated data vectors were worked out separately with Python's hashlib, and the sealed
/// box vector with Node's crypto module (OpenSSL). Pinning exact bytes means CryptoKit on Apple
/// platforms and swift-crypto on Linux must agree.
@Suite("Family encryption")
struct FamilyCryptoTests {
    // RFC 7748, section 6.1.
    static let alicePrivate = hex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
    static let alicePublic = hex("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
    static let bobPrivate = hex("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb")
    static let bobPublic = hex("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f")
    static let carolPrivate = Data(repeating: 0x42, count: 32)
    /// The approved device that wraps the family key for the others.
    static let organiserPrivate = Data(repeating: 0x24, count: 32)
    static let organiserPhone = UUID(uuidString: "00000000-0000-0000-0000-0000000000D4")!

    static let samPhone = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
    static let ellaPhone = UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!
    static let oldIPad = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!

    static let familyKeyBytes = Data((0..<32).map { UInt8($0) })
    static let nonce = try! AES.GCM.Nonce(data: Data((0..<12).map { UInt8(0xA0 + $0) }))
    static let fact = Data("Swimming kit goes in on Tuesdays".utf8)

    var alice: FamilyDeviceKey { try! FamilyDeviceKey(rawRepresentation: Self.alicePrivate) }
    var bob: FamilyDeviceKey { try! FamilyDeviceKey(rawRepresentation: Self.bobPrivate) }
    var carol: FamilyDeviceKey { try! FamilyDeviceKey(rawRepresentation: Self.carolPrivate) }
    var organiser: FamilyDeviceKey { try! FamilyDeviceKey(rawRepresentation: Self.organiserPrivate) }
    func familyKey(epoch: UInt32 = 3) -> FamilyKey { try! FamilyKey(epoch: epoch, rawRepresentation: Self.familyKeyBytes) }

    // MARK: Test vectors

    @Test func deviceKeysMatchRFC7748() {
        #expect(alice.publicKey == Self.alicePublic)
        #expect(bob.publicKey == Self.bobPublic)
        #expect(alice.rawRepresentation == Self.alicePrivate)
    }

    @Test func safetyCodeVector() throws {
        #expect(try FamilySafetyCode.digits(for: [Self.alicePublic, Self.bobPublic]) == "5738384204525532291516185931677517220848")
        #expect(try FamilySafetyCode.display(for: [Self.alicePublic]) == "84006 55906 99412 45717 71240 85156 37935 38096")
        #expect(try FamilySafetyCode.display(for: [Self.alicePublic, Self.bobPublic]) == "57383 84204 52553 22915 16185 93167 75172 20848")
        // 40 digits: long enough that nobody in the middle can make two codes match by trying keys.
        #expect(try FamilySafetyCode.digits(for: [Self.alicePublic]).count == 40)
    }

    @Test func associatedDataVector() {
        let aad = FamilyKey.associatedData(recordName: "member.0001", recordType: "Member", epoch: 3)
        #expect(aad == Self.hex("686f6d65626173652d66616d696c792d6974656d2d7631000000064d656d6265720000000b6d656d6265722e3030303100000003"))
    }

    @Test func sealedBoxVector() throws {
        let box = try familyKey().seal(Self.fact, recordName: "member.0001", recordType: "Member", nonce: Self.nonce)
        #expect(box.hexString == Self.sealedVector)
        // The same bytes as AES-GCM with the associated data spelled out by hand.
        let aad = Self.hex("686f6d65626173652d66616d696c792d6974656d2d7631000000064d656d6265720000000b6d656d6265722e3030303100000003")
        let direct = try AES.GCM.seal(Self.fact, using: SymmetricKey(data: Self.familyKeyBytes), nonce: Self.nonce, authenticating: aad)
        #expect(box == Data([1, 0, 0, 0, 3]) + direct.combined!)
        #expect(try familyKey().open(box, recordName: "member.0001", recordType: "Member") == Self.fact)
    }

    static let sealedVector = "0100000003a0a1a2a3a4a5a6a7a8a9aaabb56f154028a26cd8420eeea7271dafbb038c307eb2d82c4cc87b43f51bca0c72a900eb5a195aacb0d513d8cd16dd11dc"

    // MARK: Sealing

    @Test func roundTrip() throws {
        let key = FamilyKey(epoch: 1)
        let box = try key.seal(Self.fact, recordName: "fact.1", recordType: "Fact")
        #expect(try key.open(box, recordName: "fact.1", recordType: "Fact") == Self.fact)
        #expect(try FamilyKey.epoch(of: box) == 1)
    }

    @Test func sealedBytesDoNotContainThePlainText() throws {
        let box = try familyKey().seal(Self.fact, recordName: "fact.1", recordType: "Fact")
        #expect(box.range(of: Self.fact) == nil)
        #expect(box.range(of: Data("Swimming".utf8)) == nil)
        // A fresh nonce each time, so the same fact never seals to the same bytes.
        #expect(try familyKey().seal(Self.fact, recordName: "fact.1", recordType: "Fact") != box)
    }

    @Test func aBoxMovedToAnotherRecordFails() throws {
        let box = try familyKey().seal(Self.fact, recordName: "fact.1", recordType: "Fact")
        #expect(throws: FamilyCryptoError.cannotOpen) { try familyKey().open(box, recordName: "fact.2", recordType: "Fact") }
        #expect(throws: FamilyCryptoError.cannotOpen) { try familyKey().open(box, recordName: "fact.1", recordType: "Request") }
    }

    @Test func aBoxRelabelledWithAnotherEpochFails() throws {
        var box = try familyKey(epoch: 3).seal(Self.fact, recordName: "fact.1", recordType: "Fact")
        box[box.startIndex + 4] = 4
        // Even a key with the same bytes under the new epoch can't open it: the epoch is bound in.
        #expect(throws: FamilyCryptoError.cannotOpen) { try familyKey(epoch: 4).open(box, recordName: "fact.1", recordType: "Fact") }
        #expect(throws: FamilyCryptoError.wrongEpoch(box: 4, key: 3)) { try familyKey(epoch: 3).open(box, recordName: "fact.1", recordType: "Fact") }
    }

    @Test func aWrongKeyOrTamperingFails() throws {
        let box = try familyKey().seal(Self.fact, recordName: "fact.1", recordType: "Fact")
        let other = try FamilyKey(epoch: 3, rawRepresentation: Data(repeating: 9, count: 32))
        #expect(throws: FamilyCryptoError.cannotOpen) { try other.open(box, recordName: "fact.1", recordType: "Fact") }
        var tampered = box
        tampered[tampered.endIndex - 20] ^= 1
        #expect(throws: FamilyCryptoError.cannotOpen) { try familyKey().open(tampered, recordName: "fact.1", recordType: "Fact") }
    }

    @Test func malformedBoxesAreRefused() {
        #expect(throws: FamilyCryptoError.malformedBox) { try FamilyKey.epoch(of: Data([1, 0, 0, 0, 3])) }
        #expect(throws: FamilyCryptoError.malformedBox) { try FamilyKey.epoch(of: Data([2]) + Data(count: 40)) }
    }

    @Test func badKeysAreRefused() {
        #expect(throws: FamilyCryptoError.badKey) { try FamilyDeviceKey(rawRepresentation: Data(count: 31)) }
        #expect(throws: FamilyCryptoError.badKey) { try FamilyKey(epoch: 1, rawRepresentation: Data(count: 16)) }
        #expect(throws: FamilyCryptoError.badKey) { try familyKey().wrap(forDevice: Self.samPhone, publicKey: Data(count: 31), by: organiser, senderDeviceID: Self.organiserPhone) }
    }

    // MARK: Wrapping

    @Test func eachApprovedDeviceUnwrapsTheSameKey() throws {
        let key = familyKey()
        for (device, id) in [(alice, Self.samPhone), (bob, Self.ellaPhone)] {
            let wrapped = try key.wrap(forDevice: id, publicKey: device.publicKey, by: organiser, senderDeviceID: Self.organiserPhone)
            let unwrapped = try wrapped.unwrap(with: device, deviceID: id, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey)
            #expect(unwrapped.epoch == 3)
            #expect(unwrapped.rawRepresentation == Self.familyKeyBytes)
            #expect(wrapped.ciphertext.range(of: Self.familyKeyBytes) == nil)
        }
    }

    @Test func aWrappedKeyOpensOnlyForItsDevice() throws {
        let wrapped = try familyKey().wrap(forDevice: Self.samPhone, publicKey: alice.publicKey, by: organiser, senderDeviceID: Self.organiserPhone)
        #expect(throws: FamilyCryptoError.notForThisDevice) { try wrapped.unwrap(with: bob, deviceID: Self.ellaPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey) }
        #expect(throws: FamilyCryptoError.cannotOpen) { try wrapped.unwrap(with: bob, deviceID: Self.samPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey) }
        // Relabelling it for another device or epoch breaks it.
        var relabelled = wrapped
        relabelled.deviceID = Self.ellaPhone
        #expect(throws: FamilyCryptoError.cannotOpen) { try relabelled.unwrap(with: alice, deviceID: Self.ellaPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey) }
        relabelled = wrapped
        relabelled.epoch = 4
        #expect(throws: FamilyCryptoError.cannotOpen) { try relabelled.unwrap(with: alice, deviceID: Self.samPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey) }
    }

    /// Anyone can read a device's public key in the shared zone. A key wrapped by someone who
    /// isn't an approved device must not open, whoever it claims to be from.
    @Test func aKeyWrappedByAnUnapprovedDeviceIsRefused() throws {
        let attackersKey = try FamilyKey(epoch: 4, rawRepresentation: Data(repeating: 0xEE, count: 32))
        // Carol is not approved. She wraps her own key for Sam's phone and says the organiser sent it.
        let forged = try attackersKey.wrap(forDevice: Self.samPhone, publicKey: alice.publicKey,
                                           by: carol, senderDeviceID: Self.organiserPhone)
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try forged.unwrap(with: alice, deviceID: Self.samPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey)
        }
        // Naming herself doesn't help: the receiver only offers devices it has approved.
        let named = try attackersKey.wrap(forDevice: Self.samPhone, publicKey: alice.publicKey,
                                          by: carol, senderDeviceID: Self.oldIPad)
        #expect(throws: FamilyCryptoError.notFromThatDevice) {
            try named.unwrap(with: alice, deviceID: Self.samPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey)
        }
        // A real wrap with its sender swapped afterwards fails too.
        var relabelled = try familyKey().wrap(forDevice: Self.samPhone, publicKey: alice.publicKey,
                                              by: organiser, senderDeviceID: Self.organiserPhone)
        relabelled.senderDeviceID = Self.ellaPhone
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try relabelled.unwrap(with: alice, deviceID: Self.samPhone, sender: Self.ellaPhone, senderPublicKey: bob.publicKey)
        }
        #expect(throws: FamilyCryptoError.badKey) {
            try relabelled.unwrap(with: alice, deviceID: Self.samPhone, sender: Self.ellaPhone, senderPublicKey: Data(count: 31))
        }
    }

    @Test func aWrappedKeyRoundTripsAsJSON() throws {
        let wrapped = try familyKey().wrap(forDevice: Self.samPhone, publicKey: alice.publicKey, by: organiser, senderDeviceID: Self.organiserPhone)
        let decoded = try JSONDecoder().decode(FamilyWrappedKey.self, from: JSONEncoder().encode(wrapped))
        #expect(try decoded.unwrap(with: alice, deviceID: Self.samPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey).rawRepresentation == Self.familyKeyBytes)
    }

    // MARK: Removal and a new epoch

    @Test func aRemovedDeviceCannotOpenANewEpoch() throws {
        let old = familyKey(epoch: 3)
        let oldIPadKey = try old.wrap(forDevice: Self.oldIPad, publicKey: carol.publicKey, by: organiser, senderDeviceID: Self.organiserPhone).unwrap(with: carol, deviceID: Self.oldIPad, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey)
        // The old iPad is removed: the next key is wrapped only for the phones that stay.
        let (next, wrapped) = try old.rotated(for: [Self.samPhone: alice.publicKey, Self.ellaPhone: bob.publicKey], by: organiser, senderDeviceID: Self.organiserPhone)
        #expect(next.epoch == 4)
        #expect(next.rawRepresentation != old.rawRepresentation)
        #expect(Set(wrapped.map(\.deviceID)) == [Self.samPhone, Self.ellaPhone])

        let box = try next.seal(Self.fact, recordName: "fact.1", recordType: "Fact")
        // Phones that stay open it.
        let sam = try wrapped.first { $0.deviceID == Self.samPhone }!.unwrap(with: alice, deviceID: Self.samPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey)
        let ella = try wrapped.first { $0.deviceID == Self.ellaPhone }!.unwrap(with: bob, deviceID: Self.ellaPhone, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey)
        #expect(try sam.open(box, recordName: "fact.1", recordType: "Fact") == Self.fact)
        #expect(try ella.open(box, recordName: "fact.1", recordType: "Fact") == Self.fact)
        // The removed iPad has no wrapped key, can't unwrap anyone else's, and its old key fails.
        for item in wrapped {
            #expect(throws: FamilyCryptoError.cannotOpen) { try item.unwrap(with: carol, deviceID: item.deviceID, sender: Self.organiserPhone, senderPublicKey: organiser.publicKey) }
        }
        #expect(throws: FamilyCryptoError.wrongEpoch(box: 4, key: 3)) { try oldIPadKey.open(box, recordName: "fact.1", recordType: "Fact") }
        let forced = try FamilyKey(epoch: 4, rawRepresentation: oldIPadKey.rawRepresentation)
        #expect(throws: FamilyCryptoError.cannotOpen) { try forced.open(box, recordName: "fact.1", recordType: "Fact") }
    }

    @Test func resealingMovesAnItemToTheNewEpoch() throws {
        let old = familyKey(epoch: 3)
        let box = try old.seal(Self.fact, recordName: "fact.1", recordType: "Fact")
        let (next, _) = try old.rotated(for: [Self.samPhone: alice.publicKey], by: organiser, senderDeviceID: Self.organiserPhone)
        let resealed = try next.reseal(box, from: old, recordName: "fact.1", recordType: "Fact")
        #expect(try FamilyKey.epoch(of: resealed) == 4)
        #expect(try next.open(resealed, recordName: "fact.1", recordType: "Fact") == Self.fact)
        #expect(throws: FamilyCryptoError.wrongEpoch(box: 4, key: 3)) { try old.open(resealed, recordName: "fact.1", recordType: "Fact") }
    }

    // MARK: Safety code

    @Test func safetyCodeIsTheSameInAnyOrder() throws {
        let keys = [Self.alicePublic, Self.bobPublic, carol.publicKey]
        let code = try FamilySafetyCode.digits(for: keys)
        #expect(try FamilySafetyCode.digits(for: keys.reversed()) == code)
        #expect(try FamilySafetyCode.digits(for: [keys[1], keys[2], keys[0]]) == code)
        #expect(code.count == 40 && code.allSatisfy(\.isNumber))
    }

    @Test func safetyCodeChangesWhenAnyKeyChanges() throws {
        let keys = [Self.alicePublic, Self.bobPublic, carol.publicKey]
        let code = try FamilySafetyCode.digits(for: keys)
        for index in keys.indices {
            for byte in [0, 31] {
                var changed = keys
                changed[index][changed[index].startIndex + byte] ^= 0x01
                #expect(try FamilySafetyCode.digits(for: changed) != code)
            }
        }
        // A device added or left out changes it too.
        #expect(try FamilySafetyCode.digits(for: Array(keys.dropLast())) != code)
        #expect(try FamilySafetyCode.digits(for: keys + [FamilyDeviceKey().publicKey]) != code)
    }

    @Test func safetyCodeNeedsRealKeys() {
        #expect(throws: FamilyCryptoError.badKey) { try FamilySafetyCode.digits(for: []) }
        #expect(throws: FamilyCryptoError.badKey) { try FamilySafetyCode.digits(for: [Data(count: 31)]) }
    }

    // MARK: Helpers

    static func hex(_ string: String) -> Data {
        var data = Data()
        var index = string.startIndex
        while index < string.endIndex {
            let next = string.index(index, offsetBy: 2)
            data.append(UInt8(string[index..<next], radix: 16)!)
            index = next
        }
        return data
    }
}

extension Data {
    fileprivate var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
