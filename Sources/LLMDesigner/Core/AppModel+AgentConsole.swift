import Foundation

/// The agents' terminal: an order typed in its lower half becomes a task whose agent starts at once. The planner
/// (`AgentPlanner`) makes the steps; a time in the words ("jeden Freitag um 17 Uhr") saves the task for then instead.
/// Steering words ("halt an", "weiter", "brich ab") act on the agents as in AgentSteps' chat. In orchestrator mode
/// the order is a goal for an orchestrator.
extension AppModel {
    /// The person pressed Return in the terminal. Like every input that asks a model, it passes the gate: while
    /// agents work, the person is asked whether to pause them, append the order or end the current one.
    func submitAgentConsole() {
        let console = agents.console
        let text = console.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !console.isWorking else { return }
        console.input = ""
        submitAgentOrder(text) { [weak self] in
            if self?.agents.console.input.isEmpty == true { self?.agents.console.input = text }
        }
    }

    /// An order for the agents from the terminal or the voice chat. `window` is where the gate asks; `tone` is how
    /// the planner's sentence to the person sounds (the voice chat's personality); `approval` how much the task it
    /// becomes may do without asking (nil: the task's default). `refused` gets the order back.
    func submitAgentOrder(_ text: String, window: AIWindow = .main, tone: String? = nil, approval: ChatToolApproval? = nil,
                          refused: (@MainActor () -> Void)? = nil) {
        let console = agents.console
        guard !text.isEmpty, !console.isWorking else { return }
        agents.loadIfNeeded()

        // A pending "brich ab" is answered without the model.
        if let runID = console.cancelOffer {
            console.cancelOffer = nil
            console.add(.order, text)
            if AgentConsole.confirms(text) {
                cancelAgentRun(runID, reason: "Bestätigung „\(text)“ im Agenten-Terminal")
                console.add(.info, "■ Abgebrochen. Was fertig ist, bleibt.")
            } else {
                console.add(.info, "Nicht abgebrochen.")
            }
            return
        }

        // An orchestrator waits for its criteria: "ja" or "nein" answers it, anything else is a new order.
        if console.criteriaOffer != nil, answerCriteriaFromConsole(text) { return }

        if let goal = AgentConsole.orchestratorGoal(in: text) ?? (console.mode == .orchestrator ? text : nil) {
            console.add(.order, text)
            startOrchestratorFromConsole(goal: goal, approval: approval)
            return
        }

        askAI("Terminal: „\(Self.shortTitle(text))“", symbol: "terminal", origin: .agentSteps, text: text, window: window,
              refused: refused) { [weak self] in
            await self?.runAgentConsoleOrder(text, tone: tone, approval: approval)
        }
    }

    /// Plans the order and starts it, or saves it for its time, or steers the agents.
    func runAgentConsoleOrder(_ text: String, tone: String? = nil, approval: ChatToolApproval? = nil) async {
        let console = agents.console
        let history = console.history
        console.add(.order, text)
        console.isWorking = true
        defer { console.isWorking = false }
        do {
            let reply = try await planAgentTask(history: history + [(true, text)], draft: nil, console: true, tone: tone)
            switch reply.intent {
            case .draft:
                guard let draft = reply.draft, !draft.steps.isEmpty else {
                    console.add(.reply, reply.text)
                    console.add(.error, "Daraus ist kein Plan geworden. Beschreibe den Auftrag etwas genauer.")
                    return
                }
                console.add(.reply, reply.text)
                startConsoleDraft(draft, approval: approval)
            case .pause:
                console.add(.reply, reply.text)
                if let id = agents.activeRunID { pauseAgentRun(id) } else { agents.isHalted = true }
                console.add(.info, "⏸ Angehalten. Tippe „weiter“, wenn es weitergehen soll.")
            case .resume:
                console.add(.reply, reply.text)
                agents.isHalted = false
                if let paused = agents.runs.records.first(where: { $0.state == .paused }) { resumeAgentRun(paused.id) }
                console.add(.info, "▶ Es geht weiter.")
            case .cancel:
                console.add(.reply, reply.text)
                if let id = agents.activeRunID, let run = agents.run(id) {
                    console.cancelOffer = id
                    console.add(.info, "„\(run.title)“ wirklich abbrechen? Tippe „ja“. Was fertig ist, bleibt.")
                } else {
                    console.add(.info, "Gerade arbeitet kein Lauf, den ich abbrechen könnte.")
                }
            case .none:
                console.add(.reply, reply.text)
            }
        } catch is CancellationError {
            agents.activityLog?.abort("terminal", "Planung des Auftrags abgebrochen (CancellationError)", details: ["Auftrag: " + ActivityLog.excerpt(text, limit: 400)])
            console.add(.info, "Abgebrochen.")
        } catch {
            agents.activityLog?.error("planer", "Planung des Auftrags fehlgeschlagen", details: ActivityLog.describe(error) + ["Auftrag: " + ActivityLog.excerpt(text, limit: 400)])
            console.add(.error, error.localizedDescription)
        }
    }

    /// Saves the planned task and starts it, unless the words gave it a time: then it waits for that.
    func startConsoleDraft(_ draft: AgentDraft, approval: ChatToolApproval? = nil) {
        let console = agents.console
        var planned = draft.task()
        if let approval { planned.options.approval = approval }
        let task = createAgentTask(planned)
        for (index, step) in task.steps.enumerated() {
            let tools = step.kind == .action ? (step.action ?? "") : (step.tools ?? []).joined(separator: ", ")
            console.add(.plan, "\(index + 1). \(step.title)\(tools.isEmpty ? "" : "  [\(tools)]")")
        }
        if let problem = task.steps.compactMap(\.problem).first {
            console.add(.error, "Nicht gestartet: \(problem) Öffne die Aufgabe in AgentSteps, um sie zu ergänzen.", target: .task(task.id))
            return
        }
        if task.schedule.isTimed {
            console.add(.started, "◷ Gespeichert für \(task.schedule.summary): „\(task.title)“", target: .task(task.id))
            return
        }
        do {
            let run = try enqueueAgentRun(task.id, trigger: .terminal)
            if let current = agents.run(run.id), let label = current.agentLabel, current.state == .running || agents.activeRunID == run.id {
                console.add(.started, "▶ \(label) startet „\(task.title)“", target: .run(run.id))
            } else {
                let ahead = agents.queued.firstIndex { $0.id == run.id }.map { $0 + 1 } ?? 1
                console.add(.started, "◴ „\(task.title)“ wartet in der Schlange (Platz \(ahead)); es läuft noch ein anderer Agent.", target: .run(run.id))
            }
        } catch {
            console.add(.error, error.localizedDescription, target: .task(task.id))
        }
    }
}
