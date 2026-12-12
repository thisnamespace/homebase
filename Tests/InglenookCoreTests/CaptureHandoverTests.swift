import Foundation
import Testing
@testable import InglenookCore

/// "Read this in Inglenook": what the Shortcuts action may hand over. The content is invented.
@Suite("Capture handover")
struct CaptureHandoverTests {
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0])
    static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10])
    static let heic = Data([0, 0, 0, 0x18] + Array("ftypheic".utf8) + [0, 0, 0, 0])
    static let pdf = Data("%PDF-1.7\n1 0 obj".utf8)

    @Test func textIsTrimmedAndKept() throws {
        let handover = try CaptureHandover.make(text: "  Year 4 trip, Thursday 14 January\n", file: nil).get()
        #expect(handover.text == "Year 4 trip, Thursday 14 January")
        #expect(handover.file == nil)
        #expect(handover.fileKind == nil)
    }

    @Test func longTextIsCutToTheReaderLimit() throws {
        let text = String(repeating: "a", count: CaptureHandover.maxCharacters + 500)
        let handover = try CaptureHandover.make(text: text, file: nil).get()
        #expect(handover.text?.count == CaptureHandover.maxCharacters)
        #expect(CaptureHandover.maxCharacters == CaptureReader.maxCharacters)
    }

    @Test func nothingToReadIsRefused() {
        #expect(CaptureHandover.make(text: nil, file: nil) == .failure(.empty))
        #expect(CaptureHandover.make(text: " \n ", file: Data()) == .failure(.empty))
    }

    @Test func picturesAndPDFsAreTold() {
        #expect(CaptureHandover.fileKind(of: Self.png) == .image)
        #expect(CaptureHandover.fileKind(of: Self.jpeg) == .image)
        #expect(CaptureHandover.fileKind(of: Self.heic) == .image)
        #expect(CaptureHandover.fileKind(of: Self.pdf) == .pdf)
        #expect(CaptureHandover.fileKind(of: Data([0x0A]) + Self.pdf) == .pdf)
    }

    @Test func otherFilesAreRefused() {
        let zip = Data([0x50, 0x4B, 0x03, 0x04, 0, 0])
        #expect(CaptureHandover.fileKind(of: zip) == nil)
        #expect(CaptureHandover.make(text: nil, file: zip) == .failure(.unsupported))
        #expect(CaptureHandover.make(text: "Some text", file: zip) == .failure(.unsupported))
    }

    @Test func largeFilesAreRefused() {
        var big = Self.png
        big.append(Data(count: CaptureHandover.maxFileBytes))
        #expect(CaptureHandover.make(text: nil, file: big) == .failure(.tooLarge))
    }

    @Test func textAndFileTravelTogether() throws {
        let handover = try CaptureHandover.make(text: "From the class page", file: Self.pdf).get()
        #expect(handover.text == "From the class page")
        #expect(handover.fileKind == .pdf)
    }

    @Test func problemsSayWhatHappened() {
        for problem in [CaptureHandover.Problem.empty, .tooLarge, .unsupported] {
            #expect(!problem.message.isEmpty)
            #expect(!problem.message.contains("—"))
        }
    }
}
