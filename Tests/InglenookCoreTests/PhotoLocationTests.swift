import Foundation
import Testing
@testable import InglenookCore

/// Step 3.5: copies shared without where they were taken. The metadata is invented, shaped like what
/// ImageIO reads from an iPhone photo.
@Suite("Location removed when sharing")
struct PhotoLocationTests {
    static var metadata: [String: Any] { [
        "PixelWidth": 4032,
        "PixelHeight": 3024,
        "Orientation": 6,
        "{Exif}": ["DateTimeOriginal": "2027:03:02 10:15:00", "LensModel": "Back camera"],
        "{TIFF}": ["Make": "Apple", "Model": "iPhone"],
        "{GPS}": [
            "Latitude": 12.3456, "LatitudeRef": "N", "Longitude": 65.4321, "LongitudeRef": "W",
            "Altitude": 20.0, "Speed": 0.0, "ImgDirection": 180.0,
        ] as [String: Any],
        "{IPTC}": [
            "City": "Exampleton", "Sub-location": "Park Road", "Province/State": "Examplshire",
            "Country/PrimaryLocationName": "Exampleland", "Country/PrimaryLocationCode": "EX",
            "Caption/Abstract": "Sam at the pool",
        ] as [String: Any],
    ] }

    @Test func removesGPSAndPlaceNames() {
        let cleaned = PhotoLocation.removing(from: Self.metadata)
        #expect(cleaned["{GPS}"] == nil)
        let iptc = cleaned["{IPTC}"] as? [String: Any]
        #expect(iptc?.keys.sorted() == ["Caption/Abstract"])
        #expect(PhotoLocation.found(in: cleaned).isEmpty)
    }

    @Test func keepsEverythingElse() {
        let cleaned = PhotoLocation.removing(from: Self.metadata)
        #expect(cleaned["PixelWidth"] as? Int == 4032)
        #expect(cleaned["Orientation"] as? Int == 6)
        #expect((cleaned["{Exif}"] as? [String: Any])?["DateTimeOriginal"] as? String == "2027:03:02 10:15:00")
        #expect((cleaned["{TIFF}"] as? [String: Any])?["Make"] as? String == "Apple")
    }

    @Test func dropsAnIPTCDictionaryLeftEmpty() {
        let cleaned = PhotoLocation.removing(from: ["{IPTC}": ["City": "Exampleton"], "Orientation": 1])
        #expect(cleaned["{IPTC}"] == nil)
        #expect(cleaned.keys.sorted() == ["Orientation"])
    }

    @Test func leavesMetadataWithNoLocationAlone() {
        let plain: [String: Any] = ["PixelWidth": 100, "{Exif}": ["LensModel": "Front camera"]]
        let cleaned = PhotoLocation.removing(from: plain)
        #expect(cleaned.keys.sorted() == plain.keys.sorted())
        #expect(PhotoLocation.found(in: plain).isEmpty)
    }

    @Test func findsWhatIsLeft() {
        #expect(PhotoLocation.found(in: Self.metadata) == [
            "{GPS}", "{IPTC}.City", "{IPTC}.Country/PrimaryLocationCode", "{IPTC}.Country/PrimaryLocationName",
            "{IPTC}.Province/State", "{IPTC}.Sub-location",
        ])
    }

    @Test func knowsXMPPlaceFields() {
        #expect(PhotoLocation.isPlace(xmpPrefix: "exif", name: "GPSLatitude"))
        #expect(PhotoLocation.isPlace(xmpPrefix: "exifEX", name: "GPSHPositioningError"))
        #expect(PhotoLocation.isPlace(xmpPrefix: "photoshop", name: "City"))
        #expect(PhotoLocation.isPlace(xmpPrefix: "Iptc4xmpCore", name: "Location"))
        #expect(PhotoLocation.isPlace(xmpPrefix: "Iptc4xmpExt", name: "LocationShown"))
        #expect(!PhotoLocation.isPlace(xmpPrefix: "exif", name: "DateTimeOriginal"))
        #expect(!PhotoLocation.isPlace(xmpPrefix: "photoshop", name: "DateCreated"))
        #expect(!PhotoLocation.isPlace(xmpPrefix: "dc", name: "description"))
    }

    @Test func switchIsOnByDefaultAndForOlderVaults() throws {
        #expect(Vault.fresh.removeLocationWhenSharing)
        let older = try JSONDecoder().decode(Vault.self, from: Data(#"{"version":1}"#.utf8))
        #expect(older.removeLocationWhenSharing)
        var off = Vault.fresh
        off.removeLocationWhenSharing = false
        let reopened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(off))
        #expect(!reopened.removeLocationWhenSharing)
    }
}
