import Foundation

/// Something handed to Inglenook by the "Read this in Inglenook" Shortcuts action: some text, a picture
/// or a PDF. It is held in memory only, until Inglenook is unlocked and the Capture sheet reads it
/// (rules 6 and 10). Nothing here reads what the item says; it only checks its size and kind.
public struct CaptureHandover: Sendable, Equatable {
    public enum FileKind: String, Sendable { case image, pdf }

    public enum Problem: Error, Equatable, Sendable {
        case empty
        case tooLarge
        case unsupported

        public var message: String {
            switch self {
            case .empty: "There was nothing to read. Share some text, a picture or a PDF."
            case .tooLarge: "That file is too large for Inglenook to read. The limit is 20 MB."
            case .unsupported: "Inglenook reads text, pictures and PDFs only."
            }
        }
    }

    /// The most text kept from one handover, the same as `CaptureReader` reads.
    public static let maxCharacters = CaptureReader.maxCharacters
    /// The largest file accepted. A full-resolution photo is well under this.
    public static let maxFileBytes = 20 * 1024 * 1024
    /// The most PDF pages read. A school letter is one or two.
    public static let maxPDFPages = 10

    public let text: String?
    public let file: Data?
    public let fileKind: FileKind?

    /// Checks what Shortcuts handed over. Text is trimmed and cut to `maxCharacters`; a file must be
    /// a picture or a PDF, told apart by its first bytes, and no larger than `maxFileBytes`.
    public static func make(text: String?, file: Data?) -> Result<CaptureHandover, Problem> {
        var kept = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        if kept?.isEmpty == true { kept = nil }
        if let value = kept, value.count > maxCharacters { kept = String(value.prefix(maxCharacters)) }

        var kind: FileKind?
        var data = file
        if let file, file.isEmpty { data = nil }
        if let file = data {
            guard file.count <= maxFileBytes else { return .failure(.tooLarge) }
            guard let found = fileKind(of: file) else { return .failure(.unsupported) }
            kind = found
        }
        guard kept != nil || data != nil else { return .failure(.empty) }
        return .success(CaptureHandover(text: kept, file: data, fileKind: kind))
    }

    /// The kind of file from its first bytes. The type Shortcuts reports can be missing or generic.
    public static func fileKind(of data: Data) -> FileKind? {
        let head = [UInt8](data.prefix(1024))
        func starts(_ bytes: [UInt8], at offset: Int = 0) -> Bool {
            head.count >= offset + bytes.count && Array(head[offset..<offset + bytes.count]) == bytes
        }
        // "%PDF-" may follow a few junk bytes; readers accept it within the first kilobyte.
        let pdf: [UInt8] = Array("%PDF-".utf8)
        if head.count >= pdf.count, (0...(head.count - pdf.count)).contains(where: { Array(head[$0..<$0 + pdf.count]) == pdf }) {
            return .pdf
        }
        if starts([0x89, 0x50, 0x4E, 0x47]) { return .image }          // PNG
        if starts([0xFF, 0xD8, 0xFF]) { return .image }                // JPEG
        if starts(Array("GIF8".utf8)) { return .image }                // GIF
        if starts([0x49, 0x49, 0x2A, 0x00]) || starts([0x4D, 0x4D, 0x00, 0x2A]) { return .image } // TIFF
        if starts(Array("BM".utf8)) { return .image }                  // BMP
        if starts(Array("RIFF".utf8)), starts(Array("WEBP".utf8), at: 8) { return .image }
        // HEIC, HEIF and AVIF: an ISO box "ftyp" with an image brand.
        if starts(Array("ftyp".utf8), at: 4), head.count >= 12,
           let brand = String(bytes: head[8..<12], encoding: .ascii),
           ["heic", "heix", "heim", "heis", "hevc", "hevx", "mif1", "msf1", "avif", "avis"].contains(brand) {
            return .image
        }
        return nil
    }
}
