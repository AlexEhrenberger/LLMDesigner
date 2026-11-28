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

    @Test func onlyQwen35_27BIsOffered() throws {
        let models = try LLMClient.cometModels(from: ["gpt-4.1", "qwen3.7-plus", "qwen3.5-35b-a3b", "qwen3.5-27b"])
        #expect(models.map(\.id) == ["qwen3.5-27b"])
        #expect(models.allSatisfy { $0.isVision && $0.isLoaded && $0.acceptsTools && $0.workingContextLength == LMModel.cometContextBudget })
        // A list that can't be read still lets the chat try; one without the model says it is gone.
        #expect(try LLMClient.cometModels(from: []).map(\.id) == ["qwen3.5-27b"])
        #expect(throws: LLMError.self) { try LLMClient.cometModels(from: ["qwen3.5-35b-a3b"]) }
    }

    /// Whatever model a chat, run or caller names, CometAPI is asked for Qwen 3.5 27B.
    @Test func everyRequestGoesToQwen35_27B() async throws {
        let server = try FakeLLMServer(script: [.text("Hallo.")])
        defer { server.stop() }
        server.completions = ["Ja."]
        let client = try LLMClient(provider: .cometAPI, endpoint: server.endpoint, apiKey: "sk-test-neutral")
        let question = [ChatPayloadMessage(role: "user", content: "Hallo")]
        for try await _ in client.streamChat(model: "qwen3.5-35b-a3b", messages: question, temperature: nil) {}
        _ = try await client.complete(model: "qwen4-max", messages: question, temperature: 0, maxTokens: 10)
        #expect(server.requests.first?["model"] == "qwen3.5-27b")
        #expect(server.seenCompletions.first?["model"] == "qwen3.5-27b")
        // Local sources answer with the model they are asked for.
        let local = try LLMClient(provider: .lmStudio, endpoint: server.endpoint, apiKey: nil)
        _ = try await local.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10)
        #expect(server.seenCompletions.last?["model"] == "fake")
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
        // A model chosen before CometAPI was fixed doesn't count.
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
