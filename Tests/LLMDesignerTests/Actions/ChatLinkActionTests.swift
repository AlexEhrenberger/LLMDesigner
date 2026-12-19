import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

extension ActionSuites {
/// "Verknüpfen": what the person linked with a chat can be read and changed there without a question, nothing else.
@MainActor
@Suite("Chat: Verknüpfungen", .serialized)
struct ChatLinkActionTests {
    let h = ActionHarness()

    private final class Asked { var actions: [String] = [] }

    /// Runs a scripted answer in a chat; whatever is asked is noted and refused.
    private func play(_ script: [FakeLLMServer.Turn], links: [ChatLink], setUp: (inout Chat) -> Void = { _ in },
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
        var chat = Chat(title: "Verknüpft \(UUID().uuidString)", modelId: "fake")
        chat.contextLength = 16384
        chat.links = links
        setUp(&chat)
        app.addChatFromAction(chat)
        app.ask("Bitte überarbeiten.", images: [], in: chat.id, model: "fake")
        let end = Date().addingTimeInterval(20)
        while app.isGenerating(chat.id), Date() < end { try await Task.sleep(for: .milliseconds(30)) }
        #expect(!app.isGenerating(chat.id))
        try await body(try #require(app.chat(chat.id)), server, asked)
    }

    private func steps(_ chat: Chat) -> [ToolStep] { chat.messages.flatMap { $0.toolSteps ?? [] } }

    private func documentLink(_ id: String) -> ChatLink { ChatLink(kind: .document, id: UUID(uuidString: id)!) }

    private func note(todo: String? = nil) async throws -> String {
        let made = try await h.call("notes.note.create", ["title": .string("Note \(UUID().uuidString)")])
        let id = try #require(made["id"]?.stringValue)
        if let todo { try await h.call("notes.todo.add", ["note": .string(id), "text": .string(todo)]) }
        return id
    }

    // MARK: In the chat

    @Test func linkedDocumentIsReadAndChangedWithoutAsking() async throws {
        let id = try await h.document("Der Fluss ist lang.")
        try await play([
            .tools([("writer_doc_read", #"{"doc":"\#(id)"}"#)]),
            .tools([("writer_text_replace", #"{"doc":"\#(id)","match":"lang","text":"sehr lang"}"#)]),
            .text("Geändert."),
        ], links: [documentLink(id)]) { chat, server, asked in
            #expect(steps(chat).map(\.status) == [.done, .done], "\(steps(chat).compactMap(\.error))")
            #expect(asked.actions.isEmpty)
            #expect(h.trimmed(id) == "Der Fluss ist sehr lang.")
            // The model is told what is linked, with its id.
            #expect(server.requests.first?.jsonLine().contains(id) == true)
        }
    }

    @Test func otherDocumentsStayOutOfReach() async throws {
        let linked = try await h.document("Verknüpft.")
        let other = try await h.document("Privat.")
        try await play([
            .tools([("writer_doc_read", #"{"doc":"\#(other)"}"#)]),
            .tools([("writer_text_replace", #"{"doc":"\#(other)","match":"Privat","text":"Offen"}"#)]),
            .text("Geht nicht."),
        ], links: [documentLink(linked)]) { chat, server, asked in
            #expect(steps(chat).map(\.status) == [.failed, .failed])
            #expect(steps(chat).allSatisfy { $0.error == "Nicht verknüpft" })
            #expect(asked.actions.isEmpty)
            #expect(h.trimmed(other) == "Privat.")
            #expect(server.requests.last?.jsonLine().contains("Privat.") == false)
        }
    }

    /// With a studio switched on as well, what isn't linked follows the chat's approval as before.
    @Test func withAGroupOthersAreStillAsked() async throws {
        let linked = try await h.document("Alt.")
        let other = try await h.document("Alt.")
        try await play([
            .tools([("writer_text_replace", #"{"doc":"\#(linked)","match":"Alt","text":"Neu"}"#)]),
            .tools([("writer_text_replace", #"{"doc":"\#(other)","match":"Alt","text":"Neu"}"#)]),
            .text("Fertig."),
        ], links: [documentLink(linked)], setUp: {
            $0.actionGroups = ["writer.core"]
            $0.actionApproval = .ask
        }) { _, _, asked in
            #expect(asked.actions == ["writer.text.replace"])
            #expect(h.trimmed(linked) == "Neu.")
            #expect(h.trimmed(other) == "Alt.")
        }
    }

    @Test func aTitleCountsOnlyIfNothingElseHasIt() async throws {
        let title = "Doppelt \(UUID().uuidString)"
        var ids: [String] = []
        for _ in 0..<2 {
            let made = try await h.call("writer.doc.create", ["title": .string(title), "markdown": "Text."])
            ids.append(try #require(made["id"]?.stringValue))
        }
        var chat = Chat(title: "Titel \(UUID().uuidString)", modelId: "fake")
        chat.links = [documentLink(ids[0])]
        h.app.addChatFromAction(chat)
        #expect(h.app.linksCover("writer.doc.read", args: ["doc": .string(ids[0])], chatID: chat.id))
        #expect(!h.app.linksCover("writer.doc.read", args: ["doc": .string(title)], chatID: chat.id))
        #expect(!h.app.linksCover("writer.doc.read", args: [:], chatID: chat.id))
        #expect(!h.app.linksCover("writer.doc.delete", args: ["doc": .string(ids[0])], chatID: chat.id))
        h.app.setLinks([documentLink(ids[0]), documentLink(ids[1])], of: chat.id)
        #expect(h.app.linksCover("writer.doc.read", args: ["doc": .string(title)], chatID: chat.id))
        // Taken away: it counts at once.
        h.app.setLinks([], of: chat.id)
        #expect(!h.app.linksCover("writer.doc.read", args: ["doc": .string(ids[0])], chatID: chat.id))
    }

    /// Kind D always goes through the question, linked or not.
    @Test func deletingAToDoStillAsks() async throws {
        let id = try await note(todo: "Einkaufen")
        let todo = try #require(h.app.notes.note(UUID(uuidString: id)!)?.todos.first?.id)
        try await play([
            .tools([("notes_todo_delete", #"{"note":"\#(id)","todo":"\#(todo.uuidString)"}"#)]),
            .text("Nicht gelöscht."),
        ], links: [ChatLink(kind: .note, id: UUID(uuidString: id)!)]) { chat, _, asked in
            #expect(asked.actions == ["notes.todo.delete"])
            #expect(steps(chat).first?.status == .failed)
            #expect(h.app.notes.note(UUID(uuidString: id)!)?.todos.map(\.id) == [todo])
        }
    }

    @Test func linkedNoteAndDeckAreChanged() async throws {
        let noteID = try await note()
        let deck = try #require(try await h.call("presenter.deck.create", ["title": .string("Deck \(UUID().uuidString)")])["id"]?.stringValue)
        let slides = h.app.document(UUID(uuidString: deck)!)?.markdown ?? ""
        try await play([
            .tools([("notes_todo_add", #"{"note":"\#(noteID)","text":"Quellen prüfen"}"#)]),
            .tools([("presenter_slide_add", #"{"deck":"\#(deck)","markdown":"Ausblick"}"#)]),
            .text("Ergänzt."),
        ], links: [ChatLink(kind: .note, id: UUID(uuidString: noteID)!), ChatLink(kind: .presentation, id: UUID(uuidString: deck)!)]) { chat, _, asked in
            #expect(steps(chat).map(\.status) == [.done, .done], "\(steps(chat).compactMap(\.error))")
            #expect(asked.actions.isEmpty)
            #expect(h.app.notes.note(UUID(uuidString: noteID)!)?.todos.count == 1)
            #expect(h.app.document(UUID(uuidString: deck)!)?.markdown != slides)
        }
    }

    // MARK: Actions

    @Test func listAddRemove() async throws {
        let chat = try #require(try await h.call("chat.create", ["title": .string("Links \(UUID().uuidString)")])["id"]?.stringValue)
        let doc = try await h.document("Text.")
        let noteID = try await note()
        let added = try await h.call("chat.links.add", ["chat": .string(chat), "doc": .string(doc), "note": .string(noteID)])
        #expect(added["links"]?.arrayValue?.map { $0["kind"] } == ["document", "note"])
        // Twice is once.
        try await h.call("chat.links.add", ["chat": .string(chat), "doc": .string(doc)])
        #expect((try await h.call("chat.links.list", ["chat": .string(chat)]))["links"]?.arrayValue?.count == 2)
        let tools = try await h.call("chat.tools.list", ["chat": .string(chat)])
        #expect(tools.jsonLine().contains("notes.todo.add"))
        #expect(!tools.jsonLine().contains("presenter.slide.add"))
        let left = try await h.call("chat.links.remove", ["chat": .string(chat), "doc": .string(doc)])
        #expect(left["links"]?.arrayValue?.map { $0["id"] } == [.string(noteID)])
        #expect(await h.errorCode("chat.links.add", ["chat": .string(chat)]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("chat.links.add", ["chat": .string(chat), "doc": "Gibt es nicht"]) == RPCError.notFoundCode)
    }

    @Test func onlyThePersonLinks() async throws {
        let chat = try #require(try await h.call("chat.create", ["title": .string("Links \(UUID().uuidString)")])["id"]?.stringValue)
        let doc = try await h.document("Text.")
        for channel in [ActionChannel.mcp, .chat] {
            #expect(await h.errorCode("chat.links.add", ["chat": .string(chat), "doc": .string(doc)], channel: channel) != nil)
            #expect(await h.errorCode("chat.links.remove", ["chat": .string(chat), "doc": .string(doc)], channel: channel) != nil)
        }
        h.registry.approval.presenter = { _ in false }
        defer { h.registry.approval.presenter = { _ in true } }
        #expect(await h.errorCode("chat.links.add", ["chat": .string(chat), "doc": .string(doc)]) == RPCError.deniedCode)
        #expect(h.app.chat(UUID(uuidString: chat)!)?.links == nil)
    }

    @Test func researchNeedsAReport() async throws {
        let chat = try #require(try await h.call("chat.create", ["title": .string("Links \(UUID().uuidString)")])["id"]?.stringValue)
        let research = h.app.newResearch(question: "Frage \(UUID().uuidString)", open: false)
        let args: JSONValue = ["chat": .string(chat), "research": .string(research.id.uuidString)]
        #expect(await h.errorCode("chat.links.add", args) == RPCError.invalidTargetCode)
        #expect(!h.app.linkableItems(kind: .research).contains { $0.id == research.id })
        h.app.research.records.update(research.id) { $0.report = "# Bericht" }
        try await h.call("chat.links.add", args)
        #expect(h.app.linkableItems(kind: .research).contains { $0.id == research.id })
        #expect(h.app.chat(UUID(uuidString: chat)!)?.links == [ChatLink(kind: .research, id: research.id)])
    }

    // MARK: Storage

    @Test func linksAreStoredAndOldChatsStillOpen() throws {
        var chat = Chat(title: "Alt", modelId: "fake")
        let plain = try JSONEncoder().encode(chat)
        #expect(!String(decoding: plain, as: UTF8.self).contains("links"))
        #expect(try JSONDecoder().decode(Chat.self, from: plain).links == nil)
        chat.links = ChatLink.Kind.allCases.map { ChatLink(kind: $0, id: UUID()) }
        #expect(try JSONDecoder().decode(Chat.self, from: JSONEncoder().encode(chat)).links == chat.links)
    }

    @Test func deletedThingsVanishAndBranchesKeepLinks() async throws {
        let keep = try await h.document("Bleibt.")
        var chat = Chat(title: "Zweig \(UUID().uuidString)", modelId: "fake")
        chat.links = [documentLink(keep), ChatLink(kind: .document, id: UUID())]
        chat.messages = [ChatMessage(role: .user, content: "Frage"), ChatMessage(role: .assistant, content: "Antwort")]
        h.app.addChatFromAction(chat)
        #expect(h.app.linkedItems(of: chat).map(\.id.uuidString) == [keep])
        let branch = try #require(try await h.call("chat.branch", ["chat": .string(chat.id.uuidString), "message": .string(chat.messages[0].id.uuidString)])["id"]?.stringValue)
        #expect(h.app.chat(UUID(uuidString: branch)!)?.links == chat.links)
    }
}
}
