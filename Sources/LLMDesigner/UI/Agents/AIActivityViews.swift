import SwiftUI

/// Colours and signs of agents, shared by AgentSteps and the terminal of the start page.
enum AIJobStyle {
    /// A spinner of braille dots, as terminals turn them.
    static let spinner = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]

    @MainActor
    static func color(_ job: AIJob) -> Color {
        switch job.state {
        case .running: job.isPaused ? Theme.warning : Theme.accent
        case .finished: Theme.success
        case .failed: Theme.danger
        case .stopped: Theme.textTertiary
        }
    }

    /// The sign at the start of a terminal line.
    @MainActor
    static func sign(_ job: AIJob, frame: Int) -> String {
        switch job.state {
        case .running: job.isPaused ? "‖" : spinner[frame % spinner.count]
        case .finished: "✓"
        case .failed: "✗"
        case .stopped: "■"
        }
    }

    @MainActor
    static func subtitle(_ job: AIJob) -> String {
        [job.subtitle, job.activity].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - AgentSteps

/// The list column's rows for models at work outside of runs, and those that ended lately.
struct AIJobListRows: View {
    @Environment(AppModel.self) private var app
    /// Ended ones instead of working ones.
    var ended = false

    var body: some View {
        let jobs = ended ? Array(app.aiActivity.ended.filter { $0.agentRunID == nil }.prefix(12)) : app.aiActivity.jobs.filter { $0.agentRunID == nil }
        ForEach(jobs) { job in
            TimelineView(.periodic(from: .now, by: 1)) { context in
                StudioListRow(symbol: job.isPaused ? "pause.fill" : job.symbol, color: AIJobStyle.color(job), title: job.title,
                              subtitle: AIJobStyle.subtitle(job),
                              trailing: ended ? job.endedAt?.formatted(date: .omitted, time: .shortened) : AIJob.clock(job.duration(now: context.date)),
                              isSelected: app.agents.selection == .activity(job.id)) {
                    app.agents.selection = .activity(job.id)
                }
            }
        }
    }
}

/// One model at work: what it is, what it does, and the buttons to pause, stop and open it.
struct AIJobDetailView: View {
    @Environment(AppModel.self) private var app
    let jobID: UUID

    var body: some View {
        ScrollView {
            if let job = app.aiActivity.job(jobID) {
                VStack(alignment: .leading, spacing: 14) {
                    header(job)
                    if job.isActive { AIJobControls(job: job) }
                    StudioCard(title: "Was er tut", symbol: "waveform.path.ecg") {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            VStack(alignment: .leading, spacing: 6) {
                                fact("Zustand", job.activity)
                                if let subtitle = job.subtitle { fact("Gerade", subtitle) }
                                fact("Begonnen", job.startedAt.formatted(date: .omitted, time: .standard))
                                fact(job.isActive ? "Läuft seit" : "Dauer", AIJob.clock(job.duration(now: context.date)))
                                fact("Anfragen ans Modell", "\(job.requests)")
                                if let model = job.model { fact("Modell", [model, job.provider?.label].compactMap { $0 }.joined(separator: " · ")) }
                                if let error = job.error { fact("Fehler", error) }
                            }
                        }
                    }
                    if job.isActive, !job.live.isEmpty {
                        StudioCard(title: "Schreibt gerade", symbol: "text.cursor") {
                            Text(job.live)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    StudioCard(title: "Gut zu wissen", symbol: "info.circle") {
                        Text("Pausieren hält den Agenten vor seiner nächsten Anfrage an das Modell an. Eine Antwort, die gerade erscheint, schreibt er noch zu Ende; eine Anfrage ohne Mitschreiben bricht er ab und stellt sie nach dem Fortsetzen neu. Stoppen beendet ihn; was er schon fertig hat, bleibt.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(18)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity)
            } else {
                Text("Dieser Agent ist gestoppt.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(24)
            }
        }
    }

    private func header(_ job: AIJob) -> some View {
        HStack(spacing: 12) {
            Image(systemName: job.symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(AIJobStyle.color(job))
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AIJobStyle.color(job).opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(job.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(job.isSingleRequest ? "Eine Anfrage an das Modell" : "Agent der App")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 150, alignment: .leading)
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
        }
    }
}

/// Pause or go on, stop, and open what the agent works on.
struct AIJobControls: View {
    @Environment(AppModel.self) private var app
    let job: AIJob

    var body: some View {
        HStack(spacing: 8) {
            if job.isPaused {
                Button { app.resumeAIJob(job.id) } label: { Label("Fortsetzen", systemImage: "play.fill") }
            } else {
                Button { app.pauseAIJob(job.id) } label: { Label("Pausieren", systemImage: "pause.fill") }
                    .disabled(!job.canPause)
                    .help(job.canPause ? "Hält vor der nächsten Anfrage an das Modell an." : "Eine einzelne Antwort, die gerade erscheint, lässt sich nur stoppen.")
            }
            Button(role: .destructive) { app.stopAIJob(job.id, reason: "Stoppen in der Agentenliste") } label: { Label("Stoppen", systemImage: "trash") }
            if job.canOpen {
                Button { app.openAIJob(job.id) } label: { Label("Öffnen", systemImage: "arrow.up.forward.square") }
            }
        }
        .font(.system(size: 12, weight: .medium))
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

/// The overview's card of models at work outside of runs.
struct AIJobsCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let jobs = app.aiActivity.jobs.filter { $0.agentRunID == nil }
        if !jobs.isEmpty || !app.aiActivity.waiting.isEmpty {
            StudioCard(title: "KI arbeitet", symbol: "sparkles") {
                VStack(spacing: 2) {
                    AIJobListRows()
                    if !app.aiActivity.waiting.isEmpty {
                        Text("Angehängt")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                            .textCase(.uppercase)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.top, 6)
                        AIWaitingRows()
                    }
                }
            }
        }
    }
}

// MARK: - Waiting orders

/// Orders the person appended while agents worked: what they are, what they wait for, and the buttons to start
/// them now or drop them (the text goes back into its input).
struct AIWaitingRows: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ForEach(app.aiActivity.waiting) { order in
            AIWaitingRow(order: order)
        }
    }
}

private struct AIWaitingRow: View {
    @Environment(AppModel.self) private var app
    let order: AIWaitingOrder
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: order.input.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.ink.opacity(0.06)))
            VStack(alignment: .leading, spacing: 1) {
                Text(order.input.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(order.input.origin.label) · \(app.aiActivity.reason(order))")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if hovering {
                AIWaitingButtons(order: order)
            } else {
                Image(systemName: "hourglass")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Jetzt starten") { app.startWaitingAIOrder(order.id) }
            Button("Verwerfen", role: .destructive) { app.removeWaitingAIOrder(order.id) }
        }
    }
}

/// Start now, or drop.
struct AIWaitingButtons: View {
    @Environment(AppModel.self) private var app
    let order: AIWaitingOrder
    var tint: Color = Theme.textSecondary

    var body: some View {
        HStack(spacing: 2) {
            button("play.fill", "Jetzt starten, ohne zu warten", tint) { app.startWaitingAIOrder(order.id) }
            button("trash", "Verwerfen; der Text kommt zurück ins Eingabefeld", Theme.danger) { app.removeWaitingAIOrder(order.id) }
        }
    }

    private func button(_ symbol: String, _ help: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 18)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.ink.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(help)
    }
}

/// Above a chat's composer: its answer waits for agents.
struct AIWaitingChatBar: View {
    @Environment(AppModel.self) private var app
    let chatID: UUID?

    var body: some View {
        if let chatID, let order = app.aiActivity.waiting.first(where: { $0.input.chatID == chatID }) {
            HStack(spacing: 8) {
                Image(systemName: "hourglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Die Antwort \(app.aiActivity.reason(order))")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                AIWaitingButtons(order: order)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent.opacity(0.25)))
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }
}
