import CoreGraphics
import Foundation
import InglenookCore
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Reads the text in a PDF on this device. A PDF with a text layer is read as it is; a scanned one
/// is drawn page by page and read with Vision. No network, no brain. Held in memory only (rule 6).
enum CapturePDFText {
    enum Failure: LocalizedError {
        case unreadable

        var errorDescription: String? { "Inglenook couldn't open that PDF." }
    }

    static func text(in pdf: Data) async throws -> String {
        guard let document = PDFDocument(data: pdf) else { throw Failure.unreadable }
        let pages = (0..<min(document.pageCount, CaptureHandover.maxPDFPages)).compactMap { document.page(at: $0) }
        let layer = pages.compactMap(\.string).joined(separator: "\n")
        if layer.rangeOfCharacter(from: .alphanumerics) != nil { return layer }

        var scanned: [String] = []
        for page in pages {
            guard let image = render(page) else { continue }
            if let text = try? await CaptureImageText.text(in: image) { scanned.append(text) }
        }
        guard !scanned.isEmpty else { throw CaptureImageText.Failure.noText }
        return scanned.joined(separator: "\n")
    }

    /// The page as a PNG, 2,000 pixels on the long side, on white.
    private static func render(_ page: PDFPage) -> Data? {
        guard let ref = page.pageRef else { return nil }
        let box = ref.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let scale = 2000 / max(box.width, box.height)
        let width = Int(box.width * scale), height = Int(box.height * scale)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(ref)
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
