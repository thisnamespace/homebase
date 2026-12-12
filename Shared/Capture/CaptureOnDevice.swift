import Foundation
import InglenookCore
#if canImport(FoundationModels)
import FoundationModels

/// What Apple's model fills in for one capture, by guided generation. Plain code checks every
/// field afterwards (`CaptureBrain.drafts`), as it does a cloud brain's JSON.
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "The events and reminders with a date in some captured text")
struct CaptureExtraction {
    @Generable
    struct Item {
        @Guide(description: "event, or reminder for something to bring, return or do by a date")
        var kind: String
        @Guide(description: "A short title, such as Year 4 trip to the Science Museum")
        var title: String
        @Guide(description: "ISO 8601 local time such as 2027-01-14T08:45:00, or a date alone such as 2027-01-14 for all day")
        var start: String
        @Guide(description: "ISO 8601 local end time, or empty")
        var end: String
        @Guide(description: "A family member's name from the instructions, or empty")
        var person: String
        @Guide(description: "The line of the captured text it came from")
        var line: String
    }

    @Guide(description: "At most 20 items, in the order they appear")
    var items: [Item]
}
#endif

/// Apple's model reading a capture on this device. It gets the text fenced as data and no tools,
/// and nothing leaves the device. Needs iOS 26 with Apple Intelligence on; plain code has
/// already read the dates before it starts (rule 12).
enum CaptureOnDevice {
    static func found(in text: String, people: [String], now: Date) async throws -> [CaptureBrain.Found] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let session = LanguageModelSession(
                instructions: CaptureBrain.system(people: people, now: now, timeZone: .current))
            let response = try await session.respond(to: CaptureBrain.user(text), generating: CaptureExtraction.self)
            return response.content.items.map { item in
                CaptureBrain.Found(kind: item.kind, title: item.title, start: item.start,
                                   end: item.end.isEmpty ? nil : item.end,
                                   person: item.person.isEmpty ? nil : item.person, line: item.line)
            }
        }
        #endif
        throw BrainError.unreadableResponse(OnDeviceBrain.unavailableReason)
    }

    /// How much text fits in one question to Apple's model on this phone.
    static var characterLimit: Int {
        #if canImport(FoundationModels)
        if #available(iOS 26.4, macOS 26.4, *) {
            return CaptureBrain.onDeviceCharacterLimit(contextSize: SystemLanguageModel.default.contextSize)
        }
        #endif
        return CaptureBrain.onDeviceCharacterLimit(contextSize: nil)
    }
}
