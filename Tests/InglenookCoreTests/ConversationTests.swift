import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

@Suite("Conversation")
struct ConversationTests {
    let history = [
        ConversationTurn(role: .user, text: "What's on Saturday?"),
        ConversationTurn(role: .assistant, text: "Swimming at 09:00 for Ella.")
    ]

    func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    var readCalendar: AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .calendar)
        return policy
    }

    @Test func historyComesBeforeTheNewQuestion() {
        var conversation = Conversation()
        conversation.record(question: "What's on Saturday?", reply: "Swimming at 09:00 for Ella.", brain: .claude, policy: readCalendar)
        #expect(conversation.history(brain: .claude, policy: readCalendar) == history)
    }

    @Test func aNewBrainStartsAfresh() {
        var conversation = Conversation()
        conversation.record(question: "What's on Saturday?", reply: "Swimming.", brain: .onDevice, policy: readCalendar)
        // What the on-device brain saw must not reach a cloud brain.
        #expect(conversation.history(brain: .claude, policy: readCalendar).isEmpty)
        conversation.record(question: "And Sunday?", reply: "Nothing.", brain: .claude, policy: readCalendar)
        #expect(conversation.turns.count == 2)
        #expect(conversation.turns.first?.text == "And Sunday?")
    }

    @Test func changedAccessStartsAfresh() {
        var conversation = Conversation()
        conversation.record(question: "What's on Saturday?", reply: "Swimming.", brain: .claude, policy: readCalendar)
        #expect(conversation.history(brain: .claude, policy: AccessPolicy()).isEmpty)
    }

    @Test func onDeviceGetsFewerTurns() {
        var conversation = Conversation()
        for index in 1...15 {
            conversation.record(question: "Q\(index)", reply: "A\(index)", brain: .onDevice, policy: readCalendar)
        }
        let onDevice = conversation.history(brain: .onDevice, policy: readCalendar)
        #expect(onDevice.count == Conversation.maxOnDeviceTurns)
        #expect(onDevice.last?.text == "A15")
    }

    @Test func clearForgetsEverything() {
        var conversation = Conversation()
        conversation.record(question: "Q", reply: "A", brain: .claude, policy: readCalendar)
        conversation.clear()
        #expect(conversation == Conversation())
    }

    @Test func repliesGoBackInTheShapeTheBrainAnswersIn() throws {
        let reply = try #require(history.last?.promptText)
        let json = try #require(JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: String])
        #expect(json == ["reply": "Swimming at 09:00 for Ella."])
    }

    @Test func claudeGetsEachTurnAsAMessage() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .claude), apiKey: "k", system: "s", user: "Context\nQuestion: And Sunday?", history: history)
        let messages = try #require(try body(request)["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["user", "assistant", "user"])
        #expect(messages[0]["content"] == "What's on Saturday?")
        #expect(messages[2]["content"] == "Context\nQuestion: And Sunday?")
    }

    @Test func openAIAndOllamaKeepTheSystemFirst() throws {
        for kind in [BrainKind.openAI, .ollama] {
            let settings = BrainSettings(kind: kind, ollamaHost: "10.0.0.5:11434")
            let request = try BrainRequest.make(settings: settings, apiKey: "k", system: "s", user: "u", history: history)
            let messages = try #require(try body(request)["messages"] as? [[String: String]])
            #expect(messages.map { $0["role"] } == ["system", "user", "assistant", "user"])
        }
    }

    @Test func geminiCallsInglenookModel() throws {
        let request = try BrainRequest.make(settings: BrainSettings(kind: .gemini), apiKey: "k", system: "s", user: "u", history: history)
        let contents = try #require(try body(request)["contents"] as? [[String: Any]])
        #expect(contents.map { $0["role"] as? String } == ["user", "model", "user"])
    }

    @Test func onDevicePromptWritesTheConversationOut() {
        let prompt = PromptBuilder.user(question: "And Sunday?", context: [], history: history)
        #expect(prompt.contains("Earlier in this conversation:\nFamily: What's on Saturday?\nInglenook: "))
        #expect(prompt.hasSuffix("Question: And Sunday?"))
        #expect(!PromptBuilder.user(question: "Q", context: []).contains("Earlier"))
    }
}
