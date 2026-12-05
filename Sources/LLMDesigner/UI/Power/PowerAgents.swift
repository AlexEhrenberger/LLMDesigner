import SwiftUI

/// AgentSteps in the power access: questions and the running task on top, then one big terminal over the whole
/// height, divided by a line: above it what the agents do (mascot, agents, the log), below it the orders for them.
struct PowerAgents: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let center = app.agents
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                if center.isHalted {
                    HStack {
                        Label("Alle Agenten angehalten", systemImage: "pause.circle.fill").foregroundStyle(Theme.warning)
                        Spacer()
                        Button("Weiter") { center.isHalted = false }.controlSize(.small)
                    }
                    .font(.system(size: 12))
                }
                if let sleepAt = center.sleepAt {
                    HStack {
                        Label("Ruhezustand um \(sleepAt.formatted(date: .omitted, time: .standard))", systemImage: "moon.zzz.fill").foregroundStyle(Theme.accent)
                        Spacer()
                        Button("Wach bleiben") { center.cancelSleep() }.controlSize(.small)
                    }
                    .font(.system(size: 12))
                }
                ForEach(center.openQuestions) { run in
                    if let question = run.question {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(run.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                            AgentQuestionCard(runID: run.id, question: question, compact: true)
                        }
                    }
                }
                // An orchestrator at work shows in orange, with its criteria and agents; its proposals are answered here.
                ForEach(center.openProposals.filter { $0.id != center.activeRunID }) { run in
                    OrchestratorStatusCard(runID: run.id, compact: true)
                }
                if let run = center.activeOrchestrator {
                    OrchestratorStatusCard(runID: run.id, compact: true)
                } else if let run = center.activeRun {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(run.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        AgentRunStatus(runID: run.id, compact: true)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.035)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            // The start page's terminal, as big as the panel: the agents and their log above the line, orders below.
            GeometryReader { geometry in
                AgentConsoleBox(compact: true, showsProtocol: true, consoleHeight: max(150, geometry.size.height * 0.42))
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            footer
        }
    }

    private var footer: some View {
        let center = app.agents
        return HStack(spacing: 8) {
            Spacer(minLength: 0)
            IconButton(systemName: center.isHalted ? "play.fill" : "pause.fill", help: center.isHalted ? "Agenten weiterlaufen lassen" : "Alle Agenten anhalten", size: 11, frameSize: 26) {
                center.isHalted.toggle()
            }
            Button("Dashboard") { app.openAgentSteps() }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Theme.elevated)
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}
