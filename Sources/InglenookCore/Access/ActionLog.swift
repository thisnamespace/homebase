import Foundation

/// One change Inglenook made without asking first, because the user chose "Allow and tell me".
/// Like the Sent log, it holds what happened, never what it was about: no titles, names or
/// times from the calendar or reminders (rule 6).
public struct ActionRecord: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var date: Date
    /// The tool id, such as "calendar.create".
    public var tool: String
    /// Which brain proposed it, by name: "Apple's on-device model" or "Claude (Anthropic)".
    public var by: String
    public var undone: Bool

    public init(id: UUID = UUID(), date: Date = Date(), tool: String, by: String, undone: Bool = false) {
        self.id = id
        self.date = date
        self.tool = tool
        self.by = by
        self.undone = undone
    }

    /// What it did, in words, from the tool's own summary.
    public var summary: String { ToolDescriptor.descriptor(tool)?.summary ?? tool }
}
