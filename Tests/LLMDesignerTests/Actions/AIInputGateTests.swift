import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

/// A guard that writes down that it saw the order, and may change it.
@MainActor
private final class Recorder: AIGuard {
    let name: String
    var seen: [String] = []
    let change: ((inout AIInput) -> Void)?

    init(_ name: String, change: ((inout AIInput) -> Void)? = nil) {
        self.name = name
        self.change = change
    }

    func check(_ input: inout AIInput, app: AppModel) async -> AIGuardVerdict {
        seen.append(input.text)
        change?(&input)
        return .pass
    }
}

@MainActor
private struct Refuser: AIGuard {
    let name = "Nein"
    let reason: String?

    func check(_ input: inout AIInput, app: AppModel) async -> AIGuardVerdict { .refuse(reason) }
}

@MainActor
private struct WaitFor: AIGuard {
    let name = "Wartet"
    let job: UUID

    func check(_ input: inout AIInput, app: AppModel) async -> AIGuardVerdict {
        .wait(AIStartCondition(ended: [job], inLine: true))
    }
}

/// Work of an agent that goes on until the test lets it end, or it is stopped.
@MainActor
private final class Work {
    var isDone = false
    func end() { isDone = true }
}

extension ActionSuites {
/// What the person asks at an input passes the gate (`submitAI`): guards in turn, and while agents work AgentSteps'
/// question – pause them, let the order wait, or stop them. The tests of the question run on an `AIActivity` of their
/// own, so agents of other tests don't count; those of the door on the app swap its guards for the test's own.
@MainActor
@Suite("KI-Wächter: Eingaben an die KI", .serialized)
struct AIInputGateTests {
    let h = ActionHarness()

    private struct NotReached: Error {}

    private func waitUntil(_ what: String, timeout: Double = 10, _ condition: () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < end else {
                Issue.record("Nicht eingetreten: \(what)")
                throw NotReached()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// An agent at work on `activity` until `work.end()` or until it is stopped.
    private func agent(_ title: String, on activity: AIActivity, pausable: Bool = true) async throws -> (AIJob, Work) {
        let work = Work()
        Task {
            await activity.track(title, symbol: "sparkles", pausable: pausable) {
                while !work.isDone, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(15)) }
            }
        }
        try await waitUntil("der Agent arbeitet") { activity.jobs.contains { $0.title == title } }
        return (try #require(activity.jobs.first { $0.title == title }), work)
    }

    private func order(_ text: String = "Schreib einen Essay") -> AIInput {
        AIInput(text: text, title: text, origin: .writer)
    }

    /// Runs the guard and answers its question with `choice`; returns the verdict and the order as it left the guard.
    private func decide(on activity: AIActivity, answer choice: AIGateChoice?) async throws -> (AIGuardVerdict, AIInput, AIGateQuestion) {
        var result: (AIGuardVerdict, AIInput)?
        Task {
            var input = order()
            let verdict = await BusyAgentsGuard().decide(&input, activity: activity)
            result = (verdict, input)
        }
        try await waitUntil("AgentSteps fragt") { activity.question != nil }
        let question = try #require(activity.question)
        activity.answer(choice)
        try await waitUntil("der Wächter entscheidet") { result != nil }
        #expect(activity.question == nil)
        return (result!.0, result!.1, question)
    }

    // MARK: The door

    @Test func everyGuardSeesTheOrderInTurnAndMayChangeIt() async throws {
        let saved = h.app.aiGuards
        defer { h.app.aiGuards = saved }
        let first = Recorder("erster") { $0.text = $0.text.uppercased() }
        let second = Recorder("zweiter")
        h.app.aiGuards = [first, second]
        var got: AIInput?
        h.app.submitAI(order("hallo")) { got = $0 }
        try await waitUntil("die Funktion bekommt den Auftrag") { got != nil }
        #expect(first.seen == ["hallo"])
        #expect(second.seen == ["HALLO"])
        #expect(got?.text == "HALLO")
    }

    @Test func theFirstRefusalEndsTheOrderAndGivesTheTextBack() async throws {
        let saved = h.app.aiGuards
        defer { h.app.aiGuards = saved }
        let after = Recorder("danach")
        h.app.aiGuards = [Refuser(reason: "Das geht so nicht."), after]
        var ran = false
        var refused = false
        h.app.submitAI(order(), refused: { refused = true }) { _ in ran = true }
        try await waitUntil("der Auftrag wird abgelehnt") { refused }
        #expect(!ran)
        #expect(after.seen.isEmpty)
        #expect(h.app.notice == "Das geht so nicht.")
    }

    @Test func awaitedWorkWaitsForItsTurnAndReturnsItsResult() async throws {
        let saved = h.app.aiGuards
        defer { h.app.aiGuards = saved }
        let (job, work) = try await agent("Essay \(UUID().uuidString)", on: h.app.aiActivity)
        h.app.aiGuards = [WaitFor(job: job.id)]
        var result: Int?
        var returned = false
        Task {
            result = await h.app.gateAI(order("Buchungen einordnen")) { 42 }
            returned = true
        }
        try await waitUntil("der Auftrag wartet") { h.app.aiActivity.waiting.contains { $0.input.title == "Buchungen einordnen" } }
        #expect(!returned)
        work.end()
        try await waitUntil("der Auftrag kommt dran") { returned }
        #expect(result == 42)

        h.app.aiGuards = [Refuser(reason: nil)]
        var refused: Int? = 0
        var refusedReturned = false
        Task {
            refused = await h.app.gateAI(order()) { 7 }
            refusedReturned = true
        }
        try await waitUntil("der Auftrag wird abgelehnt") { refusedReturned }
        #expect(refused == nil)
    }

    @Test func aQuestionCancelledAtTheGateGoesBackIntoItsInput() async throws {
        let saved = h.app.aiGuards
        let savedDraft = h.app.quickBar.draft
        defer {
            h.app.aiGuards = saved
            h.app.quickBar.draft = savedDraft
        }
        h.app.aiGuards = [Refuser(reason: nil)]
        h.app.quickBar.draft = ""
        var chat = Chat(title: "Gate \(UUID().uuidString)", modelId: "fake")
        chat.messages = [ChatMessage(role: .user, content: "Erste Frage"), ChatMessage(role: .assistant, content: "Erste Antwort")]
        h.app.addChatFromAction(chat)
        h.app.ask("Zweite Frage", images: [], in: chat.id, model: "fake", from: .quickBar)
        #expect(h.app.chat(chat.id)?.messages.last?.content == "Zweite Frage")
        try await waitUntil("die Frage geht zurück") { h.app.chat(chat.id)?.messages.last?.content == "Erste Antwort" }
        #expect(h.app.quickBar.draft == "Zweite Frage")
        #expect(!h.app.isGenerating(chat.id))
        h.app.deleteChat(chat.id)
    }

    // MARK: AgentSteps' question

    @Test func withNothingAtWorkTheOrderPassesWithoutAQuestion() async throws {
        let activity = AIActivity()
        // Work in the background (follow-up questions) doesn't count either.
        let ticket = activity.beginRequest(AIRequestInfo(purpose: "Folgefragen vorschlagen", model: "fake", provider: .kapitsa, streaming: false), in: nil)
        #expect(activity.jobs.first?.isBackground == true)
        var input = order()
        let verdict = await BusyAgentsGuard().decide(&input, activity: activity)
        #expect(verdict == .pass)
        #expect(activity.question == nil)
        await ticket.end(nil)
    }

    @Test func appendingWaitsForTheAgentAndStartsAfterIt() async throws {
        let activity = AIActivity()
        let (job, work) = try await agent("Essay", on: activity)
        let (verdict, input, question) = try await decide(on: activity, answer: .queue)
        #expect(question.jobIDs == [job.id])
        #expect(verdict == .wait(AIStartCondition(ended: [job.id], inLine: true)))
        guard case .wait(let condition) = verdict else { return }

        var started = false
        activity.enqueue(input, condition: condition, removed: nil) { _ in started = true }
        try await Task.sleep(for: .milliseconds(100))
        #expect(!started)
        #expect(activity.reason(try #require(activity.waiting.first)) == "wartet auf „Essay“")
        work.end()
        try await waitUntil("die angehängte Aufgabe beginnt") { started }
        #expect(activity.waiting.isEmpty)
    }

    @Test func pausingHoldsTheAgentAndLetsItGoOnAfterwards() async throws {
        let activity = AIActivity()
        let (essay, essayWork) = try await agent("Essay", on: activity)
        let (verdict, input, _) = try await decide(on: activity, answer: .pause)
        #expect(essay.isPaused)
        #expect(input.resumes == [essay.id])
        #expect(verdict == .wait(AIStartCondition(idle: [essay.id])))
        guard case .wait(let condition) = verdict else { return }

        let summary = Work()
        activity.enqueue(input, condition: condition, removed: nil) { _ in
            // The new order's own agent; the order is done when it is.
            await activity.track("Zusammenfassung", symbol: "sparkles") {
                while !summary.isDone { try? await Task.sleep(for: .milliseconds(15)) }
            }
        }
        try await waitUntil("die neue Aufgabe arbeitet") { activity.jobs.contains { $0.title == "Zusammenfassung" } }
        #expect(activity.jobs.first { $0.title == "Zusammenfassung" }?.inputID == input.id)
        #expect(essay.isPaused)
        summary.end()
        try await waitUntil("der Essay geht weiter") { !essay.isPaused }
        #expect(activity.jobs.contains { $0.id == essay.id })
        essayWork.end()
    }

    @Test func whatCannotPauseIsWaitedFor() async throws {
        let activity = AIActivity()
        let (writer, work) = try await agent("Writer-Assistent schreibt", on: activity, pausable: false)
        #expect(!writer.canPause)
        let (verdict, input, _) = try await decide(on: activity, answer: .pause)
        #expect(!writer.isPaused)
        #expect(input.resumes.isEmpty)
        #expect(verdict == .wait(AIStartCondition(ended: [writer.id])))
        work.end()
    }

    @Test func stoppingEndsTheAgentAndTheOrderStartsAtOnce() async throws {
        let activity = AIActivity()
        let (job, _) = try await agent("Recherche", on: activity)
        let (verdict, _, _) = try await decide(on: activity, answer: .stop)
        #expect(verdict == .pass)
        #expect(!activity.jobs.contains { $0.id == job.id })
        #expect(job.state == .stopped)
    }

    @Test func cancellingTheQuestionRefusesTheOrder() async throws {
        let activity = AIActivity()
        let (job, work) = try await agent("Podcast", on: activity)
        let (verdict, _, _) = try await decide(on: activity, answer: nil)
        #expect(verdict == .refuse(nil))
        #expect(job.isActive && !job.isPaused)
        work.end()
    }

    @Test func theQuestionGoesByItselfWhenTheAgentsAreDone() async throws {
        let activity = AIActivity()
        let (_, work) = try await agent("Antwort", on: activity)
        var verdict: AIGuardVerdict?
        Task {
            var input = order()
            verdict = await BusyAgentsGuard().decide(&input, activity: activity)
        }
        try await waitUntil("AgentSteps fragt") { activity.question != nil }
        work.end()
        try await waitUntil("die Frage erledigt sich") { verdict != nil }
        #expect(activity.question == nil)
        #expect(verdict == .wait(AIStartCondition(inLine: true)))
    }

    // MARK: The line

    @Test func theLineStartsOneOrderAfterTheOther() async throws {
        let activity = AIActivity()
        let (essay, essayWork) = try await agent("Essay", on: activity)
        let condition = AIStartCondition(ended: [essay.id], inLine: true)
        let first = Work()
        var secondStarted = false
        activity.enqueue(order("Erste"), condition: condition, removed: nil) { _ in
            await activity.track("Erste Aufgabe", symbol: "sparkles") {
                while !first.isDone { try? await Task.sleep(for: .milliseconds(15)) }
            }
        }
        activity.enqueue(order("Zweite"), condition: condition, removed: nil) { _ in secondStarted = true }
        #expect(activity.waiting.map(\.input.title) == ["Erste", "Zweite"])
        essayWork.end()
        try await waitUntil("die erste Aufgabe arbeitet") { activity.jobs.contains { $0.title == "Erste Aufgabe" } }
        #expect(!secondStarted)
        #expect(activity.reason(try #require(activity.waiting.first)) == "wartet auf die Aufgabe davor")
        first.end()
        try await waitUntil("die zweite Aufgabe beginnt") { secondStarted }
    }

    @Test func aWaitingOrderStartsNowOrIsDroppedWithItsTextBack() async throws {
        let activity = AIActivity()
        let (essay, work) = try await agent("Essay", on: activity)
        let condition = AIStartCondition(ended: [essay.id], inLine: true)
        var dropped = false
        var started = false
        activity.enqueue(order("Verwerfen"), condition: condition, removed: { dropped = true }) { _ in Issue.record("Verworfenes lief") }
        activity.enqueue(order("Sofort"), condition: condition, removed: nil) { _ in started = true }
        activity.removeWaiting(try #require(activity.waiting.first { $0.input.title == "Verwerfen" }).id)
        #expect(dropped)
        activity.startWaitingNow(try #require(activity.waiting.first { $0.input.title == "Sofort" }).id)
        try await waitUntil("die Aufgabe beginnt sofort") { started }
        #expect(activity.waiting.isEmpty)
        #expect(essay.isActive)
        work.end()
    }

    @Test func agentsSeeWaitingOrdersInTheList() async throws {
        let activity = h.app.aiActivity
        let title = "Essay \(UUID().uuidString)"
        let (essay, work) = try await agent(title, on: activity)
        let waitingTitle = "Wartet \(UUID().uuidString)"
        activity.enqueue(AIInput(text: "x", title: waitingTitle, origin: .chat), condition: AIStartCondition(ended: [essay.id], inLine: true),
                         removed: nil) { _ in }
        let waiting = try #require(try await h.call("agents.activity.list")["waiting"]?.arrayValue)
        let entry = try #require(waiting.first { $0["title"]?.stringValue == waitingTitle })
        #expect(entry["source"]?.stringValue == "Chat")
        #expect(entry["reason"]?.stringValue == "wartet auf „\(title)“")
        activity.removeWaiting(try #require(activity.waiting.first { $0.input.title == waitingTitle }).id)
        work.end()
    }
}
}
