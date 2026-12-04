import Testing
import Foundation
import LLMDProtocol
@testable import LLMDesigner

/// CometAPI's key stays out of Git, and while CometAPI is the source nothing of FinanceStudio reaches a model: every
/// door is tested on its own (registry, tool list, chat, client, files), with a scripted server instead of CometAPI.
@Suite("CometAPI: Schlüssel")
struct CometAPITokenTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CometToken-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func keyGoesToItsOwnFileOnlyTheUserCanRead() throws {
        let library = try folder()
        defer { try? FileManager.default.removeItem(at: library) }
        try CometAPIToken.write("  sk-test-123 \n", in: library)
        #expect(CometAPIToken.read(in: library) == "sk-test-123")
        let attributes = try FileManager.default.attributesOfItem(atPath: CometAPIToken.url(in: library).path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        try CometAPIToken.write("", in: library)
        #expect(!FileManager.default.fileExists(atPath: CometAPIToken.url(in: library).path))
        #expect(CometAPIToken.read(in: library).isEmpty)
    }

    @Test func gitIgnoresTheKeyInNewAndOlderLibraries() throws {
        #expect(GitSetup.ignoreFileContent.contains("\n/cometapi.token\n"))
        let library = try folder()
        defer { try? FileManager.default.removeItem(at: library) }
        // A library with Git from before CometAPI.
        try "/Einstellungen.plist".write(to: library.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try CometAPIToken.write("sk-test-456", in: library)
        try CometAPIToken.write("sk-test-789", in: library)
        let ignore = try String(contentsOf: library.appendingPathComponent(".gitignore"), encoding: .utf8)
        #expect(ignore.components(separatedBy: "\n").filter { $0 == "/cometapi.token" }.count == 1)
        #expect(ignore.hasPrefix("/Einstellungen.plist\n"))
    }

    /// A catalog as CometAPI's `/api/models` sends it, with made-up models; the context comes in several spellings.
    private func catalog() throws -> [CometCatalog.Entry] {
        let json = #"""
        {"success": true, "data": [
          {"id": "beispiel-chat-pro", "name": "Beispiel Chat Pro", "provider": "OpenAI", "provider_sort": 111, "model_sort": 20,
           "model_type": "text", "features": ["text-to-text", "image-to-text"], "context_length": "200K",
           "pricing": {"currency": "USD / M Tokens", "input": 0.3, "output": 1.2, "per_request": null, "ratio": 0.8},
           "matched_models": {"beispiel-chat-pro-0901": {"input": 0.25, "output": 1.0, "per_request": null}}},
          {"id": "beispiel-klein", "name": "Beispiel Klein", "provider": "OpenAI", "provider_sort": 111, "model_sort": 10,
           "model_type": "text", "features": ["text-to-text"], "context_length": "1,050,000",
           "pricing": {"input": 0.075, "output": 0.3}, "matched_models": null},
          {"id": "anderer-text", "name": "Anderer Text", "provider": "Aliyun", "provider_sort": 94, "model_sort": 5,
           "model_type": "", "features": [], "context_length": null, "pricing": {"input": null, "output": null, "billing_mode": "tiered_expr"}},
          {"id": "beispiel-bild", "name": "Beispiel Bild", "provider": "OpenAI", "provider_sort": 111, "model_type": "image",
           "features": ["text-to-image"], "pricing": {"per_request": 0.04}},
          {"id": "beispiel-stimme", "provider": "OpenAI", "model_type": "", "features": ["text-to-speech"], "pricing": {}},
          {"id": "angekuendigt", "name": "", "provider": "OpenAI", "model_type": "text", "upcoming": true,
           "pricing": {"input": 75, "output": 75}},
          {"kaputt": true}
        ]}
        """#
        struct Reply: Decodable { let data: [Lossy<CometCatalog.Entry>] }
        return try JSONDecoder().decode(Reply.self, from: Data(json.utf8)).data.compactMap(\.value)
    }

    @Test func chatModelsComeWithTheDefaultFirst() throws {
        let entries = try catalog()
        #expect(entries.count == 6, "der kaputte Eintrag fällt weg, nicht der ganze Katalog")
        // Announced models have a placeholder instead of a price; an empty name is none.
        let announced = try #require(entries.first { $0.id == "angekuendigt" })
        #expect(announced.price == nil && announced.name == nil)
        let listed = ["beispiel-bild", "beispiel-klein", "qwen3.5-27b", "beispiel-chat-pro-0901", "anderer-text",
                      "beispiel-stimme", "text-embedding-neu", "unbekannt-9b", "beispiel-chat-pro", "beispiel-klein"]
            .map { CometCatalog.ListedModel(id: $0) }
        let models = CometCatalog.models(listed: listed, catalog: entries)
        #expect(models.map(\.id) == ["qwen3.5-27b", "beispiel-chat-pro", "beispiel-chat-pro-0901", "beispiel-klein",
                                     "anderer-text", "unbekannt-9b"])
        #expect(models.allSatisfy { $0.isLoaded && $0.acceptsTools && $0.workingContextLength == LMModel.cometContextBudget })

        let standard = try #require(models.first)
        #expect(standard.displayName == "Qwen 3.5 27B" && standard.isVision && standard.maxContextLength == LMModel.cometContextLength)
        let pro = try #require(models.first { $0.id == "beispiel-chat-pro" })
        #expect(pro.displayName == "Beispiel Chat Pro" && pro.publisher == "OpenAI" && pro.isVision)
        #expect(pro.maxContextLength == 200 * 1024 && pro.price?.label == "$0.30 / $1.20")
        // A version of an entry has its own price but not the entry's name.
        let version = try #require(models.first { $0.id == "beispiel-chat-pro-0901" })
        #expect(version.displayName == "beispiel-chat-pro-0901" && version.price?.label == "$0.25 / $1")
        let small = try #require(models.first { $0.id == "beispiel-klein" })
        #expect(!small.isVision && small.maxContextLength == 1_050_000 && small.price?.label == "$0.075 / $0.30")
        let other = try #require(models.first { $0.id == "anderer-text" })
        #expect(other.publisher == "Qwen" && other.price?.label == nil)
        #expect(models.last?.publisher == CometCatalog.otherProviders)
    }

    @Test func theDefaultIsAlwaysOffered() {
        // Neither an empty nor an unreadable list nor a missing catalog takes it away.
        #expect(CometCatalog.models(listed: [], catalog: []).map(\.id) == ["qwen3.5-27b"])
        let listed = ["gpt-neu", "claude-neu", "qwen-image-neu"].map { CometCatalog.ListedModel(id: $0) }
        let models = CometCatalog.models(listed: listed, catalog: [])
        #expect(models.map(\.id) == ["qwen3.5-27b", "claude-neu", "gpt-neu"])
        #expect(models.map(\.publisher) == ["Qwen", "Anthropic", "OpenAI"])
        // The server's hint about endpoints, where there is one, keeps out what doesn't answer in a chat.
        let hinted = [CometCatalog.ListedModel(id: "ohne-chat", supportedEndpointTypes: ["openai-response"]),
                      CometCatalog.ListedModel(id: "mit-chat", supportedEndpointTypes: ["openai", "anthropic"])]
        #expect(CometCatalog.models(listed: hinted, catalog: []).map(\.id) == ["qwen3.5-27b", "mit-chat"])
    }

    @Test func contextAndPricesAreReadAsTheCatalogWritesThem() {
        #expect(CometCatalog.parseContext("1048576") == 1_048_576)
        #expect(CometCatalog.parseContext("1,000k tokens") == 1_024_000)
        #expect(CometCatalog.parseContext("1.0M") == 1_048_576)
        #expect(CometCatalog.parseContext("unbekannt") == nil)
        #expect(ModelPrice(input: 75, output: 300).label == "$75 / $300")
        #expect(ModelPrice(input: 1.4, output: 4.409999999999999).label == "$1.40 / $4.41")
        #expect(ModelPrice(perRequest: 0.04).label == "$0.04 je Anfrage")
        #expect(ModelPrice(input: 0.05, output: 0.4).label == "$0.05 / $0.40")
        #expect(ModelPrice().label == nil)
    }

    /// CometAPI is asked for the model a chat, run or caller names; Qwen's thinking switch only goes to Qwen.
    @Test func requestsGoToTheChosenModel() async throws {
        let server = try FakeLLMServer(script: [.text("Hallo."), .text("Hallo.")])
        defer { server.stop() }
        server.completions = ["Ja.", "Ja."]
        let client = try LLMClient(provider: .cometAPI, endpoint: server.endpoint, apiKey: "sk-test-neutral")
        let question = [ChatPayloadMessage(role: "user", content: "Hallo")]
        for try await _ in client.streamChat(model: "qwen3.5-27b", messages: question, temperature: nil, thinking: true) {}
        for try await _ in client.streamChat(model: "beispiel-chat-pro", messages: question, temperature: nil) {}
        _ = try await client.complete(model: "qwen4-max", messages: question, temperature: 0, maxTokens: 10)
        _ = try await client.complete(model: "beispiel-klein", messages: question, temperature: 0, maxTokens: 10)
        #expect(server.requests.map { $0["model"] } == ["qwen3.5-27b", "beispiel-chat-pro"])
        #expect(server.requests.first?["enable_thinking"] == true)
        #expect(server.requests.last?["enable_thinking"] == nil)
        #expect(server.seenCompletions.map { $0["model"] } == ["qwen4-max", "beispiel-klein"])
        #expect(server.seenCompletions.first?["enable_thinking"] == false)
        #expect(server.seenCompletions.last?["enable_thinking"] == nil)
    }
}

@Suite("Finanzsperre: Pfade")
struct FinanceFirewallPathTests {
    let library = URL(fileURLWithPath: "/tmp/Beispiel.llmdlibrary")

    @Test func pathsIntoOrAboveTheFinanceFolderAreCaught() {
        #expect(FinanceFirewall.pathReachesFinance("/tmp/Beispiel.llmdlibrary/Finanzen/finanzen.json", library: library))
        #expect(FinanceFirewall.pathReachesFinance("/tmp/Beispiel.llmdlibrary/Finanzen", library: library))
        #expect(FinanceFirewall.pathReachesFinance("/tmp/Beispiel.llmdlibrary/Notizen/../Finanzen/Buchungen/2026-11.json", library: library))
        #expect(FinanceFirewall.pathReachesFinance("file:///tmp/Beispiel.llmdlibrary/Finanzen/Buchungen", library: library))
        // Folders that hold it would take it along.
        #expect(FinanceFirewall.pathReachesFinance("/tmp/Beispiel.llmdlibrary", library: library))
        #expect(FinanceFirewall.pathReachesFinance("/", library: library))
        #expect(!FinanceFirewall.pathReachesFinance("/tmp/Beispiel.llmdlibrary/Notizen/a.json", library: library))
        #expect(!FinanceFirewall.pathReachesFinance("/tmp/Finanzen/a.csv", library: library))
        #expect(!FinanceFirewall.pathReachesFinance("Finanzen", library: library), "kein Pfad, nur ein Wort")
        let nested: JSONValue = ["chat": "x", "files": ["/tmp/a.png", "/tmp/Beispiel.llmdlibrary/Finanzen/finanzen.json"]]
        #expect(FinanceFirewall.financePath(in: nested, library: library) == "/tmp/Beispiel.llmdlibrary/Finanzen/finanzen.json")
    }

    @Test func plansWithFinanceStepsAreRecognised() {
        let action = AgentStepDefinition(kind: .action, title: "Stand", action: "finance.overview")
        let tool = AgentStepDefinition(kind: .agent, title: "Lesen", instruction: "Lies", tools: ["finance.core"])
        let other = AgentStepDefinition(kind: .agent, title: "Schreiben", instruction: "Schreib", tools: ["writer.core"])
        #expect(FinanceFirewall.touchesFinance([other, action]))
        #expect(FinanceFirewall.touchesFinance([tool]))
        #expect(!FinanceFirewall.touchesFinance([other]))
    }
}

extension ActionSuites {
@MainActor
@Suite("Finanzsperre mit CometAPI", .serialized)
struct CometAPIFinanceTests {
    let h = ActionHarness()

    /// CometAPI as the source, pointed at a scripted server; afterwards everything as before.
    private func withComet(_ script: [FakeLLMServer.Turn] = [], _ body: (FakeLLMServer) async throws -> Void) async throws {
        let app = h.app
        let server = try FakeLLMServer(script: script)
        server.modelID = "qwen3.5-27b"
        let oldProvider = app.provider
        app.actionRegistryOverride = h.registry
        h.registry.approval.presenter = { _ in true }
        app.provider = .cometAPI
        let oldEndpoint = app.endpoint
        app.endpoint = server.endpoint
        app.apiKey = "sk-test-neutral"
        await app.refreshModels()
        defer {
            app.apiKey = ""
            app.endpoint = oldEndpoint
            app.provider = oldProvider
            app.actionRegistryOverride = nil
            server.stop()
        }
        try await body(server)
    }

    /// A chat that read FinanceStudio earlier, with a local source.
    private func financeChat(groups: [String] = []) -> Chat {
        var chat = Chat(title: "Finanzen \(UUID().uuidString)", modelId: "qwen3.5-27b")
        chat.actionGroups = groups
        var answer = ChatMessage(role: .assistant, content: "Der Kontostand ist da.", model: "lokal")
        var step = ToolStep(kind: .action, argument: "finance.overview")
        step.status = .done
        answer.toolSteps = [step]
        chat.messages = [ChatMessage(role: .user, content: "Wie ist mein Kontostand?"), answer]
        h.app.addChatFromAction(chat)
        return chat
    }

    private func plainChat(groups: [String]) -> Chat {
        var chat = Chat(title: "Ohne Finanzen \(UUID().uuidString)", modelId: "qwen3.5-27b")
        chat.actionGroups = groups
        h.app.addChatFromAction(chat)
        return chat
    }

    private func turn(_ chat: Chat, _ text: String) async throws {
        h.app.ask(text, images: [], in: chat.id, model: "qwen3.5-27b")
        let end = Date().addingTimeInterval(20)
        while h.app.isGenerating(chat.id), Date() < end { try await Task.sleep(for: .milliseconds(30)) }
        #expect(!h.app.isGenerating(chat.id))
    }

    @Test func theKeyNeverLandsInTheSettings() async throws {
        // A chosen model CometAPI no longer offers gives way to the default.
        h.app.settings.set("qwen3.5-35b-a3b", forKey: "cometAPIPreferredModel")
        try await withComet { _ in
            #expect(CometAPIToken.read(in: AppLibrary.current.url) == "sk-test-neutral")
            #expect(h.app.settings.string(forKey: "cometAPIApiKey") == nil)
            #expect(h.app.currentModelId == "qwen3.5-27b")
            let connection = try await h.call("connection.get", channel: .cli)
            #expect(connection["hasKey"] == true)
            #expect(!connection.jsonLine().contains("sk-test"))
        }
        #expect(!FileManager.default.fileExists(atPath: CometAPIToken.url(in: AppLibrary.current.url).path))
    }

    @Test func financeActionsAreShutForTheModelWhatever() async throws {
        try await withComet { _ in
            for channel in [ActionChannel.chat, .agent] {
                for id in ["finance.overview", "finance.transaction.list", "finance.plan.read", "finance.studio.open"] {
                    #expect(await h.errorCode(id, channel: channel) == RPCError.deniedCode, "\(id) über \(channel.label)")
                }
            }
            // Even a chat set to do everything without asking.
            let run = h.registry.runState(id: "frei-\(UUID().uuidString)", channel: .chat)
            run.approval = .allowAll
            #expect(await h.errorCode("finance.overview", channel: .chat, run: run.id) == RPCError.deniedCode)
            // The person at the app's controls still uses the studio.
            _ = try await h.call("finance.overview", channel: .ui)
            let refusal = h.registry.log.entries.last { $0.action == "finance.overview" && $0.channel == .chat }
            #expect(refusal?.error?.contains("CometAPI") == true)
        }
        // With a local source the rules are the old ones again.
        _ = try await h.call("finance.overview", channel: .chat)
    }

    @Test func aRunWhoseModelIsRemoteStaysShutAfterASwitch() async throws {
        let run = h.registry.runState(id: "fern-\(UUID().uuidString)", channel: .chat)
        run.modelIsRemote = true
        #expect(h.app.provider != .cometAPI)
        #expect(await h.errorCode("finance.overview", channel: .chat, run: run.id) == RPCError.deniedCode)
    }

    @Test func otherChatsWithFinanceResultsAndFinanceFilesAreShut() async throws {
        let finance = financeChat()
        let plain = plainChat(groups: [])
        try await withComet { _ in
            #expect(await h.errorCode("chat.read", ["chat": .string(finance.id.uuidString)], channel: .chat) == RPCError.deniedCode)
            _ = try await h.call("chat.read", ["chat": .string(plain.id.uuidString)], channel: .chat)
            let file = FinanceFirewall.financeFolder(in: AppLibrary.current.url).appendingPathComponent("finanzen.json").path
            #expect(await h.errorCode("chat.image.attach", ["chat": .string(plain.id.uuidString), "files": [.string(file)]], channel: .chat) == RPCError.deniedCode)
            #expect(await h.errorCode("chat.image.attach", ["chat": .string(plain.id.uuidString), "files": [.string(AppLibrary.current.url.path)]], channel: .agent) == RPCError.deniedCode)
        }
    }

    @Test func financeToolsAreNotEvenOffered() async throws {
        let chat = plainChat(groups: ["finance.core", "notes.core"])
        let all = try #require(ChatActionTools(registry: h.registry, chat: chat))
        #expect(all.actions.contains { $0.id == "finance.overview" })
        let shut = try #require(ChatActionTools(registry: h.registry, chat: chat, excludingFinance: true))
        #expect(!shut.actions.contains { FinanceFirewall.isFinanceAction($0.id) })
        #expect(shut.actions.contains { $0.id == "notes.note.list" })
    }

    @Test func aChatWithFinanceResultsDoesNotGoToCometAPI() async throws {
        let chat = financeChat(groups: ["finance.core"])
        try await withComet([.text("Das sollte nie ankommen.")]) { server in
            try await turn(chat, "Und wie viel ist das im Monat?")
            #expect(server.requests.isEmpty, "nichts ging hinaus")
            let last = try #require(h.app.chat(chat.id)?.messages.last)
            #expect(last.error == FinanceFirewall.chatReason)
        }
    }

    @Test func aFreshChatAsksCometAPIWithoutFinanceTools() async throws {
        let chat = plainChat(groups: ["finance.core", "notes.core"])
        try await withComet([.tools([("finance_overview", "{}")]), .text("Geht nicht.")]) { server in
            try await turn(chat, "Wie ist mein Kontostand?")
            let first = try #require(server.requests.first)
            let tools = first["tools"]?.arrayValue?.compactMap { $0["function"]?["name"]?.stringValue } ?? []
            #expect(!tools.isEmpty && !tools.contains { FinanceFirewall.isFinanceTool($0) })
            #expect(first["enable_thinking"] == false)
            // The model asked for it anyway: nothing ran, and the chat stays free of finance results.
            let steps = h.app.chat(chat.id)?.messages.flatMap { $0.toolSteps ?? [] } ?? []
            #expect(!steps.contains { $0.status == .done && FinanceFirewall.isFinanceAction($0.argument) })
            #expect(!JSONValue.array(server.requests).jsonLine().contains("\"balance\""))
        }
    }

    @Test func theClientRefusesFinanceCallsOnItsOwn() async throws {
        let server = try FakeLLMServer(script: [.text("Nein.")])
        defer { server.stop() }
        let client = try LLMClient(provider: .cometAPI, endpoint: server.endpoint, apiKey: "sk-test-neutral")
        let tool = ToolDefinition(name: "finance_overview", description: "Stand", parameters: [:])
        var failed = false
        do {
            for try await _ in client.streamChat(model: "qwen3.5-27b", messages: [ChatPayloadMessage(role: "user", content: "Hallo")], temperature: nil, tools: [tool]) {}
        } catch {
            failed = error.localizedDescription == FinanceFirewall.reason
        }
        #expect(failed)
        var call = ChatPayloadMessage(role: "assistant", content: "")
        call.toolCalls = [ToolCall(id: "1", function: .init(name: "finance_transaction_list", arguments: "{}"))]
        await #expect(throws: LLMError.self) {
            _ = try await client.complete(model: "qwen3.5-27b", messages: [call], temperature: 0, maxTokens: 10)
        }
        #expect(server.requests.isEmpty && server.seenCompletions.isEmpty)
        // A local source isn't touched by this.
        let local = try LLMClient(provider: .lmStudio, endpoint: server.endpoint, apiKey: nil)
        _ = try await local.complete(model: "fake", messages: [call], temperature: 0, maxTokens: 10)
        #expect(server.seenCompletions.count == 1)
    }

    @Test func chatsWithFinanceResultsStayOutOfTheMemory() async throws {
        var chat = financeChat()
        chat.memory = .on
        chat.personaID = UUID()
        #expect(h.app.thalamusJob(for: chat, model: "qwen3.5-27b") == nil)
        #expect(h.app.financeChatIDs.contains(chat.id))
    }

    @Test func noScreenPictureOfTheOpenStudio() async throws {
        try await withComet { _ in
            h.app.miniChat.isOpen = true
            h.app.financeStudioOpen = true
            defer {
                h.app.financeStudioOpen = false
                h.app.miniChat.isOpen = false
                h.app.miniChat.notice = nil
            }
            h.app.glanceAtScreen()
            #expect(h.app.miniChat.notice == .text(FinanceFirewall.glanceReason))
            #expect(!h.app.miniChat.isGlancing)
        }
    }
}
}
