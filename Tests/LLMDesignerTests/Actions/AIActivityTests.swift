import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

/// What a tracked piece of work brought back, for the test to look at afterwards.
@MainActor
private final class Outcome {
    var text: String?
    var error: Error?
    var stopped = false
    var leftover: Task<String?, Never>?
}

extension ActionSuites {
/// Every request to a model is an agent: on its own, or as part of work with a name. The person pauses and stops them
/// on the start page and in AgentSteps; agents do the same through `agents.activity.*`. The tests talk to a fake
/// server through a client that reports to the app, and look only for the agents they started.
@MainActor
@Suite("KI-Agenten: jede Anfrage an das Modell", .serialized)
struct AIActivityTests {
    let h = ActionHarness()

    private var activity: AIActivity { h.app.aiActivity }

    /// A client like the app's, on the fake server.
    private func client(_ server: FakeLLMServer) throws -> LLMClient {
        var client = try LLMClient(provider: .kapitsa, endpoint: server.endpoint, apiKey: nil)
        client.activity = activity
        return client
    }

    private let question = [ChatPayloadMessage(role: "user", content: "Wie heißt der Fluss?")]

    private func working(_ title: String) throws -> AIJob {
        try #require(activity.jobs.first { $0.title == title })
    }

    private struct NotReached: Error {}

    /// Waits for what another task does. Fixed pauses were too short while the whole suite runs at once.
    private func waitUntil(_ what: String, timeout: Double = 15, _ condition: () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < end else {
                Issue.record("Nicht eingetreten: \(what)")
                throw NotReached()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: Requests

    @Test func aSingleRequestIsAnAgentWhileItRuns() async throws {
        let server = try FakeLLMServer()
        defer { server.stop() }
        server.completions = ["Die Elbe."]
        server.completionDelay = 0.8
        let client = try client(server)
        let purpose = "Frage \(UUID().uuidString)"
        let request = Task { try await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10, purpose: purpose) }
        try await waitUntil("die Anfrage arbeitet") { activity.jobs.first { $0.title == purpose }?.activeRequests == 1 }

        let job = try working(purpose)
        #expect(job.isSingleRequest)
        #expect(job.activeRequests == 1)
        #expect(job.activity == "denkt")
        #expect(job.model == "fake" && job.provider == .kapitsa)

        #expect(try await request.value == "Die Elbe.")
        #expect(!activity.jobs.contains { $0.id == job.id })
        #expect(activity.ended.first { $0.id == job.id }?.state == .finished)
    }

    @Test func aStreamedAnswerShowsAndCannotBeHeldMidway() async throws {
        let server = try FakeLLMServer(script: [.text("Die Elbe fließt in die Nordsee.")])
        defer { server.stop() }
        server.delay = 0.8
        let client = try client(server)
        let purpose = "Strom \(UUID().uuidString)"
        let stream = client.streamChat(model: "fake", messages: question, temperature: 0, purpose: purpose)
        let reading = Task {
            var text = ""
            for try await event in stream { if case .content(let piece) = event { text += piece } }
            return text
        }
        try await waitUntil("die Antwort beginnt") { activity.jobs.contains { $0.title == purpose } }

        let job = try working(purpose)
        #expect(job.isStreaming)
        #expect(!job.canPause, "a single answer that streams can only be stopped")
        #expect(try await reading.value.contains("Nordsee"))
        // The stream ends for its reader a moment before the agent is entered as finished.
        try await waitUntil("der Agent ist eingetragen") { activity.ended.contains { $0.id == job.id } }
        #expect(activity.ended.first { $0.id == job.id }?.state == .finished)
    }

    // MARK: Work with a name

    @Test func workWithANameCountsItsRequests() async throws {
        let server = try FakeLLMServer()
        defer { server.stop() }
        server.completions = ["Eins", "Zwei"]
        let client = try client(server)
        let title = "Recherche \(UUID().uuidString)"
        let part = "Teil \(UUID().uuidString)"
        let app = h.app
        let question = question
        await activity.track(title, symbol: "magnifyingglass") {
            app.noteAI("Teilfrage 1 von 2")
            _ = try? await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10, purpose: part)
            _ = try? await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10, purpose: part)
        }
        let job = try #require(activity.ended.first { $0.title == title })
        #expect(job.requests == 2)
        #expect(job.state == .finished)
        #expect(job.detail == "Teilfrage 1 von 2")
        #expect(!activity.ended.contains { $0.title == part }, "the requests belong to the work, not to jobs of their own")
    }

    @Test func aRequestLeftBehindIsAnAgentOfItsOwn() async throws {
        let server = try FakeLLMServer()
        defer { server.stop() }
        server.completions = ["Später"]
        let client = try client(server)
        let purpose = "Übrig \(UUID().uuidString)"
        let question = question
        let outcome = Outcome()
        await activity.track("Kurz \(UUID().uuidString)", symbol: "sparkles") {
            outcome.leftover = Task {
                try? await Task.sleep(for: .milliseconds(80))
                return try? await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10, purpose: purpose)
            }
        }
        #expect(await outcome.leftover?.value == "Später")
        let job = try #require(activity.ended.first { $0.title == purpose })
        #expect(job.isSingleRequest)
    }

    // MARK: Pause and stop

    @Test func pausingBreaksARequestOffAndAsksAgainAfterwards() async throws {
        let server = try FakeLLMServer()
        defer { server.stop() }
        server.completions = ["Abgebrochen", "Neu gefragt"]
        server.completionDelay = 0.8
        let client = try client(server)
        let title = "Pause \(UUID().uuidString)"
        let outcome = Outcome()
        let question = question
        let activity = activity
        let work = Task { @MainActor in
            await activity.track(title, symbol: "pause") {
                outcome.text = try? await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10)
            }
        }
        // Paused only once the server has the request, so it is really broken off.
        try await waitUntil("der Server hat die Anfrage") { server.seenCompletions.count == 1 }
        let job = try working(title)
        h.app.pauseAIJob(job.id)
        #expect(job.isPaused)
        try await waitUntil("die Anfrage ist abgebrochen") { job.activeRequests == 0 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(job.activeRequests == 0, "the model is free during the pause")
        #expect(server.seenCompletions.count == 1, "nothing is asked during the pause")
        #expect(job.activity == "pausiert")

        h.app.resumeAIJob(job.id)
        await work.value
        #expect(outcome.text == "Neu gefragt")
        #expect(server.seenCompletions.count == 2)
    }

    @Test func stoppingEndsTheWorkAndTakesItOff() async throws {
        let server = try FakeLLMServer()
        defer { server.stop() }
        server.completionDelay = 0.8
        let client = try client(server)
        let title = "Stopp \(UUID().uuidString)"
        let outcome = Outcome()
        let question = question
        let activity = activity
        let work = Task { @MainActor in
            await activity.track(title, symbol: "sparkles", stop: { outcome.stopped = true }) {
                do {
                    _ = try await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10)
                    _ = try await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10)
                } catch {
                    outcome.error = error
                }
            }
        }
        try await waitUntil("der Server hat die Anfrage") { server.seenCompletions.count == 1 }
        let job = try working(title)
        h.app.stopAIJob(job.id, reason: "Test")
        await work.value

        #expect(outcome.stopped, "the work's own way to stop runs")
        guard case .stoppedByPerson? = outcome.error as? LLMError else {
            Issue.record("Erwartet: von dir gestoppt, war \(String(describing: outcome.error))")
            return
        }
        #expect(!activity.jobs.contains { $0.id == job.id })
        #expect(!activity.ended.contains { $0.id == job.id }, "a stopped agent leaves the list")
        #expect(server.seenCompletions.count == 1)
    }

    // MARK: Documents agents write into

    @Test func anEmptyDocumentAnAgentWritesIntoStaysWhenLeft() async throws {
        let app = h.app
        app.newDocument()
        let id = try #require(app.selectedDocumentID)
        let work = app.aiTask("Schreibt \(UUID().uuidString)", symbol: "pencil.line", document: id) {
            try? await Task.sleep(for: .milliseconds(200))
            app.appendAIWriting("Ein Absatz, den die KI schrieb.", to: id, slide: nil)
        }
        #expect(app.isAIWorking(onDocument: id))
        app.closeDocument()
        #expect(app.document(id)?.displayTitle == "Unbenanntes Dokument", "kept for the agent")

        await work.value
        let document = try #require(app.document(id))
        #expect(document.markdown == "Ein Absatz, den die KI schrieb.")
        #expect(document.displayTitle == "Ein Absatz, den die KI schrieb.", "the title follows the text, as in any document")
        #expect(!app.isAIWorking(onDocument: id))
        app.deleteDocument(id)
    }

    @Test func anEmptyDocumentWithoutAnAgentGoesWhenLeft() throws {
        h.app.newDocument()
        let id = try #require(h.app.selectedDocumentID)
        h.app.closeDocument()
        #expect(h.app.document(id) == nil)
    }

    @Test func writerActionsOfAgentsHoldTheirDocument() async throws {
        let app = h.app
        app.newDocument()
        let id = try #require(app.selectedDocumentID)
        let held = try await app.writerAIJobs.run(kind: "write", doc: id) {
            app.closeDocument()
            return app.isAIWorking(onDocument: id)
        }
        #expect(held)
        #expect(app.document(id) != nil)
        app.deleteDocument(id)
    }

    @Test func theAssistantsTextGoesAfterTheTextOrIntoTheSlide() async throws {
        let app = h.app
        let id = try #require(UUID(uuidString: try await h.document("Erster Absatz.")))
        app.appendAIWriting("  Zweiter Absatz.\n", to: id, slide: nil)
        #expect(app.document(id)?.markdown == "Erster Absatz.\n\nZweiter Absatz.")
        app.appendAIWriting("   ", to: id, slide: nil)
        #expect(app.document(id)?.markdown == "Erster Absatz.\n\nZweiter Absatz.", "nothing written, nothing added")

        var presentation = WriterDocument.newPresentation()
        presentation.title = "Folien \(UUID().uuidString)"
        presentation.hasCustomTitle = true
        app.documents.insert(presentation, at: 0)
        let slide = try #require(presentation.deck?.slides.first?.id)
        app.appendAIWriting("# Titel der KI", to: presentation.id, slide: slide)
        #expect(app.document(presentation.id)?.deck?.slides.first?.markdown == "# Titel der KI")
        app.deleteDocument(id)
        app.deleteDocument(presentation.id)
    }

    // MARK: Actions and the start page

    @Test func agentsAreListedPausedAndStoppedThroughActions() async throws {
        let server = try FakeLLMServer()
        defer { server.stop() }
        server.completionDelay = 0.8
        let client = try client(server)
        let title = "Action \(UUID().uuidString)"
        let question = question
        let activity = activity
        let work = Task { @MainActor in
            await activity.track(title, symbol: "sparkles") {
                _ = try? await client.complete(model: "fake", messages: question, temperature: 0, maxTokens: 10)
            }
        }
        try await waitUntil("der Agent arbeitet") { activity.jobs.contains { $0.title == title } }

        let working = try #require(try await h.call("agents.activity.list")["working"]?.arrayValue)
        let entry = try #require(working.first { $0["title"]?.stringValue == title })
        let id = try #require(entry["id"]?.stringValue)
        #expect(entry["state"] == "läuft")
        #expect(entry["canPause"] == true)
        // Runs of other suites may share the app; then the overview speaks of them.
        #expect(h.app.agents.activeRun != nil || h.app.agentOverviewLine.contains("KI-Agent"))

        #expect(await h.errorCode("agents.activity.pause", ["id": .string(id)], channel: .agent) == RPCError.deniedCode, "agents don't steer agents")
        try await h.call("agents.activity.pause", ["id": .string(id)])
        #expect(try self.working(title).isPaused)
        try await h.call("agents.activity.resume", ["id": .string(id)])
        #expect(!(try self.working(title).isPaused))
        #expect(await h.errorCode("agents.activity.resume", ["id": .string(id)]) == RPCError.invalidTargetCode)

        try await h.call("agents.activity.stop", ["id": .string(id)])
        await work.value
        let after = try await h.call("agents.activity.list", ["ended": true])
        #expect(after["working"]?.arrayValue?.contains { $0["id"]?.stringValue == id } == false)
        #expect(await h.errorCode("agents.activity.stop", ["id": .string(id)]) == RPCError.notFoundCode)
        #expect(await h.errorCode("agents.activity.stop", ["id": "kein"]) == RPCError.invalidParamsCode)
    }

    @Test func theStartPageTerminalRemembersWhetherItIsOpen() {
        let before = h.app.homeAgentsOpen
        defer { h.app.homeAgentsOpen = before }
        h.app.homeAgentsOpen = false
        #expect(h.app.settings.object(forKey: AppModel.homeAgentsOpenKey) as? Bool == false)
        h.app.homeAgentsOpen = true
        #expect(h.app.settings.object(forKey: AppModel.homeAgentsOpenKey) as? Bool == true)
    }
}
}
