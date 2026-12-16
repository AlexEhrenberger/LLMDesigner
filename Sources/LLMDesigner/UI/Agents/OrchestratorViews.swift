import SwiftUI

/// An orchestrator in AgentSteps: its goal, its acceptance criteria (the person's and the confirmed proposals), how
/// many rounds it may take, and its runs. It plans its agents itself, so there are no building blocks.
struct OrchestratorEditor: View {
    @Environment(AppModel.self) private var app
    let taskID: UUID
    @State private var newCriterion = ""
    @State private var confirmDelete = false
    @State private var message: String?

    private var center: AgentCenter { app.agents }

    var body: some View {
        if let task = center.task(taskID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(task)
                    if let message {
                        Text(message).font(.system(size: 12)).foregroundStyle(Theme.danger).textSelection(.enabled)
                    }
                    if task.origin == .foreign {
                        Label("Diesen Orchestrator hat ein Chat oder ein MCP-Client angelegt. Seine Agenten gelten als fremd und fragen vor jeder Änderung.", systemImage: "exclamationmark.shield")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    StudioCard(title: "Ziel", symbol: "target") {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Was soll am Ende vorliegen? Der Orchestrator überlegt selbst, welche Agenten er dafür braucht.", text: binding(\.goal), axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                                .lineLimit(3...10)
                            Text("Beispiel: „Recherchiere die Photosynthese und mach daraus einen Lernkurs mit Karteikarten.“")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    criteriaCard(task)
                    StudioCard(title: "Runden", symbol: "arrow.triangle.2.circlepath") {
                        VStack(alignment: .leading, spacing: 6) {
                            Stepper(value: binding(\.maxRounds), in: AgentTask.roundRange) {
                                Text("Höchstens \(task.maxRounds) \(task.maxRounds == 1 ? "Runde" : "Runden")")
                                    .font(.system(size: 13))
                            }
                            .frame(maxWidth: 300, alignment: .leading)
                            Text("Eine Runde: Agenten arbeiten, dann prüft der Orchestrator die Kriterien. Sind sie danach noch offen, hält er an und fragt dich, ob er weitermachen soll.")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    StudioCard(title: "Optionen", symbol: "slider.horizontal.3") {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker("Ohne Rückfrage", selection: binding(\.options.approval)) {
                                ForEach(ChatToolApproval.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .frame(maxWidth: 420)
                            .disabled(task.origin == .foreign)
                            Toggle("Auf einem eigenen Git-Branch, ein Commit pro Agent", isOn: binding(\.options.usesBranch))
                            Text(app.agentsWorkInParallel
                                 ? "Mit CometAPI arbeiten Agenten derselben Welle gleichzeitig (höchstens \(AppModel.parallelAgents))."
                                 : "Mit einem Modell auf diesem Mac arbeiten die Agenten nacheinander. Mit CometAPI arbeiten Agenten derselben Welle gleichzeitig.")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    runsCard
                }
                .padding(18)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .confirmationDialog("„\(task.title)“ in den Papierkorb legen?", isPresented: $confirmDelete) {
                Button("In den Papierkorb", role: .destructive) {
                    do { try app.deleteAgentTask(taskID) } catch { message = error.localizedDescription }
                }
            } message: {
                Text("Der Orchestrator kommt aus dem Papierkorb zurück, solange er nicht geleert ist. Seine Läufe und Commits bleiben.")
            }
        } else {
            StudioEmptyState(symbol: "questionmark.square.dashed", title: "Orchestrator nicht gefunden", text: "Er wurde gelöscht oder kommt aus einer anderen Bibliothek.")
        }
    }

    private func header(_ task: AgentTask) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: AgentTask.orchestratorSymbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AgentAvatar.orchestratorColor)
            TextField("Titel", text: binding(\.title))
                .textFieldStyle(.plain)
                .font(.system(size: 20, weight: .semibold))
            Spacer(minLength: 8)
            if center.isActive(taskID) {
                Tag(text: "am Werk", color: AgentAvatar.orchestratorColor)
            }
            Button {
                do {
                    let run = try app.enqueueAgentRun(taskID, trigger: .person)
                    center.selection = .run(run.id)
                    message = nil
                } catch {
                    message = error.localizedDescription
                }
            } label: {
                Label("Orchestrator starten", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(AgentAvatar.orchestratorColor)
            .disabled(center.isActive(taskID) || task.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            IconButton(systemName: "trash", help: "Orchestrator löschen", size: 13, frameSize: 28) { confirmDelete = true }
        }
    }

    private func criteriaCard(_ task: AgentTask) -> some View {
        StudioCard(title: "Akzeptanzkriterien", symbol: "checkmark.seal") {
            VStack(alignment: .leading, spacing: 8) {
                if task.criteria.isEmpty {
                    Text("Noch keine. Der Orchestrator schlägt beim Start eigene vor; sie gelten erst, wenn du sie übernimmst.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(task.criteria.enumerated()), id: \.element.id) { index, criterion in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(AgentAvatar.orchestratorColor)
                        TextField("Kriterium", text: criterionBinding(criterion.id), axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                        if criterion.origin == .orchestrator {
                            Tag(text: "vom Orchestrator", color: AgentAvatar.orchestratorColor)
                                .help("Vom Orchestrator vorgeschlagen und von dir übernommen")
                        }
                        IconButton(systemName: "minus.circle", help: "Kriterium entfernen", size: 12, frameSize: 22) {
                            center.tasks.update(taskID) { task in task.criteria.removeAll { $0.id == criterion.id } }
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Neues Kriterium, z. B. „Mindestens 1 000 Wörter“ oder „Jede Folie hat höchstens fünf Punkte“", text: $newCriterion)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addCriterion)
                    Button("Hinzufügen", action: addCriterion)
                        .disabled(newCriterion.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .controlSize(.small)
            }
        }
    }

    private var runsCard: some View {
        let runs = center.runs(of: taskID).filter { $0.parentID == nil }
        return StudioCard(title: "Läufe", symbol: "clock.arrow.circlepath") {
            if runs.isEmpty {
                Text("Noch kein Lauf.").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
            } else {
                VStack(spacing: 2) {
                    ForEach(runs.prefix(8)) { run in
                        let checked = run.orchestration?.lastCheck.map { "\($0.verdicts.filter(\.met).count)/\($0.verdicts.count) Kriterien" }
                        StudioListRow(symbol: AgentStyle.symbol(run.state), color: AgentStyle.color(run.state),
                                      title: (run.startedAt ?? run.queuedAt).formatted(date: .abbreviated, time: .shortened),
                                      subtitle: [run.state.label, run.orchestration.map { "Runde \($0.round)" }, checked].compactMap { $0 }.joined(separator: " · "),
                                      trailing: run.shortID, isSelected: false) {
                            center.selection = .run(run.id)
                        }
                    }
                }
            }
        }
    }

    private func addCriterion() {
        let text = newCriterion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        center.tasks.update(taskID) { $0.criteria.append(AgentCriterion(text: text, origin: .person)) }
        newCriterion = ""
    }

    private func criterionBinding(_ id: UUID) -> Binding<String> {
        Binding {
            center.task(taskID)?.criteria.first { $0.id == id }?.text ?? ""
        } set: { value in
            center.tasks.update(taskID) { task in
                guard let index = task.criteria.firstIndex(where: { $0.id == id }) else { return }
                task.criteria[index].text = value
            }
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<AgentTask, Value>) -> Binding<Value> {
        Binding {
            center.task(taskID)?[keyPath: path] ?? AgentTask(title: "")[keyPath: path]
        } set: { value in
            center.tasks.update(taskID) { $0[keyPath: path] = value }
        }
    }
}

/// What an orchestrator's run does: its phase and round, its criteria with the last verdicts, its agents, and the
/// criteria it proposes, which the person takes or leaves here. Orange like its mascot, so it is clear at a glance
/// that an orchestrator is at work. In the power access, the overview and the run's page.
struct OrchestratorStatusCard: View {
    @Environment(AppModel.self) private var app
    let runID: UUID
    var compact = false
    /// The proposals the person ticked; all at first.
    @State private var declined: Set<String> = []

    var body: some View {
        if let run = app.agents.run(runID), let course = run.orchestration {
            VStack(alignment: .leading, spacing: compact ? 7 : 10) {
                HStack(spacing: 8) {
                    TimelineView(.periodic(from: .now, by: 0.12)) { context in
                        AgentAvatar(mood: run.state == .running ? .working : (run.state == .asking ? .asking : (run.state.isActive ? .paused : .idle)),
                                    frame: Int(context.date.timeIntervalSinceReferenceDate / 0.12), orchestrator: true)
                    }
                    .frame(width: compact ? 26 : 34, height: compact ? 26 : 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(run.state.isActive ? "Orchestrator am Werk" : "Orchestrator · \(run.state.label)")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(AgentAvatar.orchestratorColor)
                            .textCase(.uppercase)
                        Text(run.title)
                            .font(.system(size: compact ? 12.5 : 14, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Text("Runde \(course.round)/\(course.maxRounds)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                }
                Label(run.state == .paused && course.phase != .stuck ? "angehalten" : course.phase.label, systemImage: phaseSymbol(course.phase))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(course.phase == .stuck || course.phase == .criteria ? Theme.warning : Theme.textSecondary)
                if let thinking = course.thinking, !thinking.isEmpty, !compact {
                    Text(thinking)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let proposal = course.proposal, run.state == .asking {
                    proposalBox(proposal)
                }
                if !course.criteria.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Akzeptanzkriterien").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                        ForEach(Array(course.criteria.enumerated()), id: \.offset) { _, criterion in
                            let met = course.isMet(criterion)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: met == true ? "checkmark.circle.fill" : (met == false ? "xmark.circle" : "circle"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(met == true ? Theme.success : (met == false ? Theme.danger : Theme.textTertiary))
                                Text(criterion)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(compact ? 2 : nil)
                                    .fixedSize(horizontal: false, vertical: !compact)
                            }
                        }
                    }
                }
                let children = app.agents.agents(of: runID)
                if !children.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Agenten").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                        ForEach(children) { child in
                            Button {
                                app.openAgentSteps(.run(child.id))
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: AgentStyle.symbol(child.state))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(AgentStyle.color(child.state))
                                        .frame(width: 14)
                                    if let label = child.agentLabel {
                                        Text(label)
                                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(AgentTerminalView.agentColor(label))
                                    }
                                    Text(child.title)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(child.state.label)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Diesen Agenten in AgentSteps zeigen")
                        }
                    }
                }
                if let check = course.lastCheck, !check.summary.isEmpty, !compact {
                    Text("Prüfung Runde \(check.round): \(check.summary)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if course.phase == .stuck, run.state == .paused {
                    HStack(spacing: 8) {
                        Button("Eine Runde weiter") { app.resumeAgentRun(runID) }
                            .buttonStyle(.borderedProminent)
                            .tint(AgentAvatar.orchestratorColor)
                        Button("Beenden") { app.cancelAgentRun(runID, reason: "Beenden beim festgefahrenen Orchestrator") }
                    }
                    .controlSize(.small)
                }
            }
            .padding(compact ? 10 : 14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AgentAvatar.orchestratorColor.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AgentAvatar.orchestratorColor.opacity(0.45)))
        }
    }

    private func proposalBox(_ proposal: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Der Orchestrator schlägt diese Kriterien vor. Sie gelten erst, wenn du sie übernimmst:")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(proposal, id: \.self) { text in
                Toggle(isOn: Binding {
                    !declined.contains(text)
                } set: { on in
                    if on { declined.remove(text) } else { declined.insert(text) }
                }) {
                    Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }
                .toggleStyle(.checkbox)
            }
            HStack(spacing: 8) {
                let chosen = proposal.filter { !declined.contains($0) }
                Button(chosen.count == proposal.count ? "Alle übernehmen" : "\(chosen.count) übernehmen") {
                    app.agents.answerCriteria(runID, accepted: chosen)
                    if app.agents.console.criteriaOffer == runID { app.agents.console.criteriaOffer = nil }
                }
                .buttonStyle(.borderedProminent)
                .tint(AgentAvatar.orchestratorColor)
                .disabled(chosen.isEmpty)
                Button("Ohne diese weiter") {
                    app.agents.answerCriteria(runID, accepted: [])
                    if app.agents.console.criteriaOffer == runID { app.agents.console.criteriaOffer = nil }
                }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.warning.opacity(0.1)))
    }

    private func phaseSymbol(_ phase: AgentOrchestration.Phase) -> String {
        switch phase {
        case .thinking: "brain"
        case .criteria: "hand.raised.fill"
        case .agents: "person.3.sequence.fill"
        case .checking: "checklist"
        case .stuck: "exclamationmark.triangle.fill"
        case .done: "checkmark.seal.fill"
        }
    }
}
