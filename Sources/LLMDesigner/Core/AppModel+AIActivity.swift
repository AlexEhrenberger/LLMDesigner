import Foundation

/// Agents as the person meets them: every model at work for the app (`AIActivity`). Work of several requests starts
/// through `aiTask`, which gives it a name, a symbol and a way to stop; single requests name themselves with the
/// `purpose` of their call.
extension AppModel {
    /// Starts `operation` in a task as one agent. `stop` is the work's own way to stop (its cancel function); without
    /// it, stopping cancels the task. `document` is the document or presentation it writes into: left empty while
    /// the agent works, it stays as „Unbenanntes Dokument“ (see `holdingDocument`).
    @discardableResult
    func aiTask(_ title: String, symbol: String, document: WriterDocument.ID? = nil, pausable: Bool = true, stop: (() -> Void)? = nil,
                pause: ((Bool) -> Void)? = nil, open: (() -> Void)? = nil, agentRun: UUID? = nil,
                operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let activity = aiActivity
        // Held right away, not when the task gets to run: the person may leave the document in between.
        if let document { holdDocument(document) }
        return Task { [weak self] in
            await activity.track(title, symbol: symbol, pausable: pausable, stop: stop, pause: pause, open: open, agentRun: agentRun, operation: operation)
            if let document { self?.releaseDocument(document) }
        }
    }

    // MARK: Documents agents write into

    /// Runs `body` while a model works on the document: an empty one is kept (and saved, so it is there as
    /// „Unbenanntes Dokument“ or „Unbenannte Präsentation“) even when the person leaves it meanwhile.
    func holdingDocument<T>(_ id: WriterDocument.ID?, _ body: () async throws -> T) async rethrows -> T {
        guard let id else { return try await body() }
        holdDocument(id)
        defer { releaseDocument(id) }
        return try await body()
    }

    func holdDocument(_ id: WriterDocument.ID) {
        aiDocumentHolds[id, default: 0] += 1
        // A new document lives only in memory until something is in it; the agent's needs to exist on disk.
        if let document = document(id), document.isEmpty, !document.hasCustomTitle { saveDocument(id) }
    }

    func releaseDocument(_ id: WriterDocument.ID) {
        guard let count = aiDocumentHolds[id] else { return }
        aiDocumentHolds[id] = count > 1 ? count - 1 : nil
    }

    /// Whether a model writes into the document now (`writer.ai.*` of agents and chats count too).
    func isAIWorking(onDocument id: WriterDocument.ID) -> Bool {
        aiDocumentHolds[id] != nil || writerAIJobs.jobs.contains { $0.doc == id.uuidString }
    }

    /// The assistant's text when its editor closed (or showed something else) while it wrote at the end of the text:
    /// it goes to the end of the document, or of the slide or text field it was written into.
    func appendAIWriting(_ markdown: String, to id: WriterDocument.ID, slide slideID: UUID?) {
        let text = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let document = document(id) else { return }
        func joined(_ current: String) -> String {
            let current = current.trimmingCharacters(in: .whitespacesAndNewlines)
            return current.isEmpty ? text : current + "\n\n" + text
        }
        if let slideID {
            guard let deck = document.deck else { return }
            if let index = deck.index(of: slideID) {
                updateSlide(id, slideID, markdown: joined(deck.slides[index].markdown))
            } else if let field = deck.slides.lazy.compactMap({ $0.images.first { $0.id == slideID } }).first {
                updateSlide(id, slideID, markdown: joined(field.text ?? ""))
            }
        } else {
            updateDocument(id, markdown: joined(document.markdown))
        }
    }

    /// What the running agent does now, in its line ("Teilfrage 3 von 7").
    func noteAI(_ detail: String?) {
        aiActivity.note(detail)
    }

    func pauseAIJob(_ id: UUID) {
        aiActivity.pause(id)
    }

    func resumeAIJob(_ id: UUID) {
        aiActivity.resume(id)
    }

    func stopAIJob(_ id: UUID) {
        aiActivity.stop(id)
    }

    /// Shows what the agent works on: its chat, document, research …
    func openAIJob(_ id: UUID) {
        aiActivity.job(id)?.openAction?()
    }

    /// Starts a waiting order now, whatever it waits for.
    func startWaitingAIOrder(_ id: UUID) {
        aiActivity.startWaitingNow(id)
    }

    /// Drops a waiting order; its input gets back what the person wrote.
    func removeWaitingAIOrder(_ id: UUID) {
        aiActivity.removeWaiting(id)
    }

    /// Shows the agent in AgentSteps.
    func showAIJobInAgentSteps(_ id: UUID) {
        openAgentSteps(aiActivity.job(id)?.agentRunID.map(AgentSelection.run) ?? .activity(id))
    }
}
