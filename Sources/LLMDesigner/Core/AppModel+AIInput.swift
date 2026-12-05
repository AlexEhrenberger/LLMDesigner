import Foundation

/// The door between an input and the function that sends its text to the model (see `AIInput`).
extension AppModel {
    /// Hands an order from an input to the guards; once they let it pass, `run` gets the (maybe changed) order,
    /// right away or after the agents it waits for. `refused` gives the input back what the person wrote when a
    /// guard refuses, the person cancels, or the waiting order is dropped.
    func submitAI(_ input: AIInput, refused: (@MainActor () -> Void)? = nil, run: @escaping @MainActor (AIInput) async -> Void) {
        Task { @MainActor [weak self] in
            await self?.passGuards(input, refused: refused, run: run)
        }
    }

    /// The same for work the caller awaits: returns once the guards let the order pass and it had its turn, with
    /// what `body` returned; nil when the order was refused or dropped.
    func gateAI<T>(_ input: AIInput, _ body: @MainActor () async throws -> T) async rethrows -> T? {
        let done = AIOrderSignal()
        let started: Bool = await withCheckedContinuation { continuation in
            let once = AIOrderSignal()
            submitAI(input, refused: {
                guard once.fire() else { return }
                continuation.resume(returning: false)
            }) { _ in
                guard once.fire() else { return }
                continuation.resume(returning: true)
                // The order lasts as long as the caller's work.
                await done.wait()
            }
        }
        guard started else { return nil }
        defer { _ = done.fire() }
        return try await AIInputScope.$current.withValue(input.id) { try await body() }
    }

    /// An order for a button or field: what it asks for, where, and the function that does it.
    func askAI(_ title: String, symbol: String = "sparkles", origin: AIOrigin, text: String? = nil, document: UUID? = nil,
               window: AIWindow = .main, refused: (@MainActor () -> Void)? = nil, run: @escaping @MainActor () async -> Void) {
        submitAI(AIInput(text: text ?? title, title: title, symbol: symbol, origin: origin, documentID: document, window: window),
                 refused: refused) { _ in await run() }
    }

    private func passGuards(_ input: AIInput, refused: (@MainActor () -> Void)?, run: @escaping @MainActor (AIInput) async -> Void) async {
        var input = input
        var condition: AIStartCondition?
        for check in aiGuards {
            switch await check.check(&input, app: self) {
            case .pass:
                continue
            case .refuse(let reason):
                if let reason { showNotice(reason) }
                refused?()
                return
            case .wait(let more):
                condition = condition.map { $0.merged(with: more) } ?? more
            }
        }
        if let condition {
            aiActivity.enqueue(input, condition: condition, removed: refused, run: run)
        } else {
            aiActivity.start(input, run: run)
        }
    }
}

/// Fires once; waiters go on when it has.
@MainActor
final class AIOrderSignal {
    private var fired = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// True the first time.
    func fire() -> Bool {
        guard !fired else { return false }
        fired = true
        waiters.forEach { $0.resume() }
        waiters = []
        return true
    }

    func wait() async {
        guard !fired else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

// MARK: - Inputs of the studios

/// What the buttons of the studios start, as the person asks for it: through the gate. Agents and actions call the
/// functions behind them directly.
extension AppModel {
    func askStartResearch(_ id: UUID, report: (@MainActor (String?) -> Void)? = nil) {
        askAI("Recherche „\(Self.shortTitle(research.research(id)?.question))“", symbol: StudioApplication.research.symbol, origin: .research) { [weak self] in
            guard let self else { return }
            let notice = self.startResearch(id)
            report?(notice)
        }
    }

    func askRestartResearch(_ id: UUID, keepFocus: Bool = true) {
        askAI("Recherche „\(Self.shortTitle(research.research(id)?.question))“ von vorn", symbol: StudioApplication.research.symbol, origin: .research) { [weak self] in
            self?.restartResearch(id, keepFocus: keepFocus)
        }
    }

    func askStartPodcast(_ id: UUID, from start: PodcastStart = .resume, report: (@MainActor (String?) -> Void)? = nil) {
        askAI("Podcast „\(Self.shortTitle(podcasts.podcast(id)?.title))“", symbol: StudioApplication.podcast.symbol, origin: .podcast) { [weak self] in
            guard let self else { return }
            let notice = self.startPodcast(id, from: start)
            report?(notice)
        }
    }

    func askAnalyzeDocument(_ id: WriterDocument.ID, adding module: ContentAnalysisModule? = nil) {
        askAI("Inhaltsanalyse von „\(Self.shortTitle(document(id)?.displayTitle))“", symbol: "chart.bar.doc.horizontal", origin: .analysis, document: id) { [weak self] in
            self?.analyzeDocument(id, adding: module)
        }
    }

    func askWriteSpeakerNotes(_ id: WriterDocument.ID, slides: [PresentationSlide.ID]) {
        let title = slides.count == 1 ? "Moderatorenkarte schreiben" : "\(slides.count) Moderatorenkarten schreiben"
        askAI(title, symbol: "note.text", origin: .presenter, document: id) { [weak self] in
            self?.writeSpeakerNotes(id, slides: slides)
        }
    }

    func askCreatePresentation(from material: DeckMaterial, options: DeckSourceOptions) {
        askAI("Präsentation aus einem Dokument", symbol: StudioApplication.presenter.symbol, origin: .presenter) { [weak self] in
            self?.createPresentation(from: material, options: options)
        }
    }

    func askContinueLessonTest(courseID: UUID, sessionID: UUID) {
        askAI("Test weiterführen", symbol: "checklist", origin: .learning) { [weak self] in
            self?.continueLessonTest(courseID: courseID, sessionID: sessionID)
        }
    }

    /// AgentSteps' own chat plans tasks with the model; it asks as every other input does.
    func askAgentChat() {
        let text = agents.chat.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !agents.chat.isWorking else { return }
        agents.chat.input = ""
        askAI("AgentSteps: „\(Self.shortTitle(text))“", symbol: "point.3.connected.trianglepath.dotted", origin: .agentSteps, text: text,
              refused: { [weak self] in
                  if self?.agents.chat.input.isEmpty == true { self?.agents.chat.input = text }
              }) { [weak self] in
            self?.sendAgentChat(text)
        }
    }

    /// A title for an order, at most a line.
    static func shortTitle(_ text: String?) -> String {
        let line = (text ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return "ohne Titel" }
        return line.count > 48 ? String(line.prefix(47)) + "…" : line
    }
}
