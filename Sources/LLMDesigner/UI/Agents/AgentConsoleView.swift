import SwiftUI

/// The agents' terminal in two halves, divided by a line: above, what the agents do (mascot, one line per agent and,
/// in the power access, the log); below, the order line where the person tells the agents what to do. On the start
/// page and in AgentSteps of the power access.
struct AgentConsoleBox: View {
    /// The narrow form of the power access.
    var compact = false
    /// The log of all agents under the agents' lines (power access).
    var showsProtocol = false
    /// Height of the order half; nil shares the room with the upper half (power access).
    var consoleHeight: CGFloat? = 190

    var body: some View {
        VStack(spacing: 0) {
            AgentsTerminal(compact: compact, embedded: true)
                // Twice the old strip on the start page, so several agents fit without scrolling.
                .frame(minHeight: compact ? nil : 160, alignment: .top)
            if showsProtocol {
                AgentTerminalView(run: nil, compact: compact)
                    .frame(maxHeight: .infinity)
            }
            divider
            AgentConsolePane(compact: compact)
                .frame(height: consoleHeight)
                .frame(maxHeight: consoleHeight == nil ? .infinity : nil)
        }
        .background(AgentTerminalView.background)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
        .environment(\.colorScheme, .dark)
    }

    /// The line between what the agents do and what the person tells them.
    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(height: 1)
    }
}

/// The order half: what was ordered and what came of it, newest at the bottom, and the prompt line.
struct AgentConsolePane: View {
    @Environment(AppModel.self) private var app
    var compact = false
    @FocusState private var focused: Bool

    var body: some View {
        let console = app.agents.console
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if console.entries.isEmpty { intro }
                        ForEach(console.entries) { entry in
                            AgentConsoleLine(entry: entry, compact: compact)
                        }
                        if console.isWorking {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("plant …").foregroundStyle(AgentTerminalView.dim)
                            }
                            .padding(.top, 2)
                        }
                        if let runID = console.cancelOffer {
                            HStack(spacing: 8) {
                                Button("Ja, abbrechen") {
                                    console.cancelOffer = nil
                                    app.cancelAgentRun(runID, reason: "„Ja, abbrechen“ im Agenten-Terminal")
                                    console.add(.info, "■ Abgebrochen. Was fertig ist, bleibt.")
                                }
                                Button("Nein") {
                                    console.cancelOffer = nil
                                    console.add(.info, "Nicht abgebrochen.")
                                }
                            }
                            .buttonStyle(.link)
                            .padding(.leading, 16)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .font(.system(size: compact ? 10.5 : 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.horizontal, compact ? 10 : 12)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: console.entries.count) { _, _ in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: console.isWorking) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            }
            promptLine
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Sag den Agenten, was sie tun sollen. Der Auftrag startet sofort.")
                .foregroundStyle(AgentTerminalView.text.opacity(0.75))
            Text("z. B. „Schreib mir einen Aufsatz über 2 DIN-A4-Seiten zur Photosynthese und mach daraus eine Präsentation“")
                .foregroundStyle(AgentTerminalView.dim)
            Text("„halt an“, „weiter“, „brich ab“ steuern die Agenten · „orchestrator: …“ gibt ein Ziel an einen Orchestrator")
                .foregroundStyle(AgentTerminalView.dim)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 4)
    }

    private var promptLine: some View {
        @Bindable var console = app.agents.console
        let orchestrator = console.mode == .orchestrator
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            // The switch between agent and orchestrator is the prompt itself.
            Menu {
                ForEach(AgentConsole.Mode.allCases, id: \.self) { mode in
                    Button(mode == .agent ? "Agent: Auftrag startet sofort" : "Orchestrator: Ziel mit Akzeptanzkriterien") { console.mode = mode }
                }
            } label: {
                Text("\(console.mode.prompt) ❯")
                    .font(.system(size: compact ? 11 : 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(orchestrator ? AgentAvatar.orchestratorColor : AgentTerminalView.color(.step))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Agent oder Orchestrator")
            TextField(orchestrator ? "Ziel für den Orchestrator …" : "Auftrag an die Agenten …", text: $console.input, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: compact ? 11 : 12, design: .monospaced))
                .foregroundStyle(AgentTerminalView.text)
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit { app.submitAgentConsole() }
                .disabled(console.isWorking)
            if console.isWorking {
                Button {
                    console.task?.cancel()
                    console.isWorking = false
                } label: {
                    Image(systemName: "stop.fill").font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AgentTerminalView.dim)
                .help("Planen abbrechen")
            } else if !console.entries.isEmpty {
                Button {
                    console.clear()
                } label: {
                    Image(systemName: "eraser").font(.system(size: 10.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AgentTerminalView.dim)
                .help("Terminal leeren; die Agenten arbeiten weiter")
            }
        }
        .padding(.horizontal, compact ? 10 : 12)
        .padding(.vertical, compact ? 7 : 9)
        .background(Color.white.opacity(0.03))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }
}

/// One line of the order half: the order with its prompt, the planner's sentence, the plan, what started.
private struct AgentConsoleLine: View {
    @Environment(AppModel.self) private var app
    let entry: AgentConsole.Entry
    var compact = false
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(sign)
                .foregroundStyle(color)
                .frame(width: 12, alignment: .leading)
            Text(entry.text)
                .foregroundStyle(entry.kind == .order ? AgentTerminalView.text : (entry.kind == .error ? AgentTerminalView.color(.error) : AgentTerminalView.text.opacity(0.8)))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if entry.target != nil, hovering {
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(AgentTerminalView.dim)
            }
        }
        .padding(.leading, entry.kind == .plan ? 16 : 0)
        .padding(.vertical, 1)
        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(entry.target != nil && hovering ? 0.05 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            guard let target = entry.target else { return }
            app.openAgentSteps(target)
        }
        .help(entry.target != nil ? "In AgentSteps zeigen" : "")
    }

    private var sign: String {
        switch entry.kind {
        case .order: "❯"
        case .reply: "·"
        case .plan: "–"
        case .started: "●"
        case .info: "i"
        case .error: "!"
        }
    }

    private var color: Color {
        switch entry.kind {
        case .order: AgentTerminalView.color(.step)
        case .reply: AgentTerminalView.color(.model)
        case .plan: AgentTerminalView.dim
        case .started: AgentTerminalView.color(.done)
        case .info: AgentTerminalView.color(.info)
        case .error: AgentTerminalView.color(.error)
        }
    }
}
