import Foundation
import LLMDProtocol

/// Where the language models run.
enum LLMProvider: String, CaseIterable, Identifiable, Sendable {
    /// LM Studio: many models, loaded on request and with a chosen context length.
    case lmStudio
    /// Kapitsa: runs Qwen 3.5 on Apple silicon especially fast, but only the one model it was started with
    /// (`kapitsa serve --model …`) and with the context it was started with.
    case kapitsa
    /// CometAPI: a service on the internet (OpenAI-compatible) with the models of many makers; Qwen 3.5 27B unless
    /// another is chosen. Whatever a model reads leaves this Mac, so FinanceStudio is shut while it is the source
    /// (`FinanceFirewall`).
    case cometAPI

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lmStudio: "LM Studio"
        case .kapitsa: "Kapitsa"
        case .cometAPI: "CometAPI"
        }
    }

    var defaultEndpoint: String {
        switch self {
        case .lmStudio: "http://127.0.0.1:1234"
        case .kapitsa: "http://127.0.0.1:8000"
        case .cometAPI: "https://api.cometapi.com"
        }
    }

    /// LM Studio loads a model on request and reloads it with another context length; Kapitsa can't.
    var loadsModels: Bool { self == .lmStudio }

    /// Kapitsa switches Qwen's thinking per request (`enable_thinking`); LM Studio ignores the switch.
    var switchesThinking: Bool { self != .lmStudio }

    /// The server holds the model to a JSON schema (`response_format`). CometAPI takes the field but, with Qwen 3.5
    /// 27B, answered an outline with an endless number ("504281379654321000…", 2026-11-21); there the schema goes
    /// into the prompt.
    var constrainsToSchema: Bool { self != .cometAPI }

    /// What a model reads goes to a server outside this Mac.
    var sendsDataAway: Bool { self == .cometAPI }

    /// The key lives in a file of its own, out of Git (`CometAPIToken`), not in the settings.
    var keepsTokenInFile: Bool { self == .cometAPI }

    /// The model this source answers with until another is chosen, and the one always offered first: at CometAPI
    /// Qwen 3.5 27B (the person's decision; until 2026-12-02 it was the only one).
    var defaultModel: String? { self == .cometAPI ? "qwen3.5-27b" : nil }

    /// Qwen's thinking switch as a field of its own (`enable_thinking`, as in Alibaba's API). Only Qwen models at
    /// CometAPI get it; for other makers' models the field would go to a server that doesn't know it.
    func sendsThinkingField(for model: String) -> Bool {
        self == .cometAPI && model.lowercased().contains("qwen")
    }
}

struct LMModel: Identifiable, Hashable, Decodable, Sendable {
    let id: String
    var type: String?
    var publisher: String?
    var arch: String?
    var compatibilityType: String?
    var quantization: String?
    var state: String?
    var maxContextLength: Int?
    var loadedContextLength: Int?
    var capabilities: [String]?
    /// Set for Kapitsa and CometAPI (see `workingContextLength`).
    var contextBudget: Int?
    /// A readable name where the server gives one (CometAPI's catalog); otherwise the id is shown.
    var title: String?
    /// What it costs (CometAPI's catalog).
    var price: ModelPrice?

    /// Kapitsa holds 120K or more per conversation, but on a 16 GB Mac it reads a long prompt at only about 150 tokens
    /// per second; what the app fills in by itself stays within this, as with LM Studio.
    static let kapitsaContextBudget = 32_768

    /// CometAPI says how much context a model has only for some models in its catalog; this is assumed for the others
    /// (Qwen 3.5 holds 256K). Every token is paid for, so what the app fills in by itself stays at the budget of the
    /// local sources.
    static let cometContextLength = 131_072
    static let cometContextBudget = 32_768

    /// Servers without LM Studio's REST API don't report a state; treat their models as ready.
    var isLoaded: Bool { state == nil || state == "loaded" }
    var isChatCapable: Bool { type != "embeddings" }
    var isVision: Bool { type == "vlm" }
    var supportsTools: Bool { capabilities?.contains("tool_use") ?? false }
    /// Whether to offer tools such as the web search: LM Studio reports support per model,
    /// other servers don't say, so the app tries.
    var acceptsTools: Bool { supportsTools || state == nil }
    /// Gemma 4 only thinks when the system prompt starts with its `<|think|>` token. LM Studio doesn't pass
    /// `enable_thinking` through to the chat template, so the app sets the token itself.
    var thinksOnThinkToken: Bool {
        arch == "gemma4" || id.lowercased().contains("gemma-4") || id.lowercased().contains("gemma4")
    }
    var displayName: String { title ?? id.split(separator: "/").last.map(String.init) ?? id }
    /// What the app fills in by itself (search results, memories, document excerpts, prompt warnings): the loaded
    /// context, or the smaller budget where reading the whole of it would take minutes.
    var workingContextLength: Int? {
        guard let loadedContextLength else { return contextBudget }
        return min(loadedContextLength, contextBudget ?? loadedContextLength)
    }

    static func formatTokens(_ count: Int) -> String {
        count >= 1024 ? "\(count / 1024)K" : "\(count)"
    }
}

struct ChatPayloadMessage: Encodable, Sendable {
    let role: String
    var content: String
    /// Pictures as `data:` URLs (role "user"). With pictures, `content` is sent as a list of parts.
    var images: [String]? = nil
    /// Functions the assistant called in this turn (role "assistant").
    var toolCalls: [ToolCall]? = nil
    /// The call this message answers (role "tool").
    var toolCallID: String? = nil

    private enum CodingKeys: String, CodingKey {
        case role, content
        case toolCalls = "tool_calls"
        case toolCallID = "tool_call_id"
    }

    /// One entry of a multi-part `content`, in the OpenAI format.
    private struct Part: Encodable {
        struct ImageURL: Encodable { let url: String }
        let type: String
        var text: String? = nil
        var image_url: ImageURL? = nil
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(role, forKey: .role)
        if let images, !images.isEmpty {
            var parts = images.map { Part(type: "image_url", image_url: .init(url: $0)) }
            if !content.isEmpty { parts.append(Part(type: "text", text: content)) }
            try container.encode(parts, forKey: .content)
        } else {
            try container.encode(content, forKey: .content)
        }
        try container.encodeIfPresent(toolCalls, forKey: .toolCalls)
        try container.encodeIfPresent(toolCallID, forKey: .toolCallID)
    }
}

/// A function call the model asked for, in the OpenAI format. `arguments` is a JSON string.
struct ToolCall: Codable, Hashable, Sendable {
    struct Function: Codable, Hashable, Sendable {
        var name: String
        var arguments: String
    }
    var id: String
    var type = "function"
    var function: Function
}

/// A function the model may call, described in the OpenAI `tools` format.
struct ToolDefinition: Encodable, Sendable {
    struct Parameter: Encodable, Sendable {
        let type: String
        let description: String
    }
    struct Parameters: Encodable, Sendable {
        let type = "object"
        let properties: [String: Parameter]
        let required: [String]
    }
    /// The fixed kind above, or a whole JSON schema, as the actions have.
    enum Schema: Encodable, Sendable {
        case simple(Parameters)
        case json(JSONValue)

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .simple(let parameters): try container.encode(parameters)
            case .json(let schema): try container.encode(schema)
            }
        }
    }
    struct Function: Encodable, Sendable {
        let name: String
        let description: String
        let parameters: Schema
    }
    let type = "function"
    let function: Function

    /// Without `required`, every parameter is required.
    init(name: String, description: String, parameters: [String: Parameter], required: [String]? = nil) {
        function = Function(
            name: name,
            description: description,
            parameters: .simple(Parameters(properties: parameters, required: required ?? parameters.keys.sorted()))
        )
    }

    init(name: String, description: String, schema: JSONValue) {
        function = Function(name: name, description: description, parameters: .json(schema))
    }
}

enum StreamEvent: Sendable {
    case content(String)
    case reasoning(String)
    /// `cached`: prompt tokens the server took from its prefix cache instead of reading them again (Kapitsa reports it).
    case usage(prompt: Int?, completion: Int?, cached: Int?)
    /// The model that actually answered; LM Studio may silently fall back to a loaded one.
    case model(String)
    /// Functions the model wants to call; sent once, after the last chunk.
    case toolCalls([ToolCall])
}

enum LLMError: LocalizedError {
    case invalidEndpoint(String)
    case http(LLMProvider, Int, String?)
    case server(String)
    /// The person stopped the agent the request belonged to (start page, AgentSteps).
    case stoppedByPerson

    var errorDescription: String? {
        switch self {
        case .stoppedByPerson:
            return "Von dir gestoppt."

        case .invalidEndpoint(let value):
            return "Ungültiger Endpoint: \(value)"
        case .http(let provider, let status, let message):
            return message.map { "\(provider.label) (\(status)): \($0)" } ?? "\(provider.label) antwortet mit Status \(status)."
        case .server(let message):
            return message
        }
    }
}

/// Talks to the local model server: LM Studio's REST API for model state, Kapitsa's model list, and the
/// OpenAI-compatible endpoint both offer for streaming chat completions.
struct LLMClient: Sendable {
    let provider: LLMProvider
    let baseURL: URL
    let apiKey: String?
    /// Where every request reports itself, so it shows as an agent (see `AIActivity`). Set for the app's client; nil
    /// in tests that talk to a server directly.
    var activity: AIActivity?

    init(provider: LLMProvider, endpoint: String, apiKey: String?) throws {
        self.provider = provider
        var value = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.contains("://") { value = "http://" + value }
        while value.hasSuffix("/") { value.removeLast() }
        if value.hasSuffix("/v1") { value.removeLast(3) }
        guard let url = URL(string: value), url.host != nil else {
            throw LLMError.invalidEndpoint(endpoint)
        }
        baseURL = url
        self.apiKey = (apiKey?.isEmpty ?? true) ? nil : apiKey
    }

    var hostDescription: String {
        guard let host = baseURL.host else { return baseURL.absoluteString }
        return baseURL.port.map { "\(host):\($0)" } ?? host
    }

    /// `force` lists CometAPI's models anew instead of from the cache.
    func fetchModels(force: Bool = false) async throws -> [LMModel] {
        if provider == .kapitsa { return try await fetchKapitsaModels() }
        if provider == .cometAPI { return try await fetchCometModels(force: force) }
        do {
            return try await fetchModelList(path: "api/v0/models")
        } catch LLMError.http(_, let status, _) where status == 404 {
            // Plain OpenAI-compatible servers only offer /v1/models.
            return try await fetchModelList(path: "v1/models")
        }
    }

    /// Kapitsa's switch for Qwen's thinking; nil for LM Studio, which ignores it.
    private struct TemplateOptions: Encodable {
        let enable_thinking: Bool
    }

    private func templateOptions(thinking: Bool) -> TemplateOptions? {
        provider == .kapitsa ? TemplateOptions(enable_thinking: thinking) : nil
    }

    /// A request as JSON with sorted keys. Without sorting, `JSONEncoder` writes keys in the hash order of the process,
    /// which Swift picks anew at every launch; the tool schemas then came out differently after each start of the app,
    /// and Kapitsa, which keeps the order, read the whole chat again instead of taking it from its prefix cache.
    static func requestBody(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    /// `thinking` switches the model's thinking where the server allows it (Kapitsa); Qwen thinks there unless told not to.
    func streamChat(
        model: String,
        messages: [ChatPayloadMessage],
        temperature: Double?,
        tools: [ToolDefinition]? = nil,
        thinking: Bool = false,
        purpose: String? = nil
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        struct StreamOptions: Encodable { let include_usage = true }
        struct Body: Encodable {
            let model: String
            let messages: [ChatPayloadMessage]
            let temperature: Double?
            let tools: [ToolDefinition]?
            let chat_template_kwargs: TemplateOptions?
            /// Qwen's switch where the server takes it as a field of its own (`LLMProvider.sendsThinkingField`).
            let enable_thinking: Bool?
            let stream = true
            let stream_options = StreamOptions()
        }

        let activity = activity
        activity?.log?.addSecret(apiKey)
        let info = AIRequestInfo(purpose: purpose, model: model, provider: provider, streaming: true,
                                 messages: messages.count, characters: messages.reduce(0) { $0 + $1.content.count }, tools: tools?.count ?? 0)
        return AsyncThrowingStream { continuation in
            // Created here, the task inherits the caller's job (`AIJobHandle.current`).
            let task = Task {
                var ticket: AIRequestTicket?
                var inFlight: UUID?
                do {
                    if provider.sendsDataAway { try FinanceFirewall.checkRequest(messages: messages, tools: tools) }
                    let body = try Self.requestBody(Body(
                        model: model, messages: messages, temperature: temperature, tools: tools,
                        chat_template_kwargs: templateOptions(thinking: thinking),
                        enable_thinking: provider.sendsThinkingField(for: model) ? thinking : nil
                    ))
                    if let activity {
                        let begun = await activity.beginRequest(info, in: AIJobHandle.current)
                        ticket = begun
                        try await begun.handle.checkpoint()
                        await begun.setActive(true)
                        // An answer that streams can't be held midway: a pause takes effect at the next request.
                        inFlight = begun.handle.enter { reason in
                            if reason == .stop { continuation.finish(throwing: LLMError.stoppedByPerson) }
                        }
                    }
                    // Long idle timeout: LM Studio may load the model just-in-time before the first token.
                    let request = makeRequest("v1/chat/completions", method: "POST", body: body, timeout: 600)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)

                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 64_000 { break }
                        }
                        throw LLMError.http(provider, http.statusCode, Self.errorMessage(from: data))
                    }

                    let decoder = JSONDecoder()
                    decoder.keyDecodingStrategy = .convertFromSnakeCase
                    var reportedModel = false
                    // Tool calls arrive in pieces: the name first, then the arguments in fragments.
                    var pendingCalls: [Int: (id: String?, name: String, arguments: String)] = [:]
                    // For the activity log: why the model stopped, and pieces of the stream that could not be read.
                    var finishReason: String?
                    var unreadable = 0
                    var firstUnreadable: String?
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8),
                              let chunk = try? decoder.decode(StreamChunk.self, from: data) else {
                            unreadable += 1
                            if firstUnreadable == nil { firstUnreadable = String(payload.prefix(300)) }
                            continue
                        }

                        if let error = chunk.error { throw LLMError.server(error.message) }
                        if !reportedModel, let answering = chunk.model {
                            reportedModel = true
                            continuation.yield(.model(answering))
                        }
                        for choice in chunk.choices ?? [] {
                            if let reason = choice.finishReason { finishReason = reason }
                            if let reasoning = choice.delta?.reasoningContent ?? choice.delta?.reasoning, !reasoning.isEmpty {
                                continuation.yield(.reasoning(reasoning))
                                ticket?.received(reasoning)
                            }
                            if let content = choice.delta?.content, !content.isEmpty {
                                continuation.yield(.content(content))
                                ticket?.received(content)
                            }
                            for call in choice.delta?.toolCalls ?? [] {
                                let index = call.index ?? 0
                                var pending = pendingCalls[index] ?? (nil, "", "")
                                if let id = call.id, !id.isEmpty { pending.id = id }
                                if pending.name.isEmpty { pending.name = call.function?.name ?? "" }
                                pending.arguments += call.function?.arguments ?? ""
                                pendingCalls[index] = pending
                            }
                        }
                        if let usage = chunk.usage {
                            continuation.yield(.usage(prompt: usage.promptTokens, completion: usage.completionTokens, cached: usage.promptTokensDetails?.cachedTokens))
                        }
                    }
                    if !pendingCalls.isEmpty {
                        let calls = pendingCalls.sorted { $0.key < $1.key }.map { index, call in
                            ToolCall(id: call.id ?? "call_\(index)", function: .init(name: call.name, arguments: call.arguments))
                        }
                        continuation.yield(.toolCalls(calls))
                    }
                    if let log = activity?.log {
                        let context = ActivityLog.Context(agent: ticket?.agent, job: ticket?.jobID)
                        if let finishReason, !["stop", "tool_calls", "function_call"].contains(finishReason) {
                            log.warning("anfrage", "Antwort endete mit finish_reason „\(finishReason)“" + (finishReason == "length" ? ": abgeschnitten, Kontext oder Tokenlimit voll" : ""), context, details: [info.logLine])
                        } else if finishReason == nil {
                            log.warning("anfrage", "Antwort endete ohne finish_reason: der Server hat den Stream womöglich vorzeitig beendet", context, details: [info.logLine])
                        }
                        if unreadable > 0 {
                            log.warning("anfrage", "\(unreadable) Teile des Streams waren nicht lesbar und wurden übergangen", context, details: [info.logLine, "Erster: " + (firstUnreadable ?? "")])
                        }
                    }
                    continuation.finish()
                    if let inFlight { ticket?.handle.leave(inFlight) }
                    await ticket?.end(nil)
                } catch {
                    let stopped = ticket?.handle.isStopped == true
                    continuation.finish(throwing: stopped ? LLMError.stoppedByPerson : error)
                    if let inFlight { ticket?.handle.leave(inFlight) }
                    await ticket?.end(stopped ? LLMError.stoppedByPerson : error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Single, non-streamed completion, without thinking where the server can switch it off. With `jsonSchema`,
    /// the server constrains the answer to that schema.
    func complete(
        model: String,
        messages: [ChatPayloadMessage],
        temperature: Double,
        maxTokens: Int,
        jsonSchema: (name: String, schema: [String: Any])? = nil,
        orderedSchema: (name: String, json: String)? = nil,
        purpose: String? = nil
    ) async throws -> String {
        if provider.sendsDataAway { try FinanceFirewall.checkRequest(messages: messages, tools: nil) }
        // Where the server can't hold the model to a schema, the schema goes into the prompt instead.
        let promptSchema = provider.constrainsToSchema ? nil : orderedSchema?.json ?? jsonSchema.flatMap { schema in
            (try? JSONSerialization.data(withJSONObject: schema.schema, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) }
        }
        let messages = promptSchema.map { Self.addingSchemaNote($0, to: messages) } ?? messages
        var body: [String: Any] = [
            "model": model,
            // Encoded like a streamed request, so pictures go along as image parts (describing a document's figures).
            "messages": try messages.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) },
            "temperature": temperature,
            "max_tokens": maxTokens,
            "stream": false,
        ]
        if provider == .kapitsa { body["chat_template_kwargs"] = ["enable_thinking": false] }
        if provider.sendsThinkingField(for: model) { body["enable_thinking"] = false }
        // A schema given as JSON text keeps the order of its properties, which the model then writes in.
        let placeholder = "__ordered_schema__"
        if provider.constrainsToSchema, let schema = jsonSchema.map({ ($0.name, $0.schema as Any) }) ?? orderedSchema.map({ ($0.name, placeholder as Any) }) {
            body["response_format"] = [
                "type": "json_schema",
                "json_schema": ["name": schema.0, "strict": true, "schema": schema.1],
            ]
        }
        // Sorted for the same reason as `requestBody`; the ordered schema goes in afterwards and keeps its order.
        var requestBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        if provider.constrainsToSchema, jsonSchema == nil, let orderedSchema, let text = String(data: requestBody, encoding: .utf8) {
            requestBody = Data(text.replacingOccurrences(of: "\"\(placeholder)\"", with: orderedSchema.json).utf8)
        }
        let request = makeRequest("v1/chat/completions", method: "POST", body: requestBody, timeout: 300)
        let provider = provider
        activity?.log?.addSecret(apiKey)
        let info = AIRequestInfo(purpose: purpose, model: model, provider: provider, streaming: false,
                                 messages: messages.count, characters: messages.reduce(0) { $0 + $1.content.count })
        return try await AIRequestRunner.perform(activity, info) {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw LLMError.http(provider, http.statusCode, Self.errorMessage(from: data))
            }
            return try Self.completionContent(from: data, provider: provider, maxTokens: maxTokens)
        }
    }

    /// The schema as an instruction at the end of the first system message (or as one of its own): the model then
    /// writes the JSON by itself, and `ContentAnalysisBuilder.jsonObject` and its kin take it out of the answer.
    static func addingSchemaNote(_ schema: String, to messages: [ChatPayloadMessage]) -> [ChatPayloadMessage] {
        let note = "Antworte ausschließlich mit einem einzigen JSON-Objekt nach diesem JSON-Schema, mit genau diesen Schlüsseln in dieser Reihenfolge, ohne Markdown-Codeblock und ohne Text davor oder danach:\n\(schema)"
        var messages = messages
        if let index = messages.firstIndex(where: { $0.role == "system" }) {
            messages[index].content += "\n\n" + note
        } else {
            messages.insert(ChatPayloadMessage(role: "system", content: note), at: 0)
        }
        return messages
    }

    /// The answer of a single completion. Says plainly what went wrong instead of Foundation's "not the correct
    /// format": a cut-off answer, one that only thought, or a body that isn't the expected JSON (some servers stream
    /// although asked not to; that is put together here).
    static func completionContent(from data: Data, provider: LLMProvider, maxTokens: Int) throws -> String {
        struct Completion: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String?
                    let reasoningContent: String?
                    let reasoning: String?
                }
                let message: Message
                let finishReason: String?
            }
            let choices: [Choice]
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        var content = ""
        var reasoning = ""
        var finish: String?
        if let completion = try? decoder.decode(Completion.self, from: data), let choice = completion.choices.first {
            content = choice.message.content ?? ""
            reasoning = choice.message.reasoningContent ?? choice.message.reasoning ?? ""
            finish = choice.finishReason
        } else {
            let text = String(decoding: data, as: UTF8.self)
            let lines = text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("data:") }
            guard !lines.isEmpty else {
                let excerpt = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
                throw LLMError.server("\(provider.label) hat keine lesbare Antwort geschickt" + (excerpt.isEmpty ? "." : ": „\(excerpt)“"))
            }
            for line in lines {
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                guard payload != "[DONE]", let chunk = try? decoder.decode(StreamChunk.self, from: Data(payload.utf8)) else { continue }
                if let error = chunk.error { throw LLMError.server(error.message) }
                for choice in chunk.choices ?? [] {
                    content += choice.delta?.content ?? ""
                    reasoning += choice.delta?.reasoningContent ?? choice.delta?.reasoning ?? ""
                    finish = choice.finishReason ?? finish
                }
            }
        }
        // Thinking written into the answer itself (`<think>…</think>`) isn't part of it.
        content = ThinkingSplitter.split(content).content
        if finish == "length" {
            throw LLMError.server("Die Antwort von \(provider.label) wurde nach \(maxTokens) Tokens abgeschnitten" + (content.isEmpty && !reasoning.isEmpty ? ", noch während das Modell nachdachte." : "."))
        }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LLMError.server(reasoning.isEmpty
                ? "\(provider.label) hat eine leere Antwort geliefert."
                : "\(provider.label) hat nur nachgedacht und keine Antwort geschrieben.")
        }
        return content
    }

    // MARK: - Loading with a context length

    /// A loaded copy of a model, as LM Studio's REST API reports it.
    struct LoadedInstance: Sendable {
        let id: String
        let contextLength: Int?
        let flashAttention: Bool?
    }

    /// The loaded instances of a model (usually one).
    func loadedInstances(of model: String) async throws -> [LoadedInstance] {
        struct Reply: Decodable {
            struct Model: Decodable {
                struct Instance: Decodable {
                    struct Config: Decodable {
                        let contextLength: Int?
                        let flashAttention: Bool?
                    }
                    let id: String
                    let config: Config?
                }
                let key: String
                let loadedInstances: [Instance]?
            }
            let models: [Model]
        }
        let (data, response) = try await URLSession.shared.data(for: makeRequest("api/v1/models", timeout: 5))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LLMError.http(provider, http.statusCode, Self.errorMessage(from: data))
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let instances = try decoder.decode(Reply.self, from: data).models.first { $0.key == model }?.loadedInstances ?? []
        return instances.map { LoadedInstance(id: $0.id, contextLength: $0.config?.contextLength, flashAttention: $0.config?.flashAttention) }
    }

    func unload(instanceID: String) async throws {
        try await post("api/v1/models/unload", ["instance_id": instanceID], timeout: 30)
    }

    /// Loads a model with this context length; LM Studio's other settings for the model stay as they are.
    func load(model: String, contextLength: Int, flashAttention: Bool?) async throws {
        var body: [String: Any] = ["model": model, "context_length": contextLength]
        if let flashAttention { body["flash_attention"] = flashAttention }
        try await post("api/v1/models/load", body, timeout: 300)
    }

    private func post(_ path: String, _ body: [String: Any], timeout: TimeInterval) async throws {
        let request = makeRequest(path, method: "POST", body: try JSONSerialization.data(withJSONObject: body), timeout: timeout)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LLMError.http(provider, http.statusCode, Self.errorMessage(from: data))
        }
    }

    // MARK: - Kapitsa

    /// Kapitsa lists its whole catalog; only the active model answers (requests naming another one are ignored unless the
    /// server runs with `--allow-switch`, and then it may download gigabytes), so the others are left out.
    private func fetchKapitsaModels() async throws -> [LMModel] {
        struct Entry: Decodable {
            let id: String
            let displayName: String?
            let contextLength: Int?
            let active: Bool?
            let quant: String?
        }
        struct ListResponse: Decodable { let data: [Entry] }
        let (data, response) = try await URLSession.shared.data(for: makeRequest("v1/models", timeout: 5))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LLMError.http(provider, http.statusCode, Self.errorMessage(from: data))
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ListResponse.self, from: data).data.filter { $0.active == true }.map { entry in
            // "qwen3.5-9b:4bit" names the precision after the colon; the long description ("MLX affine 4-bit, group 64")
            // is the fallback.
            let variant = entry.displayName?.split(separator: ":").dropFirst().first.map(String.init)
            let lowercased = entry.id.lowercased()
            return LMModel(
                id: entry.id,
                // Kapitsa's Qwen 3.5 models read pictures (its log says "images on"); the text-only Nemotrons don't.
                type: lowercased.contains("qwen") || lowercased.contains("-vl") ? "vlm" : "llm",
                compatibilityType: "mlx",
                quantization: variant ?? entry.quant,
                state: "loaded",
                maxContextLength: entry.contextLength,
                loadedContextLength: entry.contextLength,
                capabilities: ["tool_use"],
                contextBudget: LMModel.kapitsaContextBudget
            )
        }
    }

    // MARK: - CometAPI

    /// The chat models of CometAPI (`CometCatalog`), from the cache unless `force`. The list also tells whether the
    /// key is valid; the catalog only adds names and prices, and without it the models are still offered.
    private func fetchCometModels(force: Bool) async throws -> [LMModel] {
        guard let apiKey else {
            throw LLMError.server("Kein CometAPI-Schlüssel. Trage ihn in den Einstellungen unter „Sprachmodelle“ ein.")
        }
        // The key only as a hash in memory, never as text in the cache.
        let cacheKey = "\(baseURL.absoluteString)|\(apiKey.hashValue)"
        return try await CometModelCache.shared.models(for: cacheKey, force: force) {
            struct ListResponse: Decodable { let data: [Lossy<CometCatalog.ListedModel>] }
            async let catalog = fetchCometCatalog()
            let (data, response) = try await URLSession.shared.data(for: makeRequest("v1/models", timeout: 15))
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw LLMError.http(provider, http.statusCode, Self.errorMessage(from: data))
            }
            let listed = (try? JSONDecoder().decode(ListResponse.self, from: data).data.compactMap(\.value)) ?? []
            return CometCatalog.models(listed: listed, catalog: await catalog)
        }
    }

    /// The public catalog, without the key (it needs none, and so the key goes nowhere it isn't needed). Empty if it
    /// can't be had.
    private func fetchCometCatalog() async -> [CometCatalog.Entry] {
        struct Reply: Decodable { let data: [Lossy<CometCatalog.Entry>] }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/models"))
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return [] }
        return reply.data.compactMap(\.value)
    }

    // MARK: - Private

    private func fetchModelList(path: String) async throws -> [LMModel] {
        struct ListResponse: Decodable { let data: [LMModel] }
        let (data, response) = try await URLSession.shared.data(for: makeRequest(path, timeout: 5))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LLMError.http(provider, http.statusCode, Self.errorMessage(from: data))
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ListResponse.self, from: data).data
    }

    private func makeRequest(_ path: String, method: String = "GET", body: Data? = nil, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let apiKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static func errorMessage(from data: Data) -> String? {
        struct Envelope: Decodable { let error: FlexibleError }
        if let envelope = try? JSONDecoder().decode(Envelope.self, from: data) {
            return envelope.error.message
        }
        let text = String(decoding: data.prefix(400), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

private struct StreamChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let content: String?
            let reasoningContent: String?
            let reasoning: String?
            let toolCalls: [ToolCallDelta]?
        }
        struct ToolCallDelta: Decodable {
            struct Function: Decodable {
                let name: String?
                let arguments: String?
            }
            let index: Int?
            let id: String?
            let function: Function?
        }
        let delta: Delta?
        let finishReason: String?
    }
    struct Usage: Decodable {
        struct PromptDetails: Decodable { let cachedTokens: Int? }
        let promptTokens: Int?
        let completionTokens: Int?
        let promptTokensDetails: PromptDetails?
    }
    let model: String?
    let choices: [Choice]?
    let usage: Usage?
    let error: FlexibleError?
}

/// Servers report errors either as a plain string or as `{ "message": … }`.
private struct FlexibleError: Decodable {
    let message: String

    private enum CodingKeys: String, CodingKey { case message }

    init(from decoder: Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            message = text
        } else {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            message = (try? container.decode(String.self, forKey: .message)) ?? "Unbekannter Fehler"
        }
    }
}
