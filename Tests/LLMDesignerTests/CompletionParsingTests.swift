import Testing
import Foundation
@testable import LLMDesigner

/// A single completion as servers really send it: plain, streamed although not asked to, cut off, only thinking, or
/// not JSON at all. Each case gives the answer or a message that says what happened.
@Suite("Einzelne Antworten lesen")
struct CompletionParsingTests {
    private func read(_ body: String) throws -> String {
        try LLMClient.completionContent(from: Data(body.utf8), provider: .cometAPI, maxTokens: 2500)
    }

    private func message(_ body: String) -> String? {
        do {
            _ = try read(body)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @Test func plainAnswer() throws {
        #expect(try read(#"{"choices":[{"message":{"role":"assistant","content":"{\"ok\":true}"},"finish_reason":"stop"}]}"#) == #"{"ok":true}"#)
    }

    @Test func streamedAlthoughNotAskedTo() throws {
        let body = """
        data: {"choices":[{"delta":{"reasoning_content":"Hm."}}]}

        data: {"choices":[{"delta":{"content":"{\\"titel\\":"}}]}

        data: {"choices":[{"delta":{"content":"\\"A\\"}"},"finish_reason":"stop"}]}

        data: [DONE]
        """
        #expect(try read(body) == #"{"titel":"A"}"#)
    }

    @Test func thinkingInsideTheAnswerIsDropped() throws {
        #expect(try read(#"{"choices":[{"message":{"content":"<think>erst überlegen {x}</think>\n{\"a\":1}"}}]}"#) == #"{"a":1}"#)
    }

    @Test func cutOffAndThinkingOnlyAndGarbageSayWhatHappened() {
        let cut = message(#"{"choices":[{"message":{"content":"{\"titel\":\"Photo"},"finish_reason":"length"}]}"#)
        #expect(cut == "Die Antwort von CometAPI wurde nach 2500 Tokens abgeschnitten.")
        let thinking = message(#"{"choices":[{"message":{"content":"","reasoning_content":"Lange Überlegung"},"finish_reason":"length"}]}"#)
        #expect(thinking?.contains("noch während das Modell nachdachte") == true)
        #expect(message(#"{"choices":[{"message":{"content":null,"reasoning_content":"Nur Gedanken"}}]}"#) == "CometAPI hat nur nachgedacht und keine Antwort geschrieben.")
        #expect(message("<html>Bad Gateway</html>") == "CometAPI hat keine lesbare Antwort geschickt: „<html>Bad Gateway</html>“")
    }
}

/// CometAPI doesn't hold Qwen to a schema; the schema goes into the prompt, and no `response_format` goes out.
@Suite("Schema im Prompt")
struct SchemaInPromptTests {
    @Test func cometGetsTheSchemaAsAnInstruction() async throws {
        let server = try FakeLLMServer()
        defer { server.stop() }
        server.completions = [#"{"titel":"A"}"#, #"{"titel":"B"}"#, #"{"a":1}"#]
        let schema = #"{"type":"object","properties":{"titel":{"type":"string"}},"required":["titel"]}"#
        let comet = try LLMClient(provider: .cometAPI, endpoint: server.endpoint, apiKey: "sk-test-neutral")
        let system = ChatPayloadMessage(role: "system", content: "Du entwirfst eine Gliederung.")
        let user = ChatPayloadMessage(role: "user", content: "Photosynthese")
        #expect(try await comet.complete(model: "qwen3.5-27b", messages: [system, user], temperature: 0, maxTokens: 10, orderedSchema: ("gliederung", schema)) == #"{"titel":"A"}"#)
        let sent = try #require(server.seenCompletions.first)
        #expect(sent["response_format"] == nil)
        let messages = sent["messages"]?.arrayValue ?? []
        #expect(messages.count == 2)
        let prompt = messages.first?["content"]?.stringValue ?? ""
        #expect(prompt.hasPrefix("Du entwirfst eine Gliederung.\n\n") && prompt.hasSuffix(schema))

        // Without a system message the note becomes one; a schema given as a dictionary goes in sorted.
        _ = try await comet.complete(model: "qwen3.5-27b", messages: [user], temperature: 0, maxTokens: 10,
                                     jsonSchema: ("x", ["type": "object", "properties": ["a": ["type": "integer"]]]))
        let second = server.seenCompletions[1]["messages"]?.arrayValue ?? []
        #expect(second.first?["role"] == "system")
        #expect(second.first?["content"]?.stringValue?.contains(#"{"properties":{"a":{"type":"integer"}},"type":"object"}"#) == true)

        // A local source keeps the constrained answer and its prompt as it was.
        let local = try LLMClient(provider: .kapitsa, endpoint: server.endpoint, apiKey: nil)
        _ = try await local.complete(model: "fake", messages: [system, user], temperature: 0, maxTokens: 10, orderedSchema: ("gliederung", schema))
        let third = server.seenCompletions[2]
        #expect(third["response_format"]?["json_schema"]?["schema"]?["required"] == ["titel"])
        #expect(third["messages"]?.arrayValue?.first?["content"]?.stringValue == "Du entwirfst eine Gliederung.")
    }
}
