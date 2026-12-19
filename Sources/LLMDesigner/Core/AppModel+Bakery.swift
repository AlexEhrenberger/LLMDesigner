import Foundation

/// CodeBakery: opening and managing the containers, and the model that works on a project. What the model writes goes
/// into the files at once; each answer can be taken back as a whole.
extension AppModel {
    // MARK: Opening

    static let bakeryLastKey = "codeBakeryLast"
    static let bakeryExpandedKey = "codeBakeryAusgeklappt"

    func openBakeryStudio(showing id: UUID? = nil, new: Bool = false, overview: Bool = false) {
        closeDocument()
        showChats()
        bakeries.loadIfNeeded()
        if new {
            selectedBakeryID = newBakery(open: false).id
        } else if let id, bakeries.bakery(id) != nil {
            selectedBakeryID = id
            noteSidebarActivity(id)
        } else if overview {
            selectedBakeryID = nil
        } else if selectedBakeryID.flatMap({ bakeries.bakery($0) }) == nil {
            selectedBakeryID = settings.string(forKey: Self.bakeryLastKey).flatMap(UUID.init(uuidString:)).flatMap { bakeries.bakery($0)?.id }
        }
        if let selectedBakeryID {
            bakeries.refresh(selectedBakeryID)
            setBakeryExpanded(selectedBakeryID, true)
        }
        bakeryStudioOpen = true
    }

    /// From the sidebar: the container opens, with `path` as the file shown.
    func selectBakery(_ id: UUID, file path: String? = nil) {
        if let path { openBakeryFile(path, in: id) }
        guard !(bakeryStudioOpen && selectedBakeryID == id) else { return }
        openBakeryStudio(showing: id)
    }

    func closeBakeryStudio() {
        bakeries.saveAll()
        if let selectedBakeryID { settings.set(selectedBakeryID.uuidString, forKey: Self.bakeryLastKey) }
        bakeryStudioOpen = false
    }

    func openBakeryFile(_ path: String, in id: UUID) {
        guard let file = bakeries.file(path, in: id) else { return }
        bakeries.records.update(id, touch: false) { $0.openPath = file.path }
    }

    /// The file the container shows: the one opened last, otherwise the start page.
    func shownBakeryFile(_ id: UUID) -> BakeryFile? {
        let files = bakeries.files(of: id)
        return files.first { $0.path == bakeries.bakery(id)?.openPath } ?? files.first { $0.kind != .picture } ?? files.first
    }

    func setBakeryExpanded(_ id: UUID, _ isExpanded: Bool) {
        guard bakeries.expanded.contains(id) != isExpanded else { return }
        if isExpanded { bakeries.refresh(id); bakeries.expanded.insert(id) } else { bakeries.expanded.remove(id) }
        let alive = bakeries.expanded.filter { bakeries.bakery($0) != nil }
        settings.set(alive.map(\.uuidString).sorted(), forKey: Self.bakeryExpandedKey)
    }

    /// At the start: the containers, and which of them stand open in the sidebar.
    func loadBakeries() {
        bakeries.loadIfNeeded()
        let saved = (settings.object(forKey: Self.bakeryExpandedKey) as? [String] ?? []).compactMap(UUID.init(uuidString:))
        bakeries.expanded = Set(saved.filter { bakeries.bakery($0) != nil })
        bakeries.expanded.forEach(bakeries.refresh)
    }

    func bakeryMatches(_ bakery: CodeBakery, _ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || bakery.displayTitle.localizedCaseInsensitiveContains(query)
            || bakeries.knownFiles(of: bakery.id).contains { $0.path.localizedCaseInsensitiveContains(query) }
    }

    // MARK: Managing

    @discardableResult
    func newBakery(title: String = "", open: Bool = true) -> CodeBakery {
        let made = bakeries.create(title: title, folder: newChatFolderID)
        if let folder = made.folderID { expandFolder(folder) }
        if open { openBakeryStudio(showing: made.id) }
        return made
    }

    func renameBakery(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard bakeries.bakery(id)?.title != title else { return }
        bakeries.records.update(id) { $0.title = title }
    }

    func moveBakery(_ id: UUID, to folderID: Folder.ID?, reveal: Bool = true) {
        guard let item = bakeries.bakery(id), item.folderID != folderID else { return }
        bakeries.records.update(id, touch: false) { $0.folderID = folderID }
        if reveal, let folderID { expandFolder(folderID) }
    }

    func moveBakeryToNewFolder(_ id: UUID) {
        moveBakery(id, to: createFolder(for: .chats))
    }

    /// Puts the container with its project into the Trash; ⌘Z brings both back.
    func deleteBakery(_ id: UUID, undo undoManager: UndoManager? = nil) {
        guard let restore = bakeries.delete(id) else { return }
        if selectedBakeryID == id { selectedBakeryID = nil }
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { _ in MainActor.assumeIsolated { restore() } }
        undoManager.setActionName("CodeBakery löschen")
    }

    /// A new file with what every file of its kind begins with, opened.
    func addBakeryFile(_ kind: BakeryFileKind, named name: String? = nil, to id: UUID) throws {
        guard let standard = name ?? kind.standardName else { return }
        var path = standard
        let stem = (standard as NSString).deletingPathExtension
        let ending = (standard as NSString).pathExtension
        var number = 2
        while bakeries.file(path, in: id) != nil {
            path = "\(stem)-\(number).\(ending)"
            number += 1
        }
        let change = try bakeries.write(Self.bakeryStarter(kind, title: bakeries.bakery(id)?.displayTitle ?? "", files: bakeries.files(of: id)), to: path, in: id)
        openBakeryFile(change.path, in: id)
    }

    static func bakeryStarter(_ kind: BakeryFileKind, title: String, files: [BakeryFile]) -> String {
        guard kind == .html else { return "" }
        let name = title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        return """
        <!DOCTYPE html>
        <html lang="de">
          <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <title>\(name)</title>
            <link rel="stylesheet" href="\(files.first { $0.kind == .css }?.path ?? "style.css")">
            <script src="\(files.first { $0.kind == .javascript }?.path ?? "script.js")" defer></script>
          </head>
          <body>
            <h1>\(name)</h1>
          </body>
        </html>

        """
    }

    /// Lays out the code files of a project (or one of them); returns the files that changed.
    @discardableResult
    func formatBakery(_ id: UUID, file path: String? = nil) -> [String] {
        bakeries.files(of: id).compactMap { file in
            guard path == nil || file.path == path, let language = file.language, let text = file.text else { return nil }
            let formatted = CodeFormatter.format(text, language: language)
            guard formatted != text, (try? bakeries.write(formatted, to: file.path, in: id)) != nil else { return nil }
            return file.path
        }
    }

    /// Opens the project in the browser: the page that is shown, otherwise the start page. Only the play button calls
    /// this; like the one of a code block it has no action, so no model and no agent can start code.
    func playBakery(_ id: UUID) {
        bakeries.saveFiles(of: id)
        guard let page = bakeryPage(id) else { return showNotice("Das Projekt hat noch keine HTML-Datei, die sich öffnen ließe.") }
        CodeRunner.run(bakeries.files(of: id), page: page, id: id, pictures: bakeries.projectURL(id))
    }

    func bakeryPage(_ id: UUID) -> String? {
        if let shown = shownBakeryFile(id), shown.kind == .html { return shown.path }
        return bakeries.files(of: id).first { $0.kind == .html }?.path
    }

    // MARK: The model

    /// What the person wrote at the bottom of a container, through the gate every input passes.
    func askBakery(_ id: UUID) {
        let text = (bakeries.drafts[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, bakeries.work[id] == nil, let bakery = bakeries.bakery(id) else { return }
        bakeries.drafts[id] = nil
        askAI("CodeBakery „\(Self.shortTitle(bakery.displayTitle))“: \(Self.shortTitle(text))", symbol: StudioApplication.bakery.symbol, origin: .bakery, text: text,
              refused: { [weak self] in
                  if self?.bakeries.drafts[id, default: ""].isEmpty == true { self?.bakeries.drafts[id] = text }
              }) { [weak self] in
            self?.bake(id, order: text)
        }
    }

    func bake(_ id: UUID, order: String) {
        guard let bakery = bakeries.bakery(id), bakeries.work[id] == nil else { return }
        bakeries.refresh(id)
        bakeries.work[id] = BakeryWork()
        bakeries.records.update(id) { $0.messages.append(BakeryMessage(role: .person, text: order)) }
        bakeries.tasks[id] = aiTask("CodeBakery „\(bakery.displayTitle)“", symbol: StudioApplication.bakery.symbol,
                                    stop: { [weak self] in self?.stopBaking(id) },
                                    open: { [weak self] in self?.openBakeryStudio(showing: id) }) { [weak self] in
            await self?.runBaking(id, order: order)
            self?.bakeries.work[id] = nil
            self?.bakeries.tasks[id] = nil
        }
    }

    func stopBaking(_ id: UUID) {
        bakeries.tasks[id]?.cancel()
    }

    private func runBaking(_ id: UUID, order: String) async {
        var reply = BakeryMessage(role: .ki, text: "")
        var taken = BakeryUndo(before: [:], after: [:])
        defer {
            // What came back goes into the talk, also when it was stopped half way.
            if !taken.before.isEmpty {
                taken.after = bakeries.texts(Array(taken.before.keys), in: id)
                bakeries.undo[reply.id] = taken
            }
            bakeries.records.update(id) { $0.messages.append(reply) }
        }
        do {
            guard let bakery = bakeries.bakery(id) else { return }
            let (client, model) = try studioModel()
            let files = bakeries.files(of: id)
            let project = BakeryPrompt.project(title: bakery.displayTitle, files: files, openPath: shownBakeryFile(id)?.path,
                                               pictureSize: { BakeryPrompt.pixelSize(self.bakeries.url($0, in: id)) }, budget: studioTextBudget)
            var messages = [ChatPayloadMessage(role: "system", content: BakeryPrompt.system)]
            messages += BakeryPrompt.history(bakery.messages.dropLast())
            let request = project.text + "\n\nAuftrag:\n" + order
            if messages.last?.role == "user" { messages[messages.count - 1].content += "\n\n" + request } else { messages.append(ChatPayloadMessage(role: "user", content: request)) }

            for round in 0..<2 {
                let raw = try await bakeryAnswer(id, client: client, model: model.id, messages: messages, isRepair: round > 0)
                let answer = BakeryAnswer.parse(raw)
                if round == 0 { reply.text = answer.words }
                let result = applyBakeryAnswer(answer, in: id, hidden: project.omitted, taken: &taken)
                for change in result.changes {
                    // A file the second answer corrected is named once.
                    if !reply.changes.contains(where: { $0.path == change.path }) { reply.changes.append(change) }
                }
                reply.problem = result.problems.isEmpty ? nil : result.problems.joined(separator: "\n")
                guard !result.problems.isEmpty, round == 0 else { break }
                messages.append(ChatPayloadMessage(role: "assistant", content: raw))
                messages.append(ChatPayloadMessage(role: "user", content: BakeryPrompt.repair(result.problems)))
            }
            nameBakery(id, after: order)
            if let first = reply.changes.first(where: { $0.kind != .geloescht }), bakeries.bakery(id)?.openPath.flatMap({ bakeries.file($0, in: id) }) == nil {
                openBakeryFile(bakeries.file("index.html", in: id)?.path ?? first.path, in: id)
            }
            if reply.text.isEmpty, reply.changes.isEmpty, reply.problem == nil { reply.problem = "Das Modell hat nichts geantwortet." }
        } catch {
            let stopped = error is CancellationError || Task.isCancelled
            if reply.text.isEmpty { reply.text = bakeries.work[id]?.words ?? "" }
            reply.problem = stopped ? "Angehalten." + (reply.changes.isEmpty ? " Die Dateien sind unverändert." : "") : error.localizedDescription
        }
    }

    private func bakeryAnswer(_ id: UUID, client: LLMClient, model: String, messages: [ChatPayloadMessage], isRepair: Bool) async throws -> String {
        let words = bakeries.work[id]?.words ?? ""
        let outcome = await StreamRound.read(client.streamChat(model: model, messages: messages, temperature: 0.3), interval: .milliseconds(200)) { [weak self] round in
            guard let self, self.bakeries.work[id] != nil else { return }
            let answer = BakeryAnswer.parse(ThinkingSplitter.split(round.raw).content)
            let work = BakeryWork(words: isRepair ? words : answer.words, ready: answer.steps.map(\.path), writing: answer.unfinished,
                                  writtenLines: answer.unfinishedLines, isRepairing: isRepair)
            self.bakeries.work[id] = work
            self.noteAI(work.writing.map { "\($0), Zeile \(work.writtenLines)" } ?? "Antwortet")
        }
        try Task.checkCancellation()
        if let error = outcome.error { throw error }
        return ThinkingSplitter.split(outcome.round.raw).content
    }

    /// Puts an answer into the project. `hidden`: files the model was told of without seeing their contents. The rules
    /// stand here, not in the prompt: what they refuse stays out, whatever the model was told by a file it read.
    func applyBakeryAnswer(_ answer: BakeryAnswer, in id: UUID, hidden: Set<String> = [], taken: inout BakeryUndo) -> (changes: [BakeryChange], problems: [String]) {
        var changes: [BakeryChange] = []
        var problems: [String] = []
        for step in answer.steps {
            do {
                let path = try BakeryPath.checked(step.path)
                let known = bakeries.file(path, in: id)
                let place = known?.path ?? path
                guard BakeryFileKind(path: path) != .picture else {
                    problems.append("\(path): Grafiken legt der Mensch selbst ab. Zeichne stattdessen mit CSS oder mit SVG im HTML.")
                    continue
                }
                let before = known?.text
                if case .delete = step {
                    guard known != nil else { continue }
                    try bakeries.delete(place, in: id)
                    if !taken.before.keys.contains(place) { taken.before[place] = .some(before) }
                    changes.append(BakeryChange(path: place, kind: .geloescht))
                    continue
                }
                if hidden.contains(place) { problems.append("\(place): Der Inhalt passte nicht in die Anfrage, deshalb bleibt die Datei, wie sie ist."); continue }
                var text: String
                switch step {
                case .write(_, let whole):
                    text = whole
                case .edit(_, let edits):
                    guard let before else { problems.append("\(path): Die Datei gibt es nicht, in ihr lässt sich nichts ersetzen."); continue }
                    guard let edited = BakeryRules.applying(edits, to: before) else {
                        problems.append("\(place): Ein Suchtext steht nicht genau einmal in der Datei.")
                        continue
                    }
                    text = edited
                case .delete:
                    continue
                }
                if let problem = Self.bakeryObjection(to: text, path: place, replacing: before) { problems.append("\(place): \(problem)"); continue }
                if let language = known?.language ?? BakeryFile(path: place, kind: BakeryFileKind(path: place) ?? .text).language {
                    text = CodeFormatter.format(text, language: language)
                }
                let change = try bakeries.write(text, to: place, in: id)
                if !taken.before.keys.contains(place) { taken.before[place] = .some(before) }
                changes.append(change)
            } catch {
                problems.append("\(step.path): \(error.localizedDescription)")
            }
        }
        if let cut = answer.unfinished { problems.append("\(cut): Die Antwort brach mitten in der Datei ab.") }
        return (changes, problems)
    }

    /// Why code from a model or another agent doesn't go into a project; nil when it may.
    static func bakeryObjection(to text: String, path: String, replacing before: String?) -> String? {
        let kind = BakeryFileKind(path: path) ?? .text
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Der Code-Block ist leer." }
        if BakeryRules.leavesOut(text), before.map(BakeryRules.leavesOut) != true { return "Es fehlen Teile der Datei (ein Platzhalter wie „Rest wie bisher“ steht darin)." }
        if let address = BakeryRules.externalPackage(in: text, kind: kind), before.flatMap({ BakeryRules.externalPackage(in: $0, kind: kind) }) != address {
            return "Sie lädt ein Paket aus dem Netz (\(address)). Eine CodeBakery kommt ohne aus."
        }
        return nil
    }

    /// A container without a name takes the page's title, or the first order's words.
    private func nameBakery(_ id: UUID, after order: String) {
        guard let bakery = bakeries.bakery(id), bakery.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var name = ""
        if let page = bakeries.files(of: id).first(where: { $0.kind == .html })?.text,
           let range = page.range(of: "(?i)(?<=<title>)[^<]{1,80}(?=</title>)", options: .regularExpression) {
            name = page[range].trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "&amp;", with: "&")
        }
        renameBakery(id, to: name.isEmpty || name == bakery.displayTitle ? Self.shortTitle(order) : name)
    }

    /// Takes the changes of an answer back, or puts them in again. Files that were worked on since would lose that
    /// work, so without `overwriting` they stop it.
    func toggleBakeryChange(_ messageID: UUID, in id: UUID, overwriting: Bool = false) throws {
        guard var state = bakeries.undo[messageID], bakeries.work[id] == nil else { return }
        let (from, to) = state.isUndone ? (state.before, state.after) : (state.after, state.before)
        let now = bakeries.texts(Array(from.keys), in: id)
        let changed = from.keys.filter { now[$0] != from[$0] }.sorted()
        guard overwriting || changed.isEmpty else { throw BakeryError.changedSince(changed) }
        try bakeries.apply(to, in: id)
        state.isUndone.toggle()
        bakeries.undo[messageID] = state
    }

    func clearBakeryTalk(_ id: UUID, undo undoManager: UndoManager? = nil) {
        bakeries.records.change(id, "Gespräch leeren", undo: undoManager) { $0.messages = [] }
    }
}
