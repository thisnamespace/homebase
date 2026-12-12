import Foundation

/// Where a photo was taken, as it sits in an image file's metadata, and how to take it out before a copy
/// leaves the device. Plain dictionaries keyed by ImageIO's names, so the rules run anywhere; the app reads
/// and writes the files with ImageIO.
public enum PhotoLocation {
    /// ImageIO's `kCGImagePropertyGPSDictionary`: latitude, longitude, altitude, speed, direction.
    public static let gpsKey = "{GPS}"
    /// ImageIO's `kCGImagePropertyIPTCDictionary`, where a place can be written as text.
    public static let iptcKey = "{IPTC}"

    /// The IPTC fields that name a place (ImageIO's `kCGImagePropertyIPTC...` names).
    public static let iptcPlaceKeys: Set<String> = [
        "City",
        "Sub-location",
        "Province/State",
        "Country/PrimaryLocationCode",
        "Country/PrimaryLocationName",
    ]

    /// XMP namespace prefixes whose every field is about place.
    static let xmpPlacePrefixes: Set<String> = ["Iptc4xmpExt"]

    /// XMP fields that name a place, as "prefix:name".
    static let xmpPlaceFields: Set<String> = [
        "photoshop:City", "photoshop:State", "photoshop:Country",
        "Iptc4xmpCore:Location", "Iptc4xmpCore:CountryCode",
    ]

    /// The metadata with every location field taken out: the GPS dictionary whole, and the IPTC fields that
    /// name a place. Everything else, such as the date, camera and orientation, stays. An IPTC dictionary
    /// left empty is dropped.
    public static func removing(from properties: [String: Any]) -> [String: Any] {
        var cleaned = properties
        cleaned.removeValue(forKey: gpsKey)
        if let iptc = cleaned[iptcKey] as? [String: Any] {
            let kept = iptc.filter { !iptcPlaceKeys.contains($0.key) }
            cleaned[iptcKey] = kept.isEmpty ? nil : kept
        }
        return cleaned
    }

    /// The location fields still in this metadata, as "{GPS}" or "{IPTC}.City". Empty when it has none.
    /// The app checks every copy with this before it is shared, and shares nothing if it isn't empty.
    public static func found(in properties: [String: Any]) -> [String] {
        var found: [String] = []
        if properties[gpsKey] != nil { found.append(gpsKey) }
        if let iptc = properties[iptcKey] as? [String: Any] {
            found += iptc.keys.filter(iptcPlaceKeys.contains).sorted().map { "\(iptcKey).\($0)" }
        }
        return found
    }

    /// True when an XMP field is about place: anything EXIF calls GPS, and the IPTC and Photoshop place fields.
    /// XMP is the second copy of metadata inside many files, so it is cleaned as well.
    public static func isPlace(xmpPrefix prefix: String, name: String) -> Bool {
        if xmpPlacePrefixes.contains(prefix) { return true }
        if (prefix == "exif" || prefix == "exifEX") && name.hasPrefix("GPS") { return true }
        return xmpPlaceFields.contains("\(prefix):\(name)")
    }
}
