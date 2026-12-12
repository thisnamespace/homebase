import Foundation
import InglenookCore
import Vision

/// Reads the text in a photo or screenshot on this device with Vision. No network, no brain.
/// The image and its text are held in memory only, for as long as the Capture sheet is open (rule 6).
enum CaptureImageText {
    enum Failure: LocalizedError {
        case noText

        var errorDescription: String? { "Inglenook couldn't find any text in that picture." }
    }

    static func text(in image: Data) async throws -> String {
        let text: String
        if #available(iOS 26, macOS 26, *) {
            text = try await document(image)
        } else {
            text = try await lines(image)
        }
        guard text.rangeOfCharacter(from: .alphanumerics) != nil else { throw Failure.noText }
        return text
    }

    /// British English first, then the device's own language.
    private static var languages: [Locale.Language] {
        var languages = [Locale.Language(identifier: "en-GB")]
        let device = Locale.current.language
        if device.minimalIdentifier != "en" { languages.append(device) }
        return languages
    }

    /// iOS 18 to 25: lines of text, top to bottom.
    private static func lines(_ image: Data) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: image)
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// iOS 26 and later: the page's text, then each table row on one line, so a school letter's
    /// table of dates keeps each date with its event.
    @available(iOS 26, macOS 26, *)
    private static func document(_ image: Data) async throws -> String {
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = languages
        request.textRecognitionOptions.useLanguageCorrection = true
        let observations = try await request.perform(on: image)
        var lines: [String] = []
        for observation in observations {
            let document = observation.document
            lines.append(document.text.transcript)
            for table in document.tables {
                for row in table.rows {
                    lines.append(row.map { $0.content.text.transcript.replacingOccurrences(of: "\n", with: " ") }
                        .joined(separator: " | "))
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// The system's date detector, for the forms `CaptureReader` doesn't read itself ("tomorrow at 4").
enum CaptureDetector {
    static func dates(in line: String) -> [DetectedDate] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] }
        return detector.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
            guard let date = match.date, let range = Range(match.range, in: line) else { return nil }
            return DetectedDate(text: String(line[range]), date: date, duration: match.duration > 0 ? match.duration : nil)
        }
    }
}
