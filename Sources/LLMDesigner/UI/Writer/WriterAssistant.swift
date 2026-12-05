import SwiftUI

/// The AI inside Writer Studio. It writes at its own cursor, rewrites a selection as a proposal, answers
/// questions about the document and checks it. Everything uses the model chosen at the top of the window.
@MainActor
@Observable
final class WriterAssistant {
    enum Activity: Equatable {
        case idle
        /// Waiting for the first words (or the model is thinking).
        case thinking
        case writing
        case rewriting
        case answering
        case checking(done: Int, total: Int)
        case commenting(done: Int, total: Int)
    }

    /// How the next instruction is used; `nil` decides by the instruction and the selection.
    var forcedMode: WriterPrompts.Mode? {
        didSet { if forcedMode != nil { forcedPresentationIntent = nil } }
    }
    /// Presenter Studio: instructions about the whole presentation ("Erstelle eine Präsentation über …",
    /// "Schreib Moderatorenkarten") go to the presentation instead of the slide.
    var isPresentation = false
    /// The presentation instruction chosen in the bar's menu instead of the one detected.
    var forcedPresentationIntent: PresenterIntent? {
        didSet { if forcedPresentationIntent != nil { forcedMode = nil } }
    }
    @ObservationIgnored var onPresentationIntent: ((PresenterIntent, String) -> Void)?
    private(set) var activity: Activity = .idle
    var answer: Answer?
    var proposal: Proposal?
    var findings: [Finding] = []
    var check: CheckRun?
    var isPanelShown = false
    var error: String?
    /// The comment the model is answering right now.
    private(set) var commentReplyID: String?
    /// Asks the bar to take the keyboard focus.
    private(set) var focusRequest = 0

    struct Answer: Identifiable {
        let id = UUID()
        let question: String
        let aboutSelection: Bool
        var text = ""
        var isComplete = false
    }

    struct Proposal: Identifiable {
        let id = UUID()
        let title: String
        let instruction: String
        let original: String
        var text = ""
        var isComplete = false
    }

    struct Finding: Identifiable {
        let id = UUID()
        let check: WriterPrompts.Check
        let kind: String
        let original: String
        let correction: String
        let explanation: String
        var key: String { "finding-\(id.uuidString)" }
    }

    struct CheckRun {
        let check: WriterPrompts.Check
        let aboutSelection: Bool
        var isComplete = false
        var failedPieces = 0
        /// Findings the user applied; the panel says so instead of "no mistakes" once the list is empty.
        var applied = 0
    }

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored weak var textView: WriterTextView?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The writing at the AI cursor in this editor now; `atEnd` when it writes at the end of the text.
    @ObservationIgnored private var writing: (token: UUID, atEnd: Bool)?

    var isBusy: Bool { activity != .idle }

    // MARK: Instructions from the bar

    /// The presentation instruction the bar's text would be (Presenter Studio only).
    func presentationIntent(for instruction: String) -> PresenterIntent? {
        guard isPresentation, forcedMode == nil else { return nil }
        return forcedPresentationIntent ?? PresenterIntent.detect(instruction)
    }

    /// What the bar's instruction would do right now.
    func mode(for instruction: String) -> WriterPrompts.Mode {
        let hasSelection = textView?.hasTextSelection ?? false
        if let forcedMode {
            if forcedMode == .rewrite && !hasSelection { return .write }
            return forcedMode
        }
        if WriterPrompts.looksLikeQuestion(instruction) { return .answer }
        return hasSelection ? .rewrite : .write
    }

    /// Sends the bar's instruction. Also while the assistant (or another agent) works: the gate then asks whether
    /// the instruction waits for it, it pauses or it stops (`gated`).
    func send() {
        guard let app else { return }
        // Sending while dictating waits for the last words.
        if app.dictationIntoInstruction {
            Task {
                await app.stopDictation()
                self.send()
            }
            return
        }
        let instruction = app.writerInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty || forcedPresentationIntent != nil else { return }
        app.writerInstruction = ""
        let restore: @MainActor () -> Void = { [weak app] in
            if app?.writerInstruction.isEmpty == true { app?.writerInstruction = instruction }
        }
        if let intent = presentationIntent(for: instruction), let onPresentationIntent {
            forcedPresentationIntent = nil
            // Presenting asks no model.
            guard intent.kind != .present else {
                onPresentationIntent(intent, instruction)
                return
            }
            gated("Präsentation: \(intent.label)", symbol: "rectangle.on.rectangle", text: instruction, restore: restore) { _ in
                onPresentationIntent(intent, instruction)
            }
            return
        }
        guard !instruction.isEmpty else { return }
        // Decided now, with the selection the person sees.
        let mode = mode(for: instruction)
        let title = switch mode {
        case .write: "Schreiben: „\(Self.short(instruction))“"
        case .rewrite: "Überarbeiten: „\(Self.short(instruction))“"
        case .answer: "Frage: „\(Self.short(instruction))“"
        }
        gated(title, text: instruction, keepsSelection: mode == .rewrite, restore: restore) { assistant in
            switch mode {
            case .write: assistant.write(instruction)
            case .rewrite: assistant.rewrite(title: "Überarbeitung", instruction: instruction)
            case .answer: assistant.ask(instruction)
            }
        }
    }

    /// Every request of the assistant passes the app's gate first (`AppModel.submitAI`): while agents work, the
    /// person decides whether it waits for them, they pause or they stop. It runs in the document (and on the
    /// selection) it was asked for, once the assistant is free.
    private func gated(_ title: String, symbol: String = "pencil.line", text: String, keepsSelection: Bool = false,
                       restore: (@MainActor () -> Void)? = nil, _ body: @escaping @MainActor (WriterAssistant) -> Void) {
        guard let app else { return }
        let target = textView?.editorTarget
        let input = AIInput(text: text, title: title, symbol: symbol, origin: isPresentation ? .presenter : .writer, documentID: target?.document)
        // The selection moves along with what agents write meanwhile.
        let selectionKey = "gate-\(input.id.uuidString)"
        if keepsSelection, let textView, textView.selectedRange().length > 0 {
            textView.trackedRanges[selectionKey] = textView.selectedRange()
        }
        let textViewThen = textView
        app.submitAI(input, refused: { [weak textViewThen] in
            textViewThen?.trackedRanges[selectionKey] = nil
            restore?()
        }) { [weak self, weak app] input in
            let selection = textViewThen?.trackedRanges.removeValue(forKey: selectionKey)
            guard let self, let textView = self.textView, textView === textViewThen, textView.window != nil,
                  textView.editorTarget?.document == target?.document, textView.editorTarget?.slide == target?.slide else {
                app?.showNotice("„\(input.title)“ ist entfallen: Das Dokument ist nicht mehr offen.")
                return
            }
            // An order that waited for the assistant's own work starts once that is wrapped up.
            let deadline = Date().addingTimeInterval(5)
            while self.isBusy, Date() < deadline { try? await Task.sleep(for: .milliseconds(50)) }
            guard !self.isBusy else {
                app?.showNotice("„\(input.title)“ ist entfallen: Der Writer-Assistent ist noch beschäftigt.")
                return
            }
            if let selection, NSMaxRange(selection) <= (textView.textStorage?.length ?? 0) { textView.setSelectedRange(selection) }
            body(self)
        }
    }

    private static func short(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        return line.count > 48 ? String(line.prefix(47)) + "…" : line
    }

    func stop() {
        task?.cancel()
    }

    func requestFocus() { focusRequest += 1 }

    // MARK: Streaming

    /// Reads the model's answer off the main thread and shows the text so far at most ~20×/s (see `StreamRound`).
    /// Reading it token by token on the main actor let the view fall minutes behind: every token waited for the
    /// previous redraw, and a long proposal or answer redraws slowly. A failure ends up in `error`; the text up to
    /// there is returned all the same.
    private static func stream(
        _ request: Request,
        _ messages: [ChatPayloadMessage],
        temperature: Double,
        into assistant: WriterAssistant?,
        show: @escaping @MainActor (WriterAssistant, String) -> Void
    ) async -> String {
        let stream = request.client.streamChat(model: request.model, messages: messages, temperature: temperature, purpose: "Writer-Assistent schreibt")
        let outcome = await StreamRound.read(stream) { [weak assistant] round in
            guard let assistant else { return }
            show(assistant, round.raw)
        }
        if let error = outcome.error, !(error is CancellationError), !Task.isCancelled {
            assistant?.error = describe(error)
        }
        return outcome.round.raw
    }

    // MARK: Writing at the AI cursor

    /// Writes at the AI cursor, as an agent of its own. When the person leaves the document (or the slide) before the
    /// text is done, it doesn't go into the void: the document stays, even an empty one (`aiTask(document:)`), and a
    /// text written at the end of the document or slide goes there. In the middle of a text it would have no sure place.
    func write(_ instruction: String) {
        guard let app, let textView, let request = prepare() else { return }
        error = nil
        answer = nil
        let document = textView.assistantDocument(cursor: textView.aiCursorLocation, selection: nil, limit: request.limit)
        textView.beginAIWriting()
        activity = .thinking
        let messages = WriterPrompts.write(document: document, instruction: instruction)
        let target = textView.editorTarget
        let atEnd = textView.isAIWritingAtEnd
        let token = UUID()
        writing = (token, atEnd)

        let title = target.flatMap { app.document($0.document)?.displayTitle }.map { "Writer-Assistent schreibt in „\($0)“" } ?? "Writer-Assistent schreibt"
        // Its text appears in the editor as it comes, so it can only finish or stop, not pause.
        task = app.aiTask(title, symbol: "pencil.line", document: target?.document, pausable: false,
                          open: target.map { target in { [weak app] in app?.selectDocument(target.document) } }) { [weak self, weak app] in
            let raw = await Self.stream(request, messages, temperature: 0.7, into: self) { assistant, raw in
                let text = WriterPrompts.cleanPartial(raw)
                guard !text.isEmpty, assistant.writing?.token == token else { return }
                assistant.activity = .writing
                assistant.textView?.updateAIWriting(text)
            }
            let text = WriterPrompts.clean(raw)
            if let self, self.writing?.token == token, let textView = self.textView, textView.window != nil {
                self.writing = nil
                textView.finishAIWriting(text)
                if text.isEmpty, self.error == nil, !Task.isCancelled {
                    self.error = "Das Modell hat nichts geschrieben."
                }
                self.activity = .idle
                self.task = nil
                return
            }
            if let self, self.writing?.token == token {
                self.writing = nil
                self.activity = .idle
                self.task = nil
            }
            // The editor is gone or shows something else now.
            guard atEnd, !Task.isCancelled, let app, let target else { return }
            app.appendAIWriting(text, to: target.document, slide: target.slide)
        }
    }

    // MARK: Rewriting the selection

    /// Rewrites the selection; the result waits as a proposal until it is applied or dismissed.
    func rewrite(title: String, instruction: String) {
        guard let textView, let request = prepare() else { return }
        let range = textView.selectedRange()
        guard range.length > 0, let selection = textView.selectedMarkdown() else {
            error = "Markiere zuerst den Text, der überarbeitet werden soll."
            return
        }
        error = nil
        answer = nil
        let document = textView.assistantDocument(cursor: nil, selection: range, limit: request.limit)
        textView.trackedRanges[WriterTextView.proposalKey] = range
        textView.markPassage(range)
        proposal = Proposal(title: title, instruction: instruction, original: selection)
        activity = .thinking
        let messages = WriterPrompts.rewrite(document: document, selection: selection, instruction: instruction)

        task = Task { [weak self] in
            let raw = await Self.stream(request, messages, temperature: 0.6, into: self) { assistant, raw in
                let text = WriterPrompts.cleanPartial(raw)
                guard !text.isEmpty else { return }
                assistant.activity = .rewriting
                assistant.proposal?.text = text
            }
            guard let self else { return }
            self.proposal?.text = WriterPrompts.clean(raw)
            self.proposal?.isComplete = true
            if self.proposal?.text.isEmpty == true { self.dismissProposal() }
            self.activity = .idle
            self.task = nil
        }
    }

    func rewrite(_ preset: WriterPrompts.Rewrite) {
        rewrite(title: preset.label, instruction: preset.instruction)
    }

    func expand() {
        rewrite(title: "Ausformuliert", instruction: WriterPrompts.expandInstruction)
    }

    /// Puts the proposal in place of the original passage.
    func applyProposal() {
        guard let proposal, let textView, let range = textView.trackedRanges[WriterTextView.proposalKey] else { return }
        textView.replacePassage(range, withMarkdown: proposal.text)
        textView.placeAICursor(at: textView.selectedRange().location)
        dismissProposal()
    }

    /// Keeps the original and puts the proposal below it.
    func insertProposalBelow() {
        guard let proposal, let textView, let range = textView.trackedRanges[WriterTextView.proposalKey] else { return }
        textView.insertBelowParagraph(at: max(range.location, NSMaxRange(range) - 1), markdown: proposal.text)
        dismissProposal()
    }

    /// The same instruction again.
    func retryProposal() {
        guard let proposal, let textView, let range = textView.trackedRanges[WriterTextView.proposalKey] else { return }
        let title = proposal.title
        let instruction = proposal.instruction
        dismissProposal()
        textView.setSelectedRange(range)
        gated("\(title) neu", text: instruction, keepsSelection: true) { $0.rewrite(title: title, instruction: instruction) }
    }

    func dismissProposal() {
        if proposal != nil, activity == .rewriting || activity == .thinking { task?.cancel() }
        proposal = nil
        textView?.trackedRanges[WriterTextView.proposalKey] = nil
        textView?.markPassage(nil)
    }

    // MARK: Answers

    func ask(_ question: String) {
        guard let textView, let request = prepare() else { return }
        error = nil
        let range = textView.selectedRange()
        let selection = textView.selectedMarkdown()
        let document = textView.assistantDocument(cursor: nil, selection: selection == nil ? nil : range, limit: request.limit)
        answer = Answer(question: question, aboutSelection: selection != nil)
        activity = .thinking
        let messages = WriterPrompts.answer(document: document, selection: selection, question: question)

        task = Task { [weak self] in
            let raw = await Self.stream(request, messages, temperature: 0.4, into: self) { assistant, raw in
                let text = ThinkingSplitter.split(raw).content
                guard !text.isEmpty else { return }
                assistant.activity = .answering
                assistant.answer?.text = text
            }
            guard let self else { return }
            let text = ThinkingSplitter.split(raw).content.trimmingCharacters(in: .whitespacesAndNewlines)
            self.answer?.text = text
            self.answer?.isComplete = true
            self.activity = .idle
            self.task = nil
            if text.isEmpty {
                self.answer = nil
            } else if let app = self.app, app.writerReadsAnswers, !Task.isCancelled, let answer = self.answer {
                app.toggleReading(answer.text, id: answer.id)
            }
        }
    }

    /// Puts the answer into the document at the AI cursor.
    func insertAnswer() {
        guard let answer, let textView else { return }
        textView.beginAIWriting()
        textView.finishAIWriting(answer.text)
        self.answer = nil
    }

    func dismissAnswer() {
        if let answer, app?.speakingMessageID == answer.id { app?.speechReader.stop() }
        if answer != nil, activity == .answering || activity == .thinking { task?.cancel() }
        answer = nil
    }

    // MARK: Checks

    /// Checks the selection or the whole document, piece by piece; findings show in the side panel as they come.
    func run(_ check: WriterPrompts.Check) {
        guard let textView, let request = prepare() else { return }
        error = nil
        clearFindings()
        // Small models overlook more in long pieces; spelling goes in shorter ones.
        let pieces = textView.checkPieces(limit: check == .language ? 900 : 1_600)
        guard !pieces.isEmpty else {
            error = "Hier gibt es keinen Text zum Prüfen."
            return
        }
        self.check = CheckRun(check: check, aboutSelection: textView.hasTextSelection)
        isPanelShown = true
        activity = .checking(done: 0, total: pieces.count)

        task = Task { [weak self] in
            for (index, piece) in pieces.enumerated() {
                guard !Task.isCancelled else { break }
                do {
                    let reply = try await request.client.complete(
                        model: request.model,
                        messages: WriterPrompts.check(check, text: piece.text),
                        temperature: 0.1, maxTokens: 1_800,
                        jsonSchema: (WriterPrompts.checkSchemaName, WriterPrompts.checkSchema(check)), purpose: "Writer-Assistent prüft"
                    )
                    guard let self, !Task.isCancelled else { break }
                    self.add(WriterPrompts.parseCheck(reply), check: check, scope: piece.range)
                } catch {
                    guard let self, !Task.isCancelled else { break }
                    self.check?.failedPieces += 1
                    self.error = Self.describe(error)
                }
                self?.activity = .checking(done: index + 1, total: pieces.count)
            }
            guard let self else { return }
            self.check?.isComplete = true
            self.activity = .idle
            self.task = nil
        }
    }

    private func add(_ results: [WriterPrompts.Finding], check: WriterPrompts.Check, scope: NSRange) {
        guard let textView else { return }
        for result in results {
            let original = result.original.trimmingCharacters(in: .whitespacesAndNewlines)
            let correction = result.korrektur.trimmingCharacters(in: .whitespacesAndNewlines)
            // Findings the text doesn't contain, or "corrections" that change nothing, are dropped.
            guard original.count >= 2, original != correction, let range = textView.locate(original, in: scope) else { continue }
            guard !findings.contains(where: { textView.trackedRanges[$0.key] == range }) else { continue }
            let finding = Finding(
                check: check, kind: result.art, original: (textView.string as NSString).substring(with: range),
                correction: correction, explanation: result.erklaerung.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            textView.trackedRanges[finding.key] = range
            findings.append(finding)
        }
    }

    func show(_ finding: Finding) {
        guard let textView, let range = textView.trackedRanges[finding.key] else { return }
        textView.markPassage(range)
    }

    func apply(_ finding: Finding) {
        guard let textView, let range = textView.trackedRanges[finding.key], !finding.correction.isEmpty else { return }
        if textView.applyCorrection(range, original: finding.original, correction: finding.correction) {
            check?.applied += 1
        } else {
            error = "Die Stelle „\(finding.original)“ steht so nicht mehr im Text."
        }
        remove(finding)
    }

    func applyAll() {
        // From the end, so earlier corrections don't move later ones.
        let ordered = findings.filter { !$0.correction.isEmpty }.sorted {
            (textView?.trackedRanges[$0.key]?.location ?? 0) > (textView?.trackedRanges[$1.key]?.location ?? 0)
        }
        for finding in ordered { apply(finding) }
    }

    func remove(_ finding: Finding) {
        findings.removeAll { $0.id == finding.id }
        textView?.trackedRanges[finding.key] = nil
        textView?.markPassage(nil)
    }

    func clearFindings() {
        for finding in findings { textView?.trackedRanges[finding.key] = nil }
        findings = []
        check = nil
        textView?.markPassage(nil)
    }

    func closePanel() {
        if case .checking = activity { task?.cancel() }
        clearFindings()
        isPanelShown = false
    }

    /// Another document was opened: everything of the old one goes.
    func reset() {
        if let writing, writing.atEnd {
            // The editor shows another document or slide: the text being written at the end goes on into its own
            // (see `write`). Its unfinished passage leaves this text first.
            self.writing = nil
            textView?.finishAIWriting("")
        } else {
            writing = nil
            task?.cancel()
        }
        task = nil
        answer = nil
        proposal = nil
        findings = []
        check = nil
        isPanelShown = false
        error = nil
        forcedMode = nil
        forcedPresentationIntent = nil
        activity = .idle
    }

    // MARK: Context menu

    func handle(_ command: WriterAssistantCommand) {
        guard let textView else { return }
        switch command {
        case .rewrite(let preset):
            gated(preset.label, text: preset.instruction, keepsSelection: true) { $0.rewrite(preset) }
        case .expand:
            gated("Ausformulieren", text: WriterPrompts.expandInstruction, keepsSelection: true) { $0.expand() }
        case .check(let check):
            gated("Prüfen: \(check.title)", symbol: "checkmark.seal", text: check.title, keepsSelection: true) { $0.run(check) }
        case .askAboutSelection:
            forcedMode = .answer
            requestFocus()
        case .placeCursorHere:
            textView.placeAICursor(at: textView.selectedRange().location, show: true)
        case .continueHere:
            textView.placeAICursor(at: textView.selectedRange().location)
            gated("Weiterschreiben", text: "Schreib an dieser Stelle sinnvoll weiter.") { $0.write("Schreib an dieser Stelle sinnvoll weiter.") }
        case .focusBar:
            requestFocus()
        case .comment:
            gated("Kommentieren", symbol: "text.bubble", text: "Kommentare zum Text", keepsSelection: true) { $0.commentDocument() }
        }
    }

    // MARK: Comments

    /// The name comments by the model carry.
    private var modelName: String {
        LaTeXWriter.speakerName(forModel: app?.currentModelId)
    }

    /// The model reads the selection or the whole document like an editor and leaves comments on passages.
    func commentDocument() {
        guard let textView, let request = prepare() else { return }
        error = nil
        let pieces = textView.checkPieces(limit: 2_400)
        guard !pieces.isEmpty else {
            error = "Hier gibt es keinen Text zum Kommentieren."
            return
        }
        activity = .commenting(done: 0, total: pieces.count)
        let author = modelName
        task = Task { [weak self] in
            var added = 0
            var firstID: String?
            for (index, piece) in pieces.enumerated() {
                guard !Task.isCancelled else { break }
                do {
                    let reply = try await request.client.complete(
                        model: request.model, messages: WriterPrompts.comments(text: piece.text),
                        temperature: 0.3, maxTokens: 1_800,
                        jsonSchema: (WriterPrompts.commentSchemaName, WriterPrompts.commentSchema), purpose: "Writer-Assistent kommentiert"
                    )
                    guard let self, !Task.isCancelled, let textView = self.textView else { break }
                    for comment in WriterPrompts.parseComments(reply) {
                        let quote = comment.zitat.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "„“\"")))
                        let text = comment.kommentar.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard quote.count >= 3, !text.isEmpty, let range = textView.locate(quote, in: piece.range),
                              textView.textStorage?.attribute(.writerComment, at: range.location, effectiveRange: nil) == nil else { continue }
                        if let id = textView.addComment(text: text, author: author, isAI: true, range: range) {
                            firstID = firstID ?? id
                            added += 1
                        }
                    }
                } catch {
                    guard let self, !Task.isCancelled else { break }
                    self.error = Self.describe(error)
                }
                self?.activity = .commenting(done: index + 1, total: pieces.count)
            }
            guard let self else { return }
            self.activity = .idle
            self.task = nil
            if added == 0, self.error == nil, !Task.isCancelled {
                self.error = "Die KI hatte zu diesem Text keine Anmerkungen."
            } else if let firstID {
                self.textView?.onCommentSelected?(firstID)
            }
        }
    }

    /// The model answers in a comment's thread (or writes its first entry), through the gate (`gated`).
    func replyToComment(_ id: String) {
        gated("Antwort auf einen Kommentar", symbol: "text.bubble", text: "Antwort auf einen Kommentar") { $0.answerComment(id) }
    }

    private func answerComment(_ id: String) {
        guard let textView, let request = prepare(), let context = textView.commentContext(id),
              let comment = textView.comments.first(where: { $0.id == id })?.comment else { return }
        error = nil
        commentReplyID = id
        activity = .thinking
        let author = modelName
        let messages = WriterPrompts.commentAnswer(passage: context.passage, context: context.paragraph, thread: comment.entries)
        task = Task { [weak self] in
            do {
                let answer = try await request.client.complete(model: request.model, messages: messages, temperature: 0.4, maxTokens: 900, purpose: "Antwort auf einen Kommentar")
                let text = ThinkingSplitter.split(answer).content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let self, !Task.isCancelled else { return }
                if text.isEmpty {
                    self.error = "Das Modell hat nicht geantwortet."
                } else {
                    self.textView?.replyToComment(id, text: text, author: author, isAI: true)
                }
            } catch {
                if !Task.isCancelled { self?.error = Self.describe(error) }
            }
            self?.commentReplyID = nil
            self?.activity = .idle
            self?.task = nil
        }
    }

    // MARK: Helpers

    private struct Request {
        let client: LLMClient
        let model: String
        /// How many characters of the document fit into the prompt.
        let limit: Int
    }

    private func prepare() -> Request? {
        guard let app else { return nil }
        guard let client = app.client, let model = app.currentModelId else {
            error = "Kein Modell gewählt. Wähle eines unten links in der Seitenleiste."
            return nil
        }
        guard !isBusy else { return nil }
        let context = app.currentModel?.workingContextLength ?? 8_192
        // About 3 characters per token; half the context for the document, the rest for instructions and the answer.
        return Request(client: client, model: model, limit: max(2_000, Int(Double(context) * 3 * 0.5)))
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? LocalizedError, let description = error.errorDescription { return description }
        return error.localizedDescription
    }
}
