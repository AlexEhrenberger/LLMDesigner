import Foundation
import Testing
import LLMDProtocol
@testable import LLMDesigner

extension ActionSuites {
    /// The agents' terminal and the orchestrator: numbered agents, the order line, the orchestrator's format, its
    /// prompts' parsing and a whole course against `FakeLLMServer`: thinking, proposed criteria the person confirms,
    /// an agent, a failed check, the stop after the last round, one more round allowed, the passed check.
    @Suite("Orchestrator")
    @MainActor
    struct OrchestratorTests {
        let h = ActionHarness()

        private var center: AgentCenter { h.app.agents }

        private func prepare() {
            h.app.actionRegistryOverride = h.registry
            center.isHalted = false
            center.personUsesModelOverride = false
            center.sleeper = { Issue.record("Der Mac darf in diesem Test nicht schlafen.") }
            center.notify = { _, _ in }
        }

        private func finish() {
            h.app.actionRegistryOverride = nil
            center.personUsesModelOverride = nil
            center.cancelSleep()
        }

        @discardableResult
        private func waitFor(_ id: UUID, timeout: TimeInterval = 30, _ condition: (AgentRun) -> Bool) async throws -> AgentRun {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if let run = center.run(id), condition(run) { return run }
                try await Task.sleep(for: .milliseconds(40))
            }
            let run = center.run(id)
            Issue.record("Der Lauf kam nicht an: \(run?.state.rawValue ?? "weg") – \(run?.log.suffix(10).map(\.text).joined(separator: " | ") ?? "")")
            throw CancellationError()
        }

        // MARK: Numbers

        @Test func agentsGetTheLowestFreeNumber() {
            let activity = AIActivity()
            #expect(activity.freeNumber() == 1)
            let first = activity.reserveNumber()
            let second = activity.reserveNumber()
            #expect(first == 1 && second == 2, "reservierte Nummern sind vergeben, bis ihr Agent startet")
            #expect(activity.freeNumber() == 3)
            let job = AIJob(title: "Test", symbol: "cpu", isSingleRequest: false)
            job.number = 4
            #expect(job.agentLabel == "Agent 4")
            job.isOrchestrator = true
            #expect(job.agentLabel == "Orchestrator")
        }

        // MARK: Format

        @Test func anOrchestratorIsATaskWithItsKindCriteriaAndRounds() throws {
            var task = AgentTask.orchestrator(title: "Lernkurs", goal: "Ein Kurs aus einer Recherche", criteria: ["Mindestens 10 Karten"], rounds: 42)
            task.criteria.append(AgentCriterion(text: "Vorgeschlagen", origin: .orchestrator))
            #expect(task.maxRounds == AgentTask.roundRange.upperBound, "die Runden bleiben in ihrem Bereich")
            #expect(task.confirmedCriteria == ["Mindestens 10 Karten"], "Vorschläge zählen erst mit dem Ja der Person")

            let data = try JSONEncoder().encode(task)
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(json["art"] as? String == "orchestrator")
            #expect(json["runden"] as? Int == 10)
            let criteria = try #require(json["kriterien"] as? [[String: Any]])
            #expect(criteria.map { $0["herkunft"] as? String } == ["person", "orchestrator"])
            #expect(criteria.map { $0["bestaetigt"] as? Bool } == [true, false])
            let back = try JSONDecoder().decode(AgentTask.self, from: data)
            #expect(back.isOrchestrator && back.criteria == task.criteria && back.maxRounds == 10)

            // An older task without the new keys is a task with steps.
            let old = #"{"id":"\#(UUID().uuidString)","titel":"Alt","ziel":"","schritte":[]}"#
            let plain = try JSONDecoder().decode(AgentTask.self, from: Data(old.utf8))
            #expect(plain.kind == .task && plain.criteria.isEmpty && plain.maxRounds == AgentTask.defaultRounds)

            // Its run keeps the course; unconfirmed criteria wait as a proposal.
            let run = AgentRun(task: task, trigger: .terminal)
            #expect(run.isOrchestrator && run.agentLabel == "Orchestrator")
            #expect(run.orchestration?.criteria == ["Mindestens 10 Karten"])
            #expect(run.orchestration?.proposal == ["Vorgeschlagen"])
            #expect(run.orchestration?.maxRounds == 10)
            let decoded = try JSONDecoder().decode(AgentRun.self, from: JSONEncoder().encode(run))
            #expect(decoded.orchestration == run.orchestration)
        }

        // MARK: Prompts

        @Test func thePlanAndTheCheckAreReadForgivingly() {
            let plan = OrchestratorPrompts.parsePlan("""
            Hier ist mein Plan: {"ueberlegung":"Erst Text, dann Folien.","kriterienVorschlag":["Hat 5 Folien",""],
            "agenten":[{"titel":"Text","auftrag":"Schreib den Text","werkzeuge":["writer.core","zauberei"],"welle":1,"nachdenken":false},
            {"titel":"","auftrag":"Mach Folien aus dem Text","werkzeuge":[],"welle":0},{"titel":"Leer","auftrag":""}],}
            """, round: 1)
            #expect(plan.thinking == "Erst Text, dann Folien.")
            #expect(plan.criteria == ["Hat 5 Folien"])
            #expect(plan.assignments.count == 2, "ein Auftrag ohne Text fällt weg")
            #expect(plan.assignments[0].tools == ["writer.core"], "unbekannte Werkzeuge fallen weg")
            #expect(plan.assignments[1].tools == ["writer.core"] && plan.assignments[1].wave == 1)
            #expect(plan.assignments[1].title.hasPrefix("Mach Folien"))

            let check = OrchestratorPrompts.parseCheck(#"{"urteile":[{"nr":2,"erfuellt":true,"begruendung":"ja"}],"zusammenfassung":"halb","nachbessern":[]}"#,
                                                       criteria: ["A", "B"], round: 1)
            #expect(check.check.verdicts.map(\.met) == [false, true], "ein Kriterium ohne Urteil gilt als nicht erfüllt")
            #expect(!check.check.allMet)
            #expect(check.fixes.isEmpty)
            let fix = OrchestratorPrompts.fallbackFix(open: ["A"], tools: ["writer.core", "writer.core", "presenter.core", "notes.core"])
            #expect(fix.tools == ["writer.core", "presenter.core"])
            #expect(fix.instruction.contains("A"))
        }

        // MARK: The order line

        @Test func theOrderLineKnowsTheOrchestratorAndTheYes() {
            #expect(AgentConsole.orchestratorGoal(in: "orchestrator: Ein Lernkurs") == "Ein Lernkurs")
            #expect(AgentConsole.orchestratorGoal(in: "/orchestrator Ein Lernkurs") == "Ein Lernkurs")
            #expect(AgentConsole.orchestratorGoal(in: "Schreib einen Aufsatz") == nil)
            #expect(AgentConsole.orchestratorGoal(in: "orchestrator:") == nil)
            #expect(AgentConsole.confirms("Ja") && AgentConsole.confirms(" ja, abbrechen "))
            #expect(!AgentConsole.confirms("nein"))
            let console = AgentConsole()
            console.add(.order, "Schreib was")
            console.add(.plan, "1. Schritt")
            console.add(.reply, "Mach ich")
            #expect(console.history.map(\.person) == [true, false], "der Planer liest nur Aufträge und Antworten")
        }

        @Test func anOrderFromTheTerminalStartsAnAgentAtOnce() async throws {
            prepare()
            defer { finish() }
            let title = "Terminal \(UUID().uuidString.prefix(6))"
            let server = try FakeLLMServer(script: [
                .tools([("writer_doc_create", #"{"title":"\#(title)","markdown":"Text"}"#)]),
                .tools([("schritt_fertig", #"{"ergebnis":"Dokument \#(title) angelegt"}"#)]),
            ])
            server.completions = [#"{"absicht":"entwurf","titel":"\#(title)","ziel":"Ein Text","schritte":[{"titel":"Schreiben","auftrag":"Lege ein Dokument an.","werkzeuge":["writer.core"]}],"zeitplan":{"art":"manuell"},"ruhezustand":false,"antwort":"Ich schreibe den Text."}"#]
            let old = h.app.endpoint
            h.app.endpoint = server.endpoint
            await h.app.refreshModels()
            defer {
                h.app.endpoint = old
                server.stop()
            }
            await h.app.runAgentConsoleOrder("Schreib mir einen kurzen Text")
            let console = center.console
            #expect(console.entries.contains { $0.kind == .order && $0.text == "Schreib mir einen kurzen Text" })
            #expect(console.entries.contains { $0.kind == .plan && $0.text.hasPrefix("1. Schreiben") })
            let started = try #require(console.entries.last { $0.kind == .started })
            guard case .run(let runID)? = started.target else { Issue.record("Kein Lauf gestartet: \(started.text)"); return }
            let run = try await waitFor(runID) { $0.state.isOver }
            #expect(run.state == .finished, "\(run.error ?? "")")
            #expect(run.trigger == .terminal)
            #expect(run.agentNumber != nil, "der Lauf hat eine Nummer")
            #expect(run.log.contains { $0.text.hasPrefix("Agent \(run.agentNumber ?? 0) übernimmt") })
            #expect(h.app.agentProtocolLines().contains { $0.runID == runID && $0.agent == run.agentLabel }, "das Protokoll nennt den Agenten")
            let system = server.seenCompletions.first?["messages"]?.arrayValue?.first?["content"]?.stringValue ?? ""
            #expect(system.contains("startet sofort"), "der Planer fragt im Terminal nicht nach")
            try await h.call("agents.task.delete", ["task": .string(run.taskID.uuidString)])
        }

        // MARK: A whole course

        @Test func anOrchestratorPlansAsksChecksStopsAndGoesOnUntilItsCriteriaHold() async throws {
            prepare()
            defer { finish() }
            let title = "Orchestriert \(UUID().uuidString.prefix(6))"
            let server = try FakeLLMServer(script: [
                // Agent 1 writes the document, agent 2 (the improvement) only reports.
                .tools([("writer_doc_create", #"{"title":"\#(title)","markdown":"Kurzer Text"}"#)]),
                .tools([("schritt_fertig", #"{"ergebnis":"Dokument \#(title) angelegt"}"#)]),
                .tools([("schritt_fertig", #"{"ergebnis":"Text verlängert"}"#)]),
            ])
            let checks = Counter()
            server.respond = { request in
                let system = request["messages"]?.arrayValue?.first?["content"]?.stringValue ?? ""
                if system.contains("prüfst") {
                    // The first check fails and plans an improvement; the second passes.
                    if checks.next() == 1 {
                        return #"{"urteile":[{"nr":1,"erfuellt":true,"begruendung":"da"},{"nr":2,"erfuellt":false,"begruendung":"zu kurz"}],"zusammenfassung":"Zu kurz.","nachbessern":[{"titel":"Verlängern","auftrag":"Verlängere den Text.","werkzeuge":["writer.core"],"welle":1,"nachdenken":false}]}"#
                    }
                    return #"{"urteile":[{"nr":1,"erfuellt":true,"begruendung":"da"},{"nr":2,"erfuellt":true,"begruendung":"lang genug"}],"zusammenfassung":"Erreicht.","nachbessern":[]}"#
                }
                return #"{"ueberlegung":"Ein Agent schreibt den Text.","kriterienVorschlag":["Der Text ist lang genug"],"agenten":[{"titel":"Text schreiben","auftrag":"Lege ein Dokument an und schreibe den Text.","werkzeuge":["writer.core"],"welle":1,"nachdenken":false}]}"#
            }
            let old = h.app.endpoint
            h.app.endpoint = server.endpoint
            await h.app.refreshModels()
            defer {
                h.app.endpoint = old
                server.stop()
            }

            let created = try await h.call("agents.orchestrator.create", ["title": .string(title), "goal": "Ein Text über Wolken",
                                                                          "criteria": ["Es gibt ein Dokument"], "rounds": 1, "branch": false])
            #expect(created["kind"] == "orchestrator")
            #expect(created["criteria"] == ["Es gibt ein Dokument"], "die Kriterien der Person gelten sofort")
            let taskID = try #require(created["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
            let run = try h.app.enqueueAgentRun(taskID, trigger: .person)

            // It thinks and proposes a criterion; nothing goes on until the person answers.
            let asking = try await waitFor(run.id) { $0.state == .asking }
            #expect(h.app.aiActivity.jobs.contains { $0.agentRunID == run.id && $0.isOrchestrator }, "das Maskottchen wird orange")
            #expect(asking.orchestration?.proposal == ["Der Text ist lang genug"])
            #expect(asking.orchestration?.thinking == "Ein Agent schreibt den Text.")
            #expect(center.openProposals.contains { $0.id == run.id })
            #expect(center.console.criteriaOffer == run.id)
            #expect(center.agents(of: run.id).isEmpty, "ohne Antwort arbeitet kein Agent")
            center.answerCriteria(run.id, accepted: ["Der Text ist lang genug"])

            // The agent works, the check fails, the round was the last: it stops and waits.
            let stuck = try await waitFor(run.id) { $0.orchestration?.phase == .stuck }
            #expect(stuck.state == .paused)
            #expect(stuck.orchestration?.criteria == ["Es gibt ein Dokument", "Der Text ist lang genug"])
            #expect(stuck.orchestration?.checks.first?.allMet == false)
            #expect(stuck.pauseReason?.contains("Der Text ist lang genug") == true)
            let first = try #require(center.agents(of: run.id).first)
            #expect(first.parentID == run.id && first.agentNumber != nil)
            #expect(first.state == .finished)
            #expect(stuck.results.contains { $0.title == title }, "was der Agent anlegt, gehört dem Orchestrator")
            #expect(stuck.steps.first?.title.hasPrefix("Agent \(first.agentNumber ?? 0):") == true)
            // The confirmed proposal stays with the orchestrator; the next run doesn't ask again.
            #expect(center.task(taskID)?.criteria.contains { $0.text == "Der Text ist lang genug" && $0.origin == .orchestrator && $0.confirmed } == true)

            // One more round: the improvement works, the check passes.
            h.app.resumeAgentRun(run.id)
            let done = try await waitFor(run.id) { $0.state.isOver }
            #expect(done.state == .finished, "\(done.error ?? "")")
            #expect(done.orchestration?.phase == .done)
            #expect(done.orchestration?.round == 2 && done.orchestration?.maxRounds == 2)
            #expect(done.orchestration?.lastCheck?.allMet == true)
            #expect(center.agents(of: run.id).count == 2)
            #expect(done.steps.count == 2 && done.steps.allSatisfy { $0.state == .done })
            // What the check read: the document's text, framed as data.
            let checkRequest = server.seenCompletions.last?["messages"]?.arrayValue?.last?["content"]?.stringValue ?? ""
            #expect(checkRequest.contains("Kurzer Text") && checkRequest.contains("----- Anfang von"))
            // The second agent knew what the first did.
            let secondGoal = center.agents(of: run.id).last?.goal ?? ""
            #expect(secondGoal.contains("Dokument \(title) angelegt"))
            #expect(h.app.agentProtocolLines().contains { $0.runID == run.id && $0.agent == "Orchestrator" })

            let summary = try await h.call("agents.run.read", ["id": .string(run.id.uuidString)])
            #expect(summary["run"]?["agent"] == "Orchestrator")
            try await h.call("agents.task.delete", ["task": .string(taskID.uuidString)])
        }

        @Test func criteriaFromAChatWaitForThePerson() async throws {
            prepare()
            defer { finish() }
            #expect(await h.errorCode("agents.orchestrator.create", ["title": "X", "goal": "Y"], channel: .agent) == RPCError.deniedCode, "Agenten legen keine Orchestratoren an")
            #expect(await h.errorCode("agents.orchestrator.create", ["title": "X", "goal": "  "]) == RPCError.invalidParamsCode)
            let foreign = try await h.call("agents.orchestrator.create", ["title": .string("Vom Chat \(UUID().uuidString.prefix(4))"), "goal": "Etwas",
                                                                          "criteria": ["Alles ist gut"]], channel: .chat)
            #expect(foreign["origin"] == "fremd")
            #expect(foreign["criteria"] == [], "die Kriterien eines Chats gelten noch nicht")
            let task = try #require(center.task(UUID(uuidString: foreign["id"]!.stringValue!)!))
            #expect(task.options.approval == .ask)
            #expect(AgentRun(task: task, trigger: .chat).orchestration?.proposal == ["Alles ist gut"], "sie warten als Vorschlag auf die Person")
            try await h.call("agents.task.delete", ["task": .string(task.id.uuidString)])
        }
    }
}

/// Counts calls from the fake server's thread.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.withLock {
            value += 1
            return value
        }
    }
}
