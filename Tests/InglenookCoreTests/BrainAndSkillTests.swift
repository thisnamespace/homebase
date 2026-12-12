import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

@Suite("Brain requests")
struct BrainRequestTests {
    func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func onDeviceBrainHasNoRequest() {
        #expect(throws: BrainError.onDeviceHasNoRequest) {
            try BrainRequest.make(settings: .onDevice, apiKey: nil, system: "s", user: "u")
        }
    }

    @Test(arguments: [BrainKind.claude, .openAI, .gemini])
    func cloudBrainsNeedAKey(kind: BrainKind) {
        #expect(throws: BrainError.missingAPIKey) {
            try BrainRequest.make(settings: BrainSettings(kind: kind), apiKey: "  ", system: "s", user: "u")
        }
    }

    @Test func claudeRequest() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .claude), apiKey: "k", system: "sys", user: "hello")
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "k")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        let json = try body(request)
        #expect(json["system"] as? String == "sys")
        #expect(json["model"] as? String == "claude-sonnet-5-5")
    }

    @Test func openAIRequestAsksNotToStore() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .openAI), apiKey: "k", system: "sys", user: "hello")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        #expect(try body(request)["store"] as? Bool == false)
    }

    @Test func geminiRequestAsksNotToStore() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .gemini), apiKey: "k", system: "sys", user: "hello")
        #expect(request.url?.host == "generativelanguage.googleapis.com")
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "k")
        #expect(try body(request)["store"] as? Bool == false)
    }

    @Test func ollamaUsesTheUsersHost() throws {
        let settings = BrainSettings(kind: .ollama, ollamaHost: "192.168.1.20:11434")
        let request = try BrainRequest.make(settings: settings, apiKey: nil, system: "s", user: "u")
        #expect(request.url?.absoluteString == "http://192.168.1.20:11434/api/chat")
    }

    @Test func everyRequestPassesTheGuardForItsOwnBrain() throws {
        for kind in [BrainKind.claude, .openAI, .gemini, .ollama] {
            let settings = BrainSettings(kind: kind, ollamaHost: "10.0.0.5:11434")
            let request = try BrainRequest.make(settings: settings, apiKey: "k", system: "s", user: "u")
            let guardian = NetworkGuard(policy: AccessPolicy(), brain: settings)
            try guardian.check(try #require(request.url))
        }
    }

    @Test func readsEachProvidersReply() throws {
        let claude = #"{"content":[{"type":"text","text":"Hi"}]}"#
        let openAI = #"{"choices":[{"message":{"content":"Hi"}}]}"#
        let gemini = #"{"candidates":[{"content":{"parts":[{"text":"Hi"}]}}]}"#
        let ollama = #"{"message":{"content":"Hi"}}"#
        #expect(try BrainRequest.text(from: Data(claude.utf8), kind: .claude) == "Hi")
        #expect(try BrainRequest.text(from: Data(openAI.utf8), kind: .openAI) == "Hi")
        #expect(try BrainRequest.text(from: Data(gemini.utf8), kind: .gemini) == "Hi")
        #expect(try BrainRequest.text(from: Data(ollama.utf8), kind: .ollama) == "Hi")
    }
}

@Suite("Brain replies")
struct BrainReplyTests {
    @Test func readsJSONInsideACodeFence() {
        let text = """
        Here you go:
        ```json
        {"reply": "Added swimming.", "actions": [{"tool": "calendar.create", "arguments": {"title": "Swimming"}}],
         "memories": ["Ella swims on Tuesdays"]}
        ```
        """
        let reply = BrainReply.parse(text)
        #expect(reply.reply == "Added swimming.")
        #expect(reply.actions.map(\.tool) == ["calendar.create"])
        #expect(reply.memories == ["Ella swims on Tuesdays"])
    }

    @Test func plainTextBecomesTheReply() {
        #expect(BrainReply.parse("  Nothing on today.  ") == BrainReply(reply: "Nothing on today."))
    }

    @Test func readsSkillDrafts() {
        let text = #"{"reply":"ok","skills":[{"name":"Sunday clash check","instruction":"Check next week","schedule":{"kind":"weekly","weekday":1,"hour":18,"minute":0}}]}"#
        let skill = BrainReply.parse(text).skills.first
        #expect(skill?.name == "Sunday clash check")
        #expect(skill?.tools == [])
        #expect(skill?.schedule == SkillSchedule(kind: .weekly, weekday: 1, hour: 18, minute: 0))
    }
}

@Suite("Skills")
struct SkillTests {
    var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    func date(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: text)!
    }

    @Test func aSkillCannotUseMoreThanTheGrantAllows() {
        let draft = SkillDraft(name: "Add pickups", instruction: "Add school pickups", tools: ["calendar.create"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .calendar)
        #expect(SkillBook.problems(with: draft, policy: policy) == ["It needs write access to Calendars"])
        policy.set(Grant(access: .readWrite), for: .calendar)
        #expect(SkillBook.problems(with: draft, policy: policy).isEmpty)
    }

    @Test func unknownActionsAndBadTimesAreProblems() {
        let draft = SkillDraft(name: "x", instruction: "y", tools: ["files.delete"], schedule: SkillSchedule(kind: .daily, hour: 25))
        let problems = SkillBook.problems(with: draft, policy: AccessPolicy())
        #expect(problems.contains("It uses an action Inglenook doesn't have: files.delete"))
        #expect(problems.contains("Its schedule is not a real time"))
    }

    @Test func brainSkillsArriveAsProposals() {
        var skills: [Skill] = []
        SkillBook.propose([SkillDraft(name: "Weekly check", instruction: "Check")], into: &skills)
        SkillBook.propose([SkillDraft(name: "weekly CHECK", instruction: "Again")], into: &skills)
        #expect(skills.count == 1)
        #expect(skills.first?.status == .proposed)
        #expect(skills.first?.origin == .brain)
    }

    @Test func proposedSkillsNeverRun() {
        let created = date("2026-12-01T09:00:00Z")
        let skill = Skill(draft: SkillDraft(name: "Daily", instruction: "x", schedule: SkillSchedule(kind: .daily, hour: 7, minute: 0)),
                          status: .proposed, origin: .brain, createdAt: created)
        #expect(SkillBook.due([skill], now: date("2026-12-07T08:00:00Z"), calendar: london).isEmpty)
    }

    @Test func approvedDailySkillRunsOncePerDay() {
        let created = date("2026-12-01T09:00:00Z")
        var skill = Skill(draft: SkillDraft(name: "Daily", instruction: "x", schedule: SkillSchedule(kind: .daily, hour: 7, minute: 0)),
                          status: .approved, origin: .user, createdAt: created)
        let now = date("2026-12-07T08:00:00Z")
        #expect(SkillBook.due([skill], now: now, calendar: london).count == 1)
        skill.lastRun = now
        #expect(SkillBook.due([skill], now: date("2026-12-07T20:00:00Z"), calendar: london).isEmpty)
        #expect(SkillBook.due([skill], now: date("2026-12-08T07:30:00Z"), calendar: london).count == 1)
    }
}

@Suite("Clashes")
struct ClashTests {
    func event(_ id: String, _ start: TimeInterval, _ end: TimeInterval, person: String?, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: id, start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end),
                    isAllDay: allDay, calendarID: "c", person: person)
    }

    @Test func findsOverlapsForTheSamePerson() {
        let events = [
            event("swim", 1000, 2000, person: "Ella"),
            event("piano", 1500, 2500, person: "Ella"),
            event("football", 1500, 2500, person: "Sam"),
            event("dentist", 2000, 3000, person: "Ella")
        ]
        let clashes = ClashDetector.clashes(in: events)
        #expect(clashes.map { "\($0.first.id)-\($0.second.id)" } == ["swim-piano", "piano-dentist"])
    }

    @Test func ignoresAllDayAndUntaggedEvents() {
        let events = [
            event("holiday", 0, 86_400, person: "Ella", allDay: true),
            event("swim", 1000, 2000, person: "Ella"),
            event("work", 1000, 2000, person: nil)
        ]
        #expect(ClashDetector.clashes(in: events).isEmpty)
    }
}

@Suite("On-device model")
struct OnDeviceModelTests {
    @Test func aPhoneWithTheFirstWindowKeepsFortyItems() {
        #expect(OnDeviceBudget.itemLimit(contextSize: 4096) == 40)
    }

    @Test func anIPhone17ProWindowGetsTwiceAsMany() {
        #expect(OnDeviceBudget.itemLimit(contextSize: 8192) == 80)
    }

    @Test(arguments: [nil, 0, -1] as [Int?])
    func anUnknownWindowFallsBackToForty(size: Int?) {
        #expect(OnDeviceBudget.itemLimit(contextSize: size) == 40)
    }

    @Test func oddReadingsStayWithinBounds() {
        #expect(OnDeviceBudget.itemLimit(contextSize: 512) == 20)
        #expect(OnDeviceBudget.itemLimit(contextSize: 1_000_000) == 120)
    }

    @Test func onlyAppleIntelligenceBeingOffOrLoadingIsFixableOnThePhone() {
        let fixable = OnDeviceStatus.allCases.filter(\.fixableOnThisDevice)
        #expect(fixable == [.switchedOff, .notReady])
    }

    @Test func aCapablePhoneIsNeverToldItCannotRunTheModel() {
        for status in [OnDeviceStatus.switchedOff, .notReady] {
            #expect(!status.message.contains("can't run"))
            #expect(status.message.contains("add events by hand"))
        }
        #expect(OnDeviceStatus.switchedOff.message.contains("Apple Intelligence & Siri"))
    }

    @Test func everyStatusHasItsOwnMessage() {
        let messages = Set(OnDeviceStatus.allCases.map(\.message))
        #expect(messages.count == OnDeviceStatus.allCases.count)
    }
}
