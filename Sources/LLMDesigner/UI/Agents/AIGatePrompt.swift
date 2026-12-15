import AppKit
import SwiftUI

/// AgentSteps steps in: while agents are at work and the person asks the model for more, the mascot asks what to do
/// with them – pause them (they go on afterwards), let the new order wait for them, or stop them.
struct AIGatePrompt: View {
    @Environment(AppModel.self) private var app
    let question: AIGateQuestion
    private static let tick = 0.12

    var body: some View {
        let jobs = question.jobIDs.compactMap { id in app.aiActivity.jobs.first { $0.id == id } }
        let pausable = jobs.filter { $0.canPause && !$0.isPaused }
        VStack(alignment: .leading, spacing: 16) {
            TimelineView(.periodic(from: .now, by: Self.tick)) { context in
                let frame = Int(context.date.timeIntervalSinceReferenceDate / Self.tick)
                VStack(alignment: .leading, spacing: 14) {
                    header(jobs: jobs, frame: frame)
                    terminal(jobs: jobs, frame: frame, now: context.date)
                }
            }
            VStack(spacing: 8) {
                AIGateChoiceButton(symbol: "pause.fill", title: "Agent pausieren",
                                   detail: pauseDetail(jobs: jobs, pausable: pausable), tint: Theme.warning) {
                    app.aiActivity.answer(.pause)
                }
                .disabled(pausable.isEmpty)
                .help(pausable.isEmpty ? "Eine Antwort, die gerade erscheint, und der Writer-Assistent lassen sich nicht pausieren." : "")
                AIGateChoiceButton(symbol: "text.append", title: "Aufgabe anhängen",
                                   detail: "Deine Aufgabe wartet, bis \(jobs.count == 1 ? "der Agent" : "die Agenten") fertig \(jobs.count == 1 ? "ist" : "sind"), und beginnt dann von selbst.",
                                   tint: Theme.accent, isDefault: true) {
                    app.aiActivity.answer(.queue)
                }
                .keyboardShortcut(.defaultAction)
                AIGateChoiceButton(symbol: "stop.fill", title: "Aktuelle Aufgabe beenden",
                                   detail: "Stoppt \(jobs.count == 1 ? "den Agenten" : "die Agenten") und beginnt sofort mit deiner Aufgabe. Was schon fertig ist, bleibt.",
                                   tint: Theme.danger) {
                    app.aiActivity.answer(.stop)
                }
            }
            HStack {
                if !app.aiActivity.waiting.isEmpty {
                    Text(app.aiActivity.waiting.count == 1 ? "1 Aufgabe wartet schon" : "\(app.aiActivity.waiting.count) Aufgaben warten schon")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Button("Abbrechen") { app.aiActivity.answer(nil) }
                    .keyboardShortcut(.cancelAction)
                    .help("Deine Aufgabe nicht ausführen; der Text kommt zurück ins Eingabefeld.")
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Theme.background)
    }

    private func header(jobs: [AIJob], frame: Int) -> some View {
        HStack(alignment: .center, spacing: 14) {
            AgentAvatar(mood: .asking, frame: frame)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text("AgentSteps")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .textCase(.uppercase)
                Text(jobs.count > 1 ? "\(jobs.count) Agenten arbeiten gerade" : "Ein Agent arbeitet gerade")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 5) {
                    Image(systemName: question.input.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.accent)
                    Text("Du möchtest: „\(question.input.title)“")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// The agents at work, as on the start page.
    private func terminal(jobs: [AIJob], frame: Int, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("$ agenten")
                .foregroundStyle(AgentTerminalView.dim)
            ForEach(jobs.prefix(4)) { job in
                HStack(spacing: 7) {
                    Text(AIJobStyle.sign(job, frame: frame))
                        .foregroundStyle(AIJobStyle.color(job))
                        .frame(width: 10)
                    Text(job.title)
                        .foregroundStyle(AgentTerminalView.text)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Text(AIJobStyle.subtitle(job))
                        .foregroundStyle(AgentTerminalView.dim)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(AIJob.clock(job.duration(now: now)))
                        .foregroundStyle(AgentTerminalView.dim)
                        .fixedSize()
                }
            }
            if jobs.count > 4 {
                Text("  … und \(jobs.count - 4) weitere")
                    .foregroundStyle(AgentTerminalView.dim)
            }
            if jobs.isEmpty {
                Text("Die Agenten sind fertig.")
                    .foregroundStyle(AgentTerminalView.text.opacity(0.75))
            }
        }
        .font(.system(size: 11.5, design: .monospaced))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AgentTerminalView.background))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
        .environment(\.colorScheme, .dark)
    }

    private func pauseDetail(jobs: [AIJob], pausable: [AIJob]) -> String {
        if pausable.isEmpty { return "Geht hier nicht: eine Antwort, die gerade erscheint, schreibt zu Ende oder wird gestoppt." }
        if pausable.count < jobs.count {
            return "Pausiert, was pausieren kann, wartet auf den Rest, erledigt deine Aufgabe und lässt die Pausierten danach weiterarbeiten."
        }
        return "Hält \(jobs.count == 1 ? "den Agenten" : "die Agenten") an, erledigt deine Aufgabe und lässt \(jobs.count == 1 ? "ihn" : "sie") danach weiterarbeiten."
    }
}

/// One of the three ways, as a wide button with a line on what it does.
private struct AIGateChoiceButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let symbol: String
    let title: String
    let detail: String
    let tint: Color
    var isDefault = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(tint.opacity(0.15)))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        if isDefault {
                            Text("⏎")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering && isEnabled ? Theme.hover : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isDefault ? Theme.accent.opacity(0.55) : Theme.border, lineWidth: isDefault ? 1.5 : 1))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Window

/// Shows the gate's question in a small window of its own in front of the window the person asked in: the main
/// window, the mini chat or the search bar. A window of its own and not a sheet, so it shows also while a sheet is
/// open there, and over the search bar, which floats in front of other apps.
@MainActor
final class AIGatePresenter {
    static let shared = AIGatePresenter()
    private weak var app: AppModel?
    private var panel: NSPanel?
    private var shownID: UUID?

    /// Watches the library's agents; called again for another library.
    func start(_ app: AppModel) {
        guard self.app !== app else { return }
        self.app = app
        close()
        observe(app)
        update()
    }

    private func observe(_ app: AppModel) {
        withObservationTracking {
            _ = app.aiActivity.question?.id
        } onChange: { [weak self, weak app] in
            Task { @MainActor in
                guard let self, let app, self.app === app else { return }
                self.update()
                self.observe(app)
            }
        }
    }

    private func update() {
        let question = app?.aiActivity.question
        guard question?.id != shownID else { return }
        close()
        guard let app, let question else { return }
        show(question, app: app)
    }

    private func show(_ question: AIGateQuestion, app: AppModel) {
        let host = NSHostingController(rootView: AIGatePrompt(question: question).environment(app).tint(Theme.accent))
        let panel = AIGatePanel(contentViewController: host)
        panel.onCancel = { [weak app] in app?.aiActivity.answer(nil) }
        let size = host.view.fittingSize
        panel.setContentSize(size)
        let target = Self.window(for: question.input.window)
        if let level = target?.level, level.rawValue >= panel.level.rawValue {
            panel.level = NSWindow.Level(rawValue: level.rawValue + 1)
        }
        let frame = target?.frame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        // Below the search bar, which is only a strip; in the middle of a window, a little above its centre.
        let y = question.input.window == .quickBar ? frame.minY - size.height - 12 : frame.midY - size.height / 2 + frame.height * 0.08
        var origin = CGPoint(x: frame.midX - size.width / 2, y: y)
        if let visible = (target?.screen ?? NSScreen.main)?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        }
        panel.setFrameOrigin(origin)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
        shownID = question.id
    }

    private func close() {
        panel?.orderOut(nil)
        panel = nil
        shownID = nil
    }

    private static func window(for window: AIWindow) -> NSWindow? {
        let found: NSWindow? = switch window {
        case .main: MainWindow.window
        case .miniChat: MiniChatWindow.window
        case .quickBar: QuickBarController.shared.window
        case .voiceChat: VoiceChatWindow.window
        }
        if let found, found.isVisible { return found }
        return [NSApp.keyWindow, MainWindow.window].compactMap { $0 }.first { $0.isVisible }
    }
}

/// A titled panel without a title bar to see; it takes the keyboard without activating the app (the search bar
/// works in front of other apps), and Esc cancels.
private final class AIGatePanel: NSPanel {
    var onCancel: (() -> Void)?

    init(contentViewController: NSViewController) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 440, height: 400),
                   styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        self.contentViewController = contentViewController
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isFloatingPanel = true
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        title = "AgentSteps"
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}
