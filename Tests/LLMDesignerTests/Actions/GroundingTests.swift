import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

/// Notes what a grounding looked up.
private final class LookupLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []
    func add(_ entry: String) { lock.withLock { entries.append(entry) } }
    var all: [String] { lock.withLock { entries } }
    func count(_ kind: String) -> Int { all.filter { $0.hasPrefix(kind + ":") }.count }
}

private func fakeLookup(_ log: LookupLog) -> GroundingLookup {
    GroundingLookup(
        searchWikipedia: { query, language in
            log.add("wiki:\(language):\(query)")
            return [WebSource(title: query, url: "https://\(language).wikipedia.org/wiki/\(query.count)")]
        },
        article: { title, language in
            log.add("article:\(title)")
            return .init(title: title, url: "https://\(language).wikipedia.org/wiki/\(title.count)", text: "Artikeltext über \(title).")
        },
        searchWeb: { query in
            log.add("web:\(query)")
            return (1...8).map { WebSource(title: "Treffer \($0)", url: "https://quelle\($0).example/\(query.count)", snippet: "Ausschnitt \($0)") }
        },
        page: { address in
            log.add("page:\(address)")
            return .init(title: "Seite", url: address, text: "Seitentext von \(address)")
        }
    )
}

@Suite("Grounding: Nachschlagen")
struct GroundingRunTests {
    private func run(_ level: GroundingLevel, log: LookupLog, refusal: String? = nil, lookup: GroundingLookup? = nil) async throws -> (String, [ToolStep]) {
        let steps = StepLog()
        let run = GroundingRun(
            level: level, question: "Wie lang ist der Rhein?", budget: level.budget, lookup: lookup ?? fakeLookup(log),
            ask: { _, user in
                user.contains("Suchbegriffe")
                    ? #"{"wikipedia": ["Rhein", "Rheinlauf", "Rheinlänge"], "web": ["Rhein Länge", "Rhein Länge Messung", "Rhein Kilometer Fehler", "Rhein Länge Kritik"]}"#
                    : #"{"auswahl": [3, 1]}"#
            },
            refusal: { _ in refusal },
            report: { steps.add($0) }
        )
        let text = try await run.run()
        return (text, await steps.steps)
    }

    @MainActor private final class StepLog {
        nonisolated init() {}
        var steps: [ToolStep] = []
        func add(_ step: ToolStep) {
            if let index = steps.firstIndex(where: { $0.id == step.id }) { steps[index] = step } else { steps.append(step) }
        }
    }

    @Test(arguments: GroundingLevel.allCases)
    func everyLevelLooksUpWhatItPromises(_ level: GroundingLevel) async throws {
        let log = LookupLog()
        let (text, steps) = try await run(level, log: log)
        #expect(log.count("wiki") == level.articles)
        #expect(log.count("web") == level.searches)
        #expect(log.count("page") == level.pages)
        #expect(steps.allSatisfy { $0.status == .done })
        #expect(text.contains("Artikeltext über Rhein."))
        #expect(text.contains("Stufe „\(level.label)“"))
        #expect(text.contains("Ausschnitt") == (level.searches > 0))
        #expect(text.contains("Kritische Diskussion") == (level == .thorough))
        // The model's choice comes first.
        if level.pages > 0 { #expect(log.all.contains { $0.hasPrefix("page:https://quelle3.example") }) }
    }

    @Test func refusedWebSearchLeavesWikipedia() async throws {
        let log = LookupLog()
        let (text, steps) = try await run(.deep, log: log, refusal: "Nicht erlaubt")
        #expect(log.count("web") == 0)
        #expect(log.count("page") == 0)
        #expect(steps.last?.error == "Nicht erlaubt")
        #expect(text.contains("Artikeltext"))
    }

    @Test func nothingReachableIsSaidOpenly() async throws {
        struct Down: Error {}
        let down = GroundingLookup(searchWikipedia: { _, _ in throw Down() }, article: { _, _ in throw Down() },
                                   searchWeb: { _ in throw Down() }, page: { _ in throw Down() })
        let (text, steps) = try await run(.thorough, log: LookupLog(), lookup: down)
        #expect(text.contains("Es fand sich nichts"))
        #expect(steps.allSatisfy { $0.status == .failed })
    }

    @Test func planFallsBackToTheQuestion() {
        #expect(GroundingRun.plan(from: "kein JSON", question: " Wie  lang\nist er? ", level: .extended) == .init(wikipedia: ["Wie lang ist er?"], web: ["Wie lang ist er?"]))
        #expect(GroundingRun.plan(from: #"{"wikipedia":["A","a","B","C"],"web":["x"]}"#, question: "F", level: .simple) == .init(wikipedia: ["A", "B"], web: []))
    }

    @Test func choiceKeepsToTheHits() {
        let hits = [("a", 1), ("a", 2), ("b", 1), ("c", 1)].map { WebSource(title: "T", url: "https://\($0.0).example/\($0.1)") }
        #expect(GroundingRun.choice(from: #"{"auswahl": [4, 99, "3", 0]}"#, hits: hits, count: 3) == [hits[3], hits[2], hits[0]])
        #expect(GroundingRun.choice(from: "", hits: hits, count: 3) == [hits[0], hits[2], hits[3]])
        #expect(GroundingRun.choice(from: "", hits: hits, count: 9).count == 4)
    }

    @Test func excerptKeepsWhatMatters() {
        let filler = (1...40).map { "Absatz \($0) handelt von etwas anderem und ist nur zum Füllen da, damit der Text lang wird." }
        let text = (["Einleitung zum Thema."] + filler + ["Die Quelle liegt am Tomasee."] + filler).joined(separator: "\n\n")
        let short = GroundingRun.excerpt(of: text, terms: ["tomasee"], limit: 1_500)
        #expect(short.count <= 1_520)
        #expect(short.hasPrefix("Einleitung"))
        #expect(short.contains("Tomasee"))
        #expect(GroundingRun.excerpt(of: "Kurz.", terms: [], limit: 100) == "Kurz.")
    }
}

extension ActionSuites {
/// The level goes with one question, from the composer and through the actions.
@MainActor
@Suite("Chat: Grounding", .serialized)
struct GroundingActionTests {
    let h = ActionHarness()

    private func play(_ script: [FakeLLMServer.Turn] = [.text("Rund 1230 km.")], _ body: (FakeLLMServer, LookupLog) async throws -> Void) async throws {
        let app = h.app
        let server = try FakeLLMServer(script: script)
        server.respond = { $0.jsonLine().contains("Suchbegriffe") ? #"{"wikipedia": ["Rhein"], "web": ["Rhein Länge"]}"# : nil }
        let old = app.endpoint
        app.endpoint = server.endpoint
        await app.refreshModels()
        let log = LookupLog()
        app.groundingLookup = fakeLookup(log)
        app.actionRegistryOverride = h.registry
        defer {
            app.endpoint = old
            server.stop()
            app.groundingLookup = nil
            app.actionRegistryOverride = nil
        }
        try await body(server, log)
    }

    private func chat(_ change: (inout Chat) -> Void = { _ in }) -> Chat {
        var chat = Chat(title: "Grounding \(UUID().uuidString)", modelId: "fake")
        chat.contextLength = 16384
        change(&chat)
        h.app.addChatFromAction(chat)
        return chat
    }

    private func wait(_ chat: Chat) async throws {
        let end = Date().addingTimeInterval(20)
        // What the person sends passes the gate first; the answer is there once the last message is one.
        func isBusy() -> Bool {
            h.app.isGenerating(chat.id) || h.app.aiActivity.isWaiting(chat: chat.id) || h.app.chat(chat.id)?.messages.last?.role == .user
        }
        while isBusy(), Date() < end { try await Task.sleep(for: .milliseconds(30)) }
        #expect(!isBusy())
    }

    @Test func askWithGrounding() async throws {
        try await play { server, log in
            let chat = chat()
            try await h.call("chat.ask", ["chat": .string(chat.id.uuidString), "text": "Wie lang ist der Rhein?", "grounding": "extended"], run: "g1")
            #expect(log.count("article") == 1)
            #expect(log.count("web") == 1)
            let sent = try #require(server.requests.first?.jsonLine())
            #expect(sent.contains("Artikeltext über Rhein."))
            let question = try await h.call("chat.message.read", ["chat": .string(chat.id.uuidString), "message": "-2"], run: "g1")
            #expect(question["message"]?["grounding"] == "extended")
            #expect(h.registry.runState(id: "g1", channel: .cli).hasReadUntrusted)
            #expect(h.registry.runState(id: chat.id.uuidString, channel: .chat).hasReadUntrusted)
            // Only for that question.
            try await h.call("chat.ask", ["chat": .string(chat.id.uuidString), "text": "Und die Elbe?"], run: "g1")
            #expect(log.count("article") == 1)
            #expect(h.app.chat(chat.id)?.messages.filter { $0.grounding != nil }.count == 1)
        }
    }

    @Test func sendWithThoroughGroundingThinks() async throws {
        try await play { server, log in
            let chat = chat()
            try await h.call("chat.send", ["chat": .string(chat.id.uuidString), "text": "Wie lang ist der Rhein?", "grounding": "thorough"])
            try await wait(chat)
            #expect(log.count("page") > 0)
            #expect(h.app.chat(chat.id)?.messages.last?.content == "Rund 1230 km.")
            #expect(h.app.chat(chat.id)?.messages.last?.toolSteps?.contains { $0.kind == .wikiArticle } == true)
            #expect(h.app.chat(chat.id)?.thinking != true)
            #expect(await h.errorCode("chat.send", ["chat": .string(chat.id.uuidString), "text": "Hm?", "grounding": "endlos"]) == RPCError.invalidParamsCode)
        }
    }

    /// Words made from something foreign or private must not go out unseen.
    @Test func aMarkedRunIsAsked() async throws {
        try await play { _, log in
            let chat = chat()
            h.registry.runState(id: "fremd", channel: .cli).markUntrusted()
            var reasons: [String] = []
            h.registry.approval.presenter = { reasons.append($0.reason); return false }
            defer { h.registry.approval.presenter = { _ in true } }
            #expect(await h.errorCode("chat.send", ["chat": .string(chat.id.uuidString), "text": "Geheim", "grounding": "extended"], run: "fremd") == RPCError.deniedCode)
            #expect(reasons.count == 1)
            #expect(log.all.isEmpty)
            #expect(h.app.chat(chat.id)?.messages.isEmpty == true)
        }
    }

    /// The button in the composer: on for the next message, off once it was sent.
    @Test func theComposerLevelHoldsForOneMessage() async throws {
        try await play([.text("Eins."), .text("Zwei.")]) { _, log in
            let app = h.app
            let chat = chat()
            app.selectChat(chat.id)
            app.draftGrounding = .simple
            app.draft = "Wie lang ist der Rhein?"
            app.send()
            #expect(app.draftGrounding == nil)
            try await wait(chat)
            #expect(app.runningGrounding == nil)
            #expect(log.count("article") == 1)
            #expect(log.count("web") == 0)
            app.draft = "Und die Elbe?"
            app.send()
            try await wait(chat)
            #expect(log.count("article") == 1)
            #expect(app.chat(chat.id)?.messages.filter { $0.role == .user }.map(\.grounding) == [.simple, nil])
            app.newChat()
        }
    }

    @Test func groundingIsStoredWithTheQuestion() throws {
        var message = ChatMessage(role: .user, content: "Frage")
        let plain = try JSONEncoder().encode(message)
        #expect(!String(decoding: plain, as: UTF8.self).contains("grounding"))
        message.grounding = .deep
        #expect(try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message)).grounding == .deep)
        #expect(try JSONDecoder().decode(ChatMessage.self, from: plain).grounding == nil)
    }
}

/// Conversation mode beside the main window. Nothing here starts the microphone.
@MainActor
@Suite("Chat: Gespräch im eigenen Fenster", .serialized)
struct ConversationWindowTests {
    let app = TestApp.model()

    @Test func spokenTurnsStayInTheirChat() async throws {
        let server = try FakeLLMServer(script: [.text("Hallo."), .text("Gern.")])
        let old = app.endpoint
        app.endpoint = server.endpoint
        await app.refreshModels()
        defer { app.endpoint = old; server.stop() }
        var talk = Chat(title: "Gespräch \(UUID().uuidString)", modelId: "fake"), other = Chat(title: "Anderer \(UUID().uuidString)", modelId: "fake")
        talk.contextLength = 16384
        other.contextLength = 16384
        app.addChatFromAction(talk)
        app.addChatFromAction(other)
        app.selectChat(other.id)
        let session = ConversationSession(app: app, chatID: talk.id)
        let sent = try #require(app.sendSpoken("Guten Tag", in: session))
        #expect(sent.chat == talk.id)
        // The main window keeps what it shows.
        #expect(app.selectedChatID == other.id)
        // One answer at a time.
        #expect(app.sendSpoken("Noch etwas", in: session) == nil)
        let end = Date().addingTimeInterval(20)
        while app.isGenerating(talk.id), Date() < end { try await Task.sleep(for: .milliseconds(30)) }
        #expect(app.chat(talk.id)?.messages.map(\.content) == ["Guten Tag", "Hallo."])
        #expect(app.chat(other.id)?.messages.isEmpty == true)
    }

    @Test func aNewConversationLeavesADraftAlone() async throws {
        let server = try FakeLLMServer(script: [.text("Hallo.")])
        let old = app.endpoint
        app.endpoint = server.endpoint
        await app.refreshModels()
        defer { app.endpoint = old; server.stop(); app.draft = ""; app.newChat() }
        app.newChat()
        app.draft = "Halb fertig"
        let template = app.makeNewChat(title: "Neues Gespräch", modelId: "fake")
        let session = ConversationSession(app: app, chatID: nil, newChat: template)
        let sent = try #require(app.sendSpoken("Guten Tag zusammen", in: session))
        #expect(app.selectedChatID == nil)
        #expect(app.draft == "Halb fertig")
        #expect(app.chat(sent.chat)?.title == "Guten Tag zusammen")
        let end = Date().addingTimeInterval(20)
        while app.isGenerating(sent.chat), Date() < end { try await Task.sleep(for: .milliseconds(30)) }
    }
}
}
