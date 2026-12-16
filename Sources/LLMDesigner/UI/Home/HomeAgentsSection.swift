import SwiftUI

/// The start page's agents: the split terminal at the top of the page. Above the line, whether models are at work for
/// the app and what they do, with the animated mascot; a click on a line offers to pause, stop or show the agent in
/// AgentSteps. Below the line, the orders for the agents. The section folds away; whether it is open is kept in the library.
struct HomeAgentsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let jobs = app.aiActivity.jobs
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { app.homeAgentsOpen.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.textTertiary)
                            .rotationEffect(.degrees(app.homeAgentsOpen ? 90 : 0))
                        HomeSectionTitle(title: "Agenten")
                        Text(Self.summary(jobs, waiting: app.aiActivity.waiting.count))
                            .font(.system(size: 11.5))
                            .foregroundStyle(jobs.isEmpty ? Theme.textTertiary : Theme.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help(app.homeAgentsOpen ? "Terminal der Agenten einklappen" : "Terminal der Agenten ausklappen")
                Spacer()
                VoiceChatButton()
                Button("AgentSteps") { app.openAgentSteps() }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))
                    .help("Alle Agenten, Aufgaben und Läufe")
            }
            if app.homeAgentsOpen {
                AgentConsoleBox()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    static func summary(_ jobs: [AIJob], waiting: Int = 0) -> String {
        guard !jobs.isEmpty || waiting > 0 else { return "keiner arbeitet" }
        let paused = jobs.filter(\.isPaused).count
        let working = jobs.count - paused
        var parts: [String] = []
        if working > 0 { parts.append(working == 1 ? "1 arbeitet" : "\(working) arbeiten") }
        if paused > 0 { parts.append("\(paused) pausiert") }
        if waiting > 0 { parts.append(waiting == 1 ? "1 Aufgabe wartet" : "\(waiting) Aufgaben warten") }
        return parts.joined(separator: " · ")
    }
}

/// The agents' terminal: the mascot on the left, one line per agent on the right, the newest at the bottom. On the
/// start page and, narrow (`compact`), in AgentSteps of the power access.
struct AgentsTerminal: View {
    @Environment(AppModel.self) private var app
    /// The narrow form of the power access: a smaller mascot, what an agent does on a line of its own.
    var compact = false
    /// Part of the split console (`AgentConsoleBox`), which draws the terminal's frame around both halves.
    var embedded = false
    @State private var selected: UUID?
    private static let tick = 0.12

    /// More than this goes to AgentSteps.
    private var shownLines: Int { compact ? 4 : 6 }

    var body: some View {
        let jobs = app.aiActivity.jobs
        let mood: AgentAvatar.Mood = jobs.isEmpty ? .idle : (jobs.allSatisfy(\.isPaused) ? .paused : .working)
        let orchestrating = jobs.contains(where: \.isOrchestrator)
        TimelineView(.periodic(from: .now, by: Self.tick)) { context in
            let frame = Int(context.date.timeIntervalSinceReferenceDate / Self.tick)
            HStack(alignment: .top, spacing: compact ? 10 : 14) {
                AgentAvatar(mood: mood, frame: frame, orchestrator: orchestrating)
                    .frame(width: compact ? 40 : 64, height: compact ? 40 : 64)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(prompt(jobs))
                        .foregroundStyle(AgentTerminalView.dim)
                        .lineLimit(1)
                        .padding(.bottom, 2)
                    if jobs.isEmpty && app.aiActivity.waiting.isEmpty {
                        idleLines(now: context.date)
                    } else {
                        ForEach(jobs.suffix(shownLines)) { job in
                            HomeAgentLine(job: job, frame: frame, now: context.date, compact: compact, isSelected: selected == job.id) {
                                selected = selected == job.id ? nil : job.id
                            }
                        }
                        if jobs.count > shownLines {
                            Text("  … und \(jobs.count - shownLines) weitere in AgentSteps")
                                .foregroundStyle(AgentTerminalView.dim)
                        }
                        // Orders appended while agents work: they start by themselves, in turn.
                        ForEach(app.aiActivity.waiting.prefix(3)) { order in
                            HomeWaitingLine(order: order, frame: frame, compact: compact)
                        }
                        if app.aiActivity.waiting.count > 3 {
                            Text("  … und \(app.aiActivity.waiting.count - 3) weitere Aufgaben in AgentSteps")
                                .foregroundStyle(AgentTerminalView.dim)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: compact ? 11 : 11.5, design: .monospaced))
        .padding(compact ? 10 : 12)
        .frame(maxWidth: .infinity, minHeight: compact ? 62 : 82, alignment: .topLeading)
        .background {
            if !embedded { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AgentTerminalView.background) }
        }
        .overlay {
            if !embedded { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.07)) }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: jobs.map(\.id)) { _, ids in
            if let selected, !ids.contains(selected) { self.selected = nil }
        }
    }

    private func prompt(_ jobs: [AIJob]) -> String {
        let model = app.currentModelId.map { "\($0) · \(app.provider.label)" } ?? app.provider.label
        // Whether agents of an orchestrator work side by side depends on the source (`AgentParallel`).
        let mode = app.provider == .cometAPI ? "parallel" : "nacheinander"
        return "$ agenten  –  \(model) · \(mode)"
    }

    @ViewBuilder
    private func idleLines(now: Date) -> some View {
        Text("Kein Agent arbeitet gerade. Was die KI für dich tut, erscheint hier.")
            .foregroundStyle(AgentTerminalView.text.opacity(0.75))
            .fixedSize(horizontal: false, vertical: true)
        // What AgentSteps will do next by itself.
        if !app.agents.queued.isEmpty {
            Text(app.agents.queued.count == 1 ? "1 Lauf wartet" : "\(app.agents.queued.count) Läufe warten")
                .foregroundStyle(AgentTerminalView.dim)
        } else if let next = app.agents.nextScheduled() {
            Text("als Nächstes: \(next.task.title) · \(next.date.formatted(.relative(presentation: .named).locale(Locale(identifier: "de_DE"))))")
                .foregroundStyle(AgentTerminalView.dim)
                .lineLimit(1)
        }
        if let last = app.aiActivity.ended.first {
            HStack(spacing: 6) {
                Text(AIJobStyle.sign(last, frame: 0))
                    .foregroundStyle(AIJobStyle.color(last))
                Text("zuletzt: \(last.title)")
                    .foregroundStyle(AgentTerminalView.dim)
                    .lineLimit(1)
                if let ended = last.endedAt {
                    Text("· \(RecentRow.openedText(ended, now: now))")
                        .foregroundStyle(AgentTerminalView.dim)
                        .fixedSize()
                }
            }
        }
    }
}

/// An order that waits: an hourglass, its name and what it waits for; hovered, the buttons to start it now or drop it.
private struct HomeWaitingLine: View {
    @Environment(AppModel.self) private var app
    let order: AIWaitingOrder
    let frame: Int
    var compact = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 7) {
                Text(["◴", "◷", "◶", "◵"][(frame / 4) % 4])
                    .foregroundStyle(AgentTerminalView.dim)
                    .frame(width: 10)
                Text(order.input.title)
                    .foregroundStyle(AgentTerminalView.text.opacity(0.8))
                    .lineLimit(1)
                    .layoutPriority(1)
                if !compact { reason }
                Spacer(minLength: 6)
                if hovering {
                    AIWaitingButtons(order: order, tint: AgentTerminalView.text)
                } else {
                    Text("angehängt")
                        .foregroundStyle(AgentTerminalView.dim)
                        .fixedSize()
                }
            }
            // Narrow, what it waits for gets a line of its own, as an agent's doing does.
            if compact {
                reason.padding(.leading, 17)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(hovering ? 0.04 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var reason: some View {
        Text(app.aiActivity.reason(order))
            .foregroundStyle(AgentTerminalView.dim)
            .lineLimit(1)
    }
}

/// One agent: sign, name, what it does and since when; selected, the buttons to pause or go on, stop and show it.
private struct HomeAgentLine: View {
    @Environment(AppModel.self) private var app
    let job: AIJob
    let frame: Int
    let now: Date
    var compact = false
    let isSelected: Bool
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 7) {
                Text(AIJobStyle.sign(job, frame: frame))
                    .foregroundStyle(AIJobStyle.color(job))
                    .frame(width: 10)
                if let label = job.agentLabel {
                    Text(compact ? AgentTerminalView.shortAgent(label) : label)
                        .foregroundStyle(AgentTerminalView.agentColor(label))
                        .fixedSize()
                }
                Text(job.title)
                    .foregroundStyle(AgentTerminalView.text)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !compact {
                    subtitle
                }
                Spacer(minLength: 6)
                if isSelected {
                    buttons
                } else {
                    Text(AIJob.clock(job.duration(now: now)))
                        .foregroundStyle(AgentTerminalView.dim)
                        .fixedSize()
                }
            }
            // Narrow, what it does gets a line of its own, so the name keeps its room.
            if compact {
                subtitle
                    .padding(.leading, 17)
            }
            if !job.live.isEmpty, !job.isPaused {
                Text("  └ " + job.live)
                    .foregroundStyle(AgentTerminalView.color(.model).opacity(0.7))
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(isSelected ? 0.08 : (hovering ? 0.04 : 0))))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .help(isSelected ? "" : "Klicken für Pause und Stopp")
    }

    private var subtitle: some View {
        Text(AIJobStyle.subtitle(job))
            .foregroundStyle(job.isPaused ? Theme.warning.opacity(0.9) : AgentTerminalView.dim)
            .lineLimit(1)
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            if job.isPaused {
                icon("play.fill", "Fortsetzen") { app.resumeAIJob(job.id) }
            } else {
                icon("pause.fill", job.canPause ? "Pausieren: hält vor der nächsten Anfrage an das Modell an" : "Eine einzelne Antwort lässt sich nur stoppen") {
                    app.pauseAIJob(job.id)
                }
                .disabled(!job.canPause)
            }
            icon("trash", "Stoppen und aus der Liste nehmen; was fertig ist, bleibt", tint: Theme.danger) { app.stopAIJob(job.id, reason: "Papierkorb-Knopf in der Agentenliste der Startseite") }
            icon("arrow.up.forward", "In AgentSteps zeigen") { app.showAIJobInAgentSteps(job.id) }
        }
    }

    private func icon(_ symbol: String, _ help: String, tint: Color = AgentTerminalView.text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 18)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(help)
    }
}

/// The app's AI mascot, a small pixel robot that shows how the agents are: working it looks about, talks and its
/// antenna glows; paused it waits with heavy eyes; with nothing to do it sleeps; asking (AgentSteps' question when
/// the person wants more while agents work) it tilts its head under a question mark. Drawn, not an image, so it
/// stays sharp at any size.
struct AgentAvatar: View {
    enum Mood {
        case working
        case paused
        case idle
        case asking
    }

    let mood: Mood
    /// The animation's step, about eight a second.
    let frame: Int
    /// An orchestrator is at work: the mascot is orange instead of violet.
    var orchestrator = false

    static let orchestratorColor = Color(nsColor: NSColor(hex: 0xFF9A3C))
    static let violetHead = Color(nsColor: NSColor(hex: 0xA996FF))
    static let violetShade = Color(nsColor: NSColor(hex: 0x7C69D6))
    private static let orangeShade = Color(nsColor: NSColor(hex: 0xD06F1E))
    private var head: Color { orchestrator ? Self.orchestratorColor : Self.violetHead }
    private var headShade: Color { orchestrator ? Self.orangeShade : Self.violetShade }
    static let face = Color(nsColor: NSColor(hex: 0x17142A))
    static let eye = Color(nsColor: NSColor(hex: 0xEDEDF5))
    static let pupil = Color(nsColor: NSColor(hex: 0x0B0B0E))
    static let glow: [Color] = [0xA996FF, 0x5CC8E8, 0x3FD68F, 0xF2C14C].map { Color(nsColor: NSColor(hex: $0)) }

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 14
            // Breathing: working a quick bob, asleep a slow one.
            let bob: CGFloat = switch mood {
            case .working: frame % 6 < 3 ? 0 : -1
            case .paused: 0
            case .idle: frame % 24 < 12 ? 0 : -0.5
            case .asking: frame % 10 < 5 ? 0 : -0.5
            }
            var context = context
            if mood == .asking {
                // The head tilts to one side and back, as one does when asking.
                let tilt = sin(Double(frame) / 7) * 6
                context.translateBy(x: size.width / 2, y: size.height * 0.6)
                context.rotate(by: .degrees(tilt))
                context.translateBy(x: -size.width / 2, y: -size.height * 0.6)
            }
            func pixel(_ x: CGFloat, _ y: CGFloat, _ color: Color, width: CGFloat = 1, height: CGFloat = 1) {
                context.fill(Path(CGRect(x: x * unit, y: (y + bob) * unit, width: width * unit, height: height * unit)), with: .color(color))
            }

            // Antenna with a light that changes colour while it works.
            let light: Color = switch mood {
            case .working: Self.glow[(frame / 4) % Self.glow.count]
            case .paused: Theme.warning
            case .idle: headShade
            case .asking: frame % 8 < 4 ? Self.glow[1] : Self.glow[0]
            }
            if mood == .working || mood == .asking {
                let halo = CGRect(x: 5.5 * unit, y: (-0.5 + bob) * unit, width: 3 * unit, height: 3 * unit)
                context.fill(Path(ellipseIn: halo), with: .color(light.opacity(frame % 4 < 2 ? 0.35 : 0.18)))
            }
            pixel(6.5, 0.5, light, width: 1, height: 1)
            pixel(6.75, 1.5, headShade, width: 0.5, height: 2)

            // Head with cut corners, ears and a dark face.
            pixel(3, 3.5, head, width: 8, height: 1)
            pixel(2, 4.5, head, width: 10, height: 6)
            pixel(3, 10.5, head, width: 8, height: 1)
            pixel(1, 6.5, headShade, width: 1, height: 2)
            pixel(12, 6.5, headShade, width: 1, height: 2)
            pixel(3, 5.5, Self.face, width: 8, height: 4)

            // Eyes: looking about and blinking while it works, half shut when paused, closed asleep.
            switch mood {
            case .working:
                let blink = frame % 40 == 0 || frame % 40 == 1
                if blink {
                    pixel(4, 7, Self.eye, width: 2, height: 0.5)
                    pixel(8, 7, Self.eye, width: 2, height: 0.5)
                } else {
                    let look: CGFloat = [0, 0, 1, 1, 0, 0, -1, -1][(frame / 5) % 8] * 0.5
                    pixel(4, 6.5, Self.eye, width: 2, height: 2)
                    pixel(8, 6.5, Self.eye, width: 2, height: 2)
                    pixel(4.5 + look, 7, Self.pupil, width: 1, height: 1)
                    pixel(8.5 + look, 7, Self.pupil, width: 1, height: 1)
                }
                // Talking.
                pixel(6, 8.75, Self.eye.opacity(0.85), width: 2, height: frame % 4 < 2 ? 0.5 : 0.25)
            case .paused:
                pixel(4, 7, Self.eye, width: 2, height: 1)
                pixel(8, 7, Self.eye, width: 2, height: 1)
                pixel(4, 7, Self.pupil.opacity(0.6), width: 2, height: 0.4)
                pixel(8, 7, Self.pupil.opacity(0.6), width: 2, height: 0.4)
                pixel(6, 8.75, Self.eye.opacity(0.6), width: 2, height: 0.25)
            case .idle:
                pixel(4, 7.25, Self.eye.opacity(0.7), width: 2, height: 0.4)
                pixel(8, 7.25, Self.eye.opacity(0.7), width: 2, height: 0.4)
                // "z" rising beside the head.
                let rise = CGFloat(frame % 24) / 24
                let z = Text("z").font(.system(size: unit * 2.6, weight: .bold, design: .monospaced)).foregroundColor(head.opacity(1 - rise))
                context.draw(z, at: CGPoint(x: 12.5 * unit + rise * unit, y: (3 - rise * 3) * unit))
            case .asking:
                // Wide eyes that look up at the person, now and then a blink; a small round mouth.
                let blink = frame % 36 == 0
                if blink {
                    pixel(4, 7, Self.eye, width: 2, height: 0.5)
                    pixel(8, 7, Self.eye, width: 2, height: 0.5)
                } else {
                    let look: CGFloat = frame % 30 < 15 ? 0.5 : 0
                    pixel(4, 6.25, Self.eye, width: 2, height: 2.25)
                    pixel(8, 6.25, Self.eye, width: 2, height: 2.25)
                    pixel(4.5 + look, 6.5, Self.pupil, width: 1, height: 1)
                    pixel(8.5 + look, 6.5, Self.pupil, width: 1, height: 1)
                }
                pixel(6.5, 8.75, Self.eye.opacity(0.85), width: 1, height: 0.75)
                // A question mark that bobs beside the antenna.
                let hover = CGFloat(frame % 16 < 8 ? 0 : -0.4)
                let mark = Text("?").font(.system(size: unit * 3.4, weight: .heavy, design: .rounded)).foregroundColor(Self.glow[3])
                context.draw(mark, at: CGPoint(x: 11.6 * unit, y: (1.6 + hover) * unit))
            }
        }
        .accessibilityLabel(orchestrator ? "Orchestrator: " + label : label)
    }

    private var label: String {
        switch mood {
        case .working: "Agenten arbeiten"
        case .paused: "Agenten pausiert"
        case .idle: "Kein Agent arbeitet"
        case .asking: "AgentSteps fragt"
        }
    }
}
