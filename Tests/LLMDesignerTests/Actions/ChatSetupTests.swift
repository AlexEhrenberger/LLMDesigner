import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

@Suite("Grundparameter: Text für das Modell")
struct ChatAnswerStyleTests {
    @Test func offSaysNothing() {
        #expect(ChatAnswerStyle().note() == nil)
        #expect(ChatAnswerStyle().orNil == nil)
    }

    @Test func everyStepSaysSomethingOfItsOwn() {
        let lengths = ChatAnswerStyle.Length.allCases.dropFirst().compactMap { ChatAnswerStyle(length: $0).note() }
        let structures = ChatAnswerStyle.Structure.allCases.dropFirst().compactMap { ChatAnswerStyle(structure: $0).note() }
        #expect(Set(lengths).count == 3)
        #expect(Set(structures).count == 4)
        #expect((lengths + structures).allSatisfy { $0.contains("gehen allem anderen vor") })
    }

    @Test func readAloudOnlyLengthAndLanguageCount() throws {
        #expect(ChatAnswerStyle(structure: .tables).note(isSpoken: true) == nil)
        let note = try #require(ChatAnswerStyle(length: .short, structure: .tables, language: .english).note(isSpoken: true))
        #expect(note.contains("Englisch") && note.contains("Absätze") && !note.contains("Tabelle"))
    }
}

extension ActionSuites {
/// What the person sets for a chat: the answers' style, and AUTO, SELEKTIV or AUS for its tools.
@MainActor
@Suite("Chat: Grundparameter und Werkzeugmodus", .serialized)
struct ChatSetupTests {
    let h = ActionHarness()

    private final class Asked { var actions: [String] = [] }

    /// Runs a scripted answer; whatever is asked is noted and refused.
    private func play(_ script: [FakeLLMServer.Turn], text: String = "Los.", setUp: (inout Chat) -> Void,
                      _ body: (Chat, FakeLLMServer, Asked) async throws -> Void) async throws {
        let app = h.app
        let server = try FakeLLMServer(script: script)
        let old = app.endpoint
        app.endpoint = server.endpoint
        await app.refreshModels()
        let asked = Asked()
        h.registry.approval.presenter = { asked.actions.append($0.action); return false }
        app.actionRegistryOverride = h.registry
        defer {
            app.endpoint = old
            server.stop()
            app.actionRegistryOverride = nil
            h.registry.approval.presenter = { _ in true }
        }
        var chat = Chat(title: "Einrichtung \(UUID().uuidString)", modelId: "fake")
        chat.contextLength = 16384
        setUp(&chat)
        app.addChatFromAction(chat)
        app.ask(text, images: [], in: chat.id, model: "fake")
        let end = Date().addingTimeInterval(20)
        while app.isGenerating(chat.id), Date() < end { try await Task.sleep(for: .milliseconds(30)) }
        #expect(!app.isGenerating(chat.id))
        try await body(try #require(app.chat(chat.id)), server, asked)
    }

    private func steps(_ chat: Chat) -> [ToolStep] { chat.messages.flatMap { $0.toolSteps ?? [] } }

    private func toolNames(_ request: JSONValue?) -> [String] {
        request?["tools"]?.arrayValue?.compactMap { $0["function"]?["name"]?.stringValue } ?? []
    }

    private func newChat() async throws -> (id: Chat.ID, args: JSONValue) {
        let id = try #require(try await h.call("chat.create", ["title": .string("Einrichtung \(UUID().uuidString)")])["id"]?.stringValue)
        return (UUID(uuidString: id)!, .string(id))
    }

    // MARK: Style

    @Test func theStyleGoesWithTheQuestionAndIsNotStored() async throws {
        try await play([.text("Short answer.")], text: "Was sind Bienen?", setUp: {
            $0.answerStyle = ChatAnswerStyle(length: .short, structure: .text, language: .english)
        }) { chat, server, _ in
            let messages = server.requests.first?["messages"]?.arrayValue ?? []
            let question = messages.last { $0["role"] == "user" }?.jsonLine() ?? ""
            #expect(question.contains("Länge: kurz") && question.contains("nur Fließtext") && question.contains("Englisch"))
            #expect(chat.messages.first?.content == "Was sind Bienen?")
        }
    }

    @Test func styleAction() async throws {
        let (id, chat) = try await newChat()
        try await h.call("chat.style.set", ["chat": chat, "length": "long"])
        try await h.call("chat.style.set", ["chat": chat, "structure": "bullets"])
        #expect(h.app.chat(id)?.answerStyle == ChatAnswerStyle(length: .long, structure: .bullets))
        let stored = try JSONDecoder().decode(Chat.self, from: JSONEncoder().encode(try #require(h.app.chat(id))))
        #expect(stored.answerStyle == ChatAnswerStyle(length: .long, structure: .bullets))
        #expect((try await h.call("chat.state.get", ["chat": chat]))["style"]?["length"] == "long")
        try await h.call("chat.style.set", ["chat": chat, "length": "off", "structure": "off"])
        #expect(h.app.chat(id)?.answerStyle == nil)
        #expect(await h.errorCode("chat.style.set", ["chat": chat]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("chat.style.set", ["chat": chat, "length": "riesig"]) == RPCError.invalidParamsCode)
    }

    @Test func newChatsBeginAsTheSettingsSay() {
        let app = h.app
        let (oldStyle, oldTools) = (app.defaultAnswerStyle, app.defaultChatTools)
        defer {
            app.defaultAnswerStyle = oldStyle
            app.defaultChatTools = oldTools
            app.newChat()
        }
        app.newChat()
        app.defaultAnswerStyle = ChatAnswerStyle(length: .concise)
        app.defaultChatTools = .selective(["notes.core": [.read]], asksBeforeChanges: false)
        // The chat being started hadn't been touched, so it follows.
        #expect(app.activeAnswerStyle.length == .concise)
        app.setAnswerStyle(ChatAnswerStyle(length: .long))
        let chat = app.makeNewChat(title: "Neu", modelId: "fake")
        #expect(chat.answerStyle?.length == .long)
        #expect(chat.tools.kinds(of: "notes.core") == [.read])
        app.newChat()
        #expect(app.activeAnswerStyle.length == .concise)
        // They lie in the library.
        #expect(app.settings.codable(ChatAnswerStyle.self, forKey: "defaultAnswerStyle")?.length == .concise)
        #expect(app.settings.codable(ChatToolSettings.self, forKey: "defaultChatTools")?.groups == ["notes.core"])
    }

    // MARK: Modes

    @Test func chatsFromBeforeKeepWhatTheyHad() {
        var chat = Chat(title: "Alt")
        #expect(chat.tools.mode == .off)
        chat.actionGroups = ["writer.core"]
        #expect(chat.tools.mode == .selective)
        #expect(chat.tools.kinds(of: "writer.core") == Set(ActionKind.allCases))
        chat.actionApproval = .allowWrites
        #expect(chat.tools.ticks == ["writer.core": [.read, .write]])
        #expect(ChatToolSettings.selective(["writer.core": []], asksBeforeChanges: false).mode == .off)
    }

    @Test func selectiveOffersOnlyWhatIsTicked() async throws {
        let id = try await h.document("Alt.")
        try await play([
            .tools([("writer_doc_read", #"{"doc":"\#(id)"}"#)]),
            .tools([("writer_text_replace", #"{"doc":"\#(id)","match":"Alt","text":"Neu"}"#)]),
            .text("Nur gelesen."),
        ], setUp: { $0.tools = .selective(["writer.core": [.read]], asksBeforeChanges: false) }) { chat, server, asked in
            let names = toolNames(server.requests.first)
            #expect(names.contains("writer_doc_read"))
            #expect(!names.contains("writer_text_replace") && !names.contains("writer_export") && !names.contains(ChatActionTools.loadName))
            #expect(steps(chat).map(\.argument) == ["writer.doc.read"])
            #expect(asked.actions.isEmpty)
            #expect(h.trimmed(id) == "Alt.")
        }
    }

    @Test func tickedWritingRunsWithoutAskingUnlessThePersonWantsToBeAsked() async throws {
        for asks in [false, true] {
            let id = try await h.document("Alt.")
            try await play([
                .tools([("writer_text_replace", #"{"doc":"\#(id)","match":"Alt","text":"Neu"}"#)]), .text("Fertig."),
            ], setUp: { $0.tools = .selective(["writer.core": [.read, .write]], asksBeforeChanges: asks) }) { _, _, asked in
                #expect(asked.actions == (asks ? ["writer.text.replace"] : []))
                #expect(h.trimmed(id) == (asks ? "Alt." : "Neu."))
            }
        }
    }

    /// Taken away while the answer is being written: the tool was offered, but the call no longer runs.
    @Test func whatIsTakenAwayCountsAtOnce() async throws {
        let id = try await h.document("Alt.")
        var chat = Chat(title: "Weg \(UUID().uuidString)", modelId: "fake")
        chat.tools = ChatToolSettings(mode: .auto)
        chat.messages = [ChatMessage(role: .user, content: "Ändere das Dokument")]
        h.app.addChatFromAction(chat)
        let tools = try #require(ChatActionTools(registry: h.registry, chat: chat))
        let call = ToolCall(id: "1", function: .init(name: "writer_text_replace", arguments: #"{"doc":"\#(id)","match":"Alt","text":"Neu"}"#))
        let action = try #require(tools.action(forTool: "writer_text_replace"))
        h.app.updateChat(chat.id) { $0.tools.mode = .off }
        let (step, _) = await tools.execute(call, action: action, app: h.app, limit: 1000)
        #expect(step.status == .failed)
        #expect(h.trimmed(id) == "Alt.")
    }

    @Test func autoActsWithoutAskingAndFetchesWhatIsMissing() async throws {
        let title = "AUTO \(UUID().uuidString)"
        try await play([
            .tools([(ChatActionTools.loadName, #"{"modul":"notes.core"}"#)]),
            .tools([("notes_note_create", #"{"title":"\#(title)"}"#)]),
            .text("Angelegt."),
        ], text: "Hallo.", setUp: { $0.tools = ChatToolSettings(mode: .auto) }) { chat, server, asked in
            // A greeting names no module: only the way to fetch one goes along.
            #expect(toolNames(server.requests.first) == [ChatActionTools.loadName])
            #expect(toolNames(server.requests.dropFirst().first).contains("notes_note_create"))
            #expect(asked.actions.isEmpty)
            #expect(h.app.notes.notes.contains { $0.title == title })
            // The next question has the module from the start.
            #expect(chat.autoToolGroups == ["notes.core"])
        }
    }

    /// The blank cheque ends where the rules in the code begin.
    @Test func autoStillAsksBeforeTheMemory() async throws {
        let persona = Persona(name: "AUTO \(UUID().uuidString)", biography: "", behavior: "")
        h.app.personas.append(persona)
        defer { h.app.personas.removeAll { $0.id == persona.id } }
        try await play([
            .tools([("memory_list", #"{"persona":"\#(persona.name)"}"#)]), .text("Nein."),
        ], text: "Was steht im Gedächtnis?", setUp: { $0.tools = ChatToolSettings(mode: .auto) }) { chat, _, asked in
            #expect(asked.actions == ["memory.list"])
            #expect(steps(chat).first?.status == .failed)
        }
    }

    @Test func autoRestsWithAModelOutsideThisMac() async throws {
        var chat = Chat(title: "Fern \(UUID().uuidString)", modelId: "fake")
        chat.tools = ChatToolSettings(mode: .auto, groups: ["writer.core"])
        chat.messages = [ChatMessage(role: .user, content: "Ändere das Dokument")]
        #expect(ChatActionTools(registry: h.registry, chat: chat, isRemote: true) == nil)
        #expect(ChatActionTools(registry: h.registry, chat: chat)?.actions.isEmpty == false)
        // What the person ticked herself goes on, without the locked modules.
        chat.tools = .selective(["writer.core": [.read], "finance.core": [.read]], asksBeforeChanges: false)
        let ticked = try #require(ChatActionTools(registry: h.registry, chat: chat, isRemote: true))
        #expect(ticked.actions.allSatisfy { $0.module == "writer" && $0.kind == .read })

        let app = h.app
        let (_, id) = try await newChat()
        let old = app.provider
        app.provider = .cometAPI
        defer { app.provider = old; app.newChat() }
        app.newChat()
        app.setTools(ChatToolSettings(mode: .auto))
        #expect(app.activeTools.mode != .auto)
        #expect(await h.errorCode("chat.tools.mode", ["chat": id, "mode": "auto"]) == RPCError.deniedCode)
    }

    // MARK: Actions

    @Test func modeAndRightsThroughActions() async throws {
        let (id, chat) = try await newChat()
        var asked = 0
        h.registry.approval.presenter = { _ in asked += 1; return true }
        defer { h.registry.approval.presenter = { _ in true } }
        #expect(await h.errorCode("chat.tools.mode", ["chat": chat, "mode": "selective"]) == RPCError.invalidParamsCode)
        try await h.call("chat.tools.enable", ["chat": chat, "groups": ["notes.core"], "rights": ["read"]])
        var list = try await h.call("chat.tools.list", ["chat": chat])
        #expect(list["mode"] == "selective")
        #expect(list["rights"]?["notes.core"] == ["read"])
        #expect(list["tools"]?.arrayValue?.contains("notes.todo.add") == false)
        #expect(asked == 0)
        try await h.call("chat.tools.mode", ["chat": chat, "mode": "auto"])
        #expect(asked == 1)
        #expect(h.app.chat(id)?.tools.mode == .auto)
        try await h.call("chat.tools.mode", ["chat": chat, "mode": "off"])
        list = try await h.call("chat.tools.list", ["chat": chat])
        #expect(list["mode"] == "off")
        #expect(list["tools"]?.arrayValue?.isEmpty == true)
        for channel in [ActionChannel.mcp, .chat, .agent] {
            #expect(await h.errorCode("chat.tools.mode", ["chat": chat, "mode": "auto"], channel: channel) == RPCError.deniedCode)
        }
        #expect(h.app.chat(id)?.tools.mode == .off)
    }
}
}
