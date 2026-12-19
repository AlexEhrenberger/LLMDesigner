import Foundation
import LLMDProtocol

// CodeBakery for agents: reading and writing the files of a web project. There is no action that opens the project in
// the browser: only the person starts code.

extension ActionRegistry {
    func registerBakeryActions() {
        register(BakeryListAction.self)
        register(BakeryReadAction.self)
        register(BakeryCreateAction.self)
        register(BakeryRenameAction.self)
        register(BakeryDeleteAction.self)
        register(BakeryFileReadAction.self)
        register(BakeryFileWriteAction.self)
        register(BakeryFileReplaceAction.self)
        register(BakeryFileRenameAction.self)
        register(BakeryFileDeleteAction.self)
        register(BakeryImageAddAction.self)
        register(BakeryFormatAction.self)
        register(BakeryStudioOpenAction.self)
        register(BakeryStudioCloseAction.self)
    }
}

private let bakeryProperty: JSONSchema = .string("CodeBakery (ID oder Name)")
private let fileProperty: JSONSchema = .string("Datei im Projekt, z. B. index.html oder Bilder/logo.png")

extension AppModel {
    func actionBakery(_ reference: String) throws -> CodeBakery {
        bakeries.loadIfNeeded()
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: reference) {
            guard let found = bakeries.bakery(id) else { throw RPCError.notFound("Die CodeBakery \(reference) gibt es nicht.") }
            return found
        }
        let all = bakeries.records.records
        let found = all.filter { $0.displayTitle.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        if found.count == 1 { return found[0] }
        let partial = all.filter { !reference.isEmpty && $0.displayTitle.localizedCaseInsensitiveContains(reference) }
        if found.isEmpty, partial.count == 1 { return partial[0] }
        if found.isEmpty, partial.isEmpty { throw RPCError.notFound("Eine CodeBakery „\(reference)“ gibt es nicht.") }
        throw RPCError.ambiguous("Mehrere CodeBakerys passen zu „\(reference)“. Bitte die ID verwenden.", candidates: (found.isEmpty ? partial : found).map(\.id.uuidString))
    }

    /// The container for a change: not while the model works on it, whose answer was made for the files as they were.
    fileprivate func actionBakeryToChange(_ reference: String) throws -> CodeBakery {
        let bakery = try actionBakery(reference)
        guard bakeries.work[bakery.id] == nil else { throw RPCError.invalidTarget("Die KI arbeitet gerade an „\(bakery.displayTitle)“.") }
        bakeries.refresh(bakery.id)
        return bakery
    }

    fileprivate func actionBakeryFile(_ path: String, in bakery: CodeBakery) throws -> BakeryFile {
        guard let file = bakeries.file(path, in: bakery.id) else { throw RPCError.notFound(BakeryError.missing(path).localizedDescription) }
        return file
    }

    /// One change of files as a step that can be taken back.
    fileprivate func bakeryStep(_ label: String, _ id: UUID, before: [String: String?], after: [String: String?]) -> UndoStep {
        UndoStep(label: label, undo: { [weak self] in try? self?.bakeries.apply(before, in: id) }, redo: { [weak self] in try? self?.bakeries.apply(after, in: id) })
    }
}

/// What the project refuses is the caller's mistake, said in the rule's own words.
@MainActor
private func checked<T>(_ body: () throws -> T) throws -> T {
    do { return try body() } catch let error as RPCError { throw error } catch { throw RPCError.invalidParams(error.localizedDescription) }
}

struct BakeryFileOutput: Encodable, Sendable {
    var path: String
    var kind: String
    var bytes: Int
    var lines: Int?

    init(_ file: BakeryFile) {
        path = file.path
        kind = file.kind.label
        bytes = file.bytes
        lines = file.text.map { $0.isEmpty ? 0 : $0.components(separatedBy: "\n").count - ($0.hasSuffix("\n") ? 1 : 0) }
    }
}

struct BakeryOutput: Encodable, Sendable {
    var id: String
    var title: String
    var files: [BakeryFileOutput]
}

extension AppModel {
    fileprivate func bakeryOutput(_ bakery: CodeBakery) -> BakeryOutput {
        BakeryOutput(id: bakery.id.uuidString, title: bakery.displayTitle, files: bakeries.files(of: bakery.id).map(BakeryFileOutput.init))
    }
}

// MARK: - Containers

struct BakeryListAction: LLMDAction {
    struct Args: Decodable, Sendable { var query: String? }
    struct Output: Encodable, Sendable { var bakeries: [BakeryOutput] }
    static let descriptor = ActionDescriptor(
        id: "bakery.list", summary: "Listet die CodeBakerys (Web-Projekte) mit ihren Dateien", kind: .read, security: .plainRead,
        input: .object(["query": .string("Suche im Namen")]), output: .freeObject(), example: "llmd bakery list", groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        app.bakeries.loadIfNeeded()
        let query = (args.query ?? "").trimmingCharacters(in: .whitespaces)
        return Output(bakeries: app.bakeries.records.records.filter { query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query) }.map(app.bakeryOutput))
    }
}

struct BakeryReadAction: LLMDAction {
    struct Args: Decodable, Sendable { var bakery: String }
    struct Message: Encodable, Sendable {
        var role: String
        var text: String
        var changes: [String]
    }
    struct Output: Encodable, Sendable {
        var id: String
        var title: String
        var files: [BakeryFileOutput]
        var messages: [Message]
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.read", summary: "Zeigt eine CodeBakery: ihre Dateien und das Gespräch mit der KI (Inhalte: bakery.file.read)", kind: .read, security: .foreignRead,
        input: .object(["bakery": bakeryProperty], required: ["bakery"]), output: .freeObject(), example: "llmd bakery read --bakery Memory", groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let bakery = try app.actionBakery(args.bakery)
        let summary = app.bakeryOutput(bakery)
        return Output(id: summary.id, title: summary.title, files: summary.files, messages: bakery.messages.suffix(20).map { message in
            Message(role: message.role.rawValue, text: message.text, changes: message.changes.map { "\($0.path) \($0.kind.label)" })
        })
    }
}

struct BakeryCreateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var title: String
        var open: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.create", summary: "Legt eine leere CodeBakery für ein Web-Projekt an (Dateien danach mit bakery.file.write)", kind: .write, security: .localWrite,
        input: .object(["title": .string("Name des Projekts"), "open": .boolean("In der App öffnen")], required: ["title"]), output: .freeObject(),
        example: "llmd bakery create --title Memory", groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let title = args.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw RPCError.invalidParams("Der Name fehlt.") }
        let made = app.newBakery(title: title, open: args.open == true)
        var restore: (@MainActor () -> Void)?
        context.undoGroup.add(UndoStep(label: "CodeBakery anlegen", undo: { [weak app] in
            restore = app?.bakeries.delete(made.id)
            if app?.selectedBakeryID == made.id { app?.selectedBakeryID = nil }
        }, redo: { restore?() }))
        return OKOutput(id: made.id.uuidString)
    }
}

struct BakeryRenameAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var title: String
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.rename", summary: "Benennt eine CodeBakery um", kind: .write, security: .localWrite,
        input: .object(["bakery": bakeryProperty, "title": .string("Neuer Name")], required: ["bakery", "title"]), output: .freeObject()
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try app.actionBakery(args.bakery)
        let title = args.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw RPCError.invalidParams("Der Name fehlt.") }
        app.renameBakery(bakery.id, to: title)
        context.undoGroup.add(UndoStep(label: "CodeBakery umbenennen", undo: { [weak app] in app?.renameBakery(bakery.id, to: bakery.title) },
                                       redo: { [weak app] in app?.renameBakery(bakery.id, to: title) }))
        return OKOutput(id: bakery.id.uuidString)
    }
}

struct BakeryDeleteAction: LLMDAction {
    struct Args: Decodable, Sendable { var bakery: String }
    static let descriptor = ActionDescriptor(
        id: "bakery.delete", summary: "Legt eine CodeBakery mit allen Dateien in den Papierkorb", kind: .destructive, security: .destructive,
        input: .object(["bakery": bakeryProperty], required: ["bakery"]), output: .freeObject()
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        ActionPreflight(target: try context.app.actionBakery(args.bakery).displayTitle)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try app.actionBakeryToChange(args.bakery)
        var restore = app.bakeries.delete(bakery.id)
        if app.selectedBakeryID == bakery.id { app.selectedBakeryID = nil }
        context.undoGroup.add(UndoStep(label: "CodeBakery löschen", undo: { restore?() }, redo: { [weak app] in restore = app?.bakeries.delete(bakery.id) }))
        return OKOutput(id: bakery.id.uuidString)
    }
}

// MARK: - Files

struct BakeryFileReadAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var file: String
    }
    struct Output: Encodable, Sendable {
        var path: String
        var kind: String
        var text: String
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.file.read", summary: "Liest eine Code- oder Textdatei einer CodeBakery", kind: .read, security: .foreignRead,
        input: .object(["bakery": bakeryProperty, "file": fileProperty], required: ["bakery", "file"]), output: .freeObject(),
        example: "llmd bakery file read --bakery Memory --file index.html", groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let file = try app.actionBakeryFile(args.file, in: try app.actionBakery(args.bakery))
        guard let text = file.text else { throw RPCError.invalidTarget(BakeryError.notText(file.path).localizedDescription) }
        return Output(path: file.path, kind: file.kind.label, text: text)
    }
}

struct BakeryFileWriteAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var file: String
        var text: String
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.file.write",
        summary: "Schreibt eine ganze Datei (html, css, js, json, txt, md) in eine CodeBakery, neu oder als Ersatz; Code wird dabei formatiert. Keine Pakete aus dem Netz, kein type=module.",
        kind: .write, security: .localWrite,
        input: .object(["bakery": bakeryProperty, "file": fileProperty, "text": .string("Der vollständige Inhalt")], required: ["bakery", "file", "text"]), output: .freeObject(),
        example: "llmd bakery file write --bakery Memory --file style.css --text 'body { margin: 0; }'", groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try app.actionBakeryToChange(args.bakery)
        return try checked { try app.writeFromAction(args.text, to: args.file, in: bakery, label: "Datei schreiben", context: context) }
    }
}

struct BakeryFileReplaceAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var file: String
        var search: String
        var replacement: String
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.file.replace", summary: "Ersetzt ganze Zeilen einer Datei. Der Suchtext muss genau einmal vorkommen.", kind: .write, security: .localWrite,
        input: .object(["bakery": bakeryProperty, "file": fileProperty, "search": .string("Die alten Zeilen, wie sie in der Datei stehen"), "replacement": .string("Die neuen Zeilen; leer: löschen")],
                       required: ["bakery", "file", "search", "replacement"]), output: .freeObject(), groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try app.actionBakeryToChange(args.bakery)
        let file = try app.actionBakeryFile(args.file, in: bakery)
        guard let text = file.text else { throw RPCError.invalidTarget(BakeryError.notText(file.path).localizedDescription) }
        guard let edited = BakeryRules.applying([.init(search: args.search, replacement: args.replacement)], to: text) else {
            throw RPCError.invalidParams("Der Suchtext steht nicht genau einmal in „\(file.path)“.")
        }
        return try checked { try app.writeFromAction(edited, to: file.path, in: bakery, label: "Zeilen ersetzen", context: context) }
    }
}

extension AppModel {
    fileprivate func writeFromAction(_ text: String, to rawPath: String, in bakery: CodeBakery, label: String, context: ActionContext) throws -> OKOutput {
        let path = try BakeryPath.checked(rawPath)
        let known = bakeries.file(path, in: bakery.id)
        if let problem = Self.bakeryObjection(to: text, path: path, replacing: known?.text) { throw RPCError.invalidParams("\(path): \(problem)") }
        let language = BakeryFile(path: path, kind: BakeryFileKind(path: path) ?? .text).language
        let change = try bakeries.write(language.map { CodeFormatter.format(text, language: $0) } ?? text, to: path, in: bakery.id)
        bakeries.saveFiles(of: bakery.id)
        context.undoGroup.add(bakeryStep(label, bakery.id, before: [change.path: known?.text], after: bakeries.texts([change.path], in: bakery.id)))
        return OKOutput(id: bakery.id.uuidString, message: "\(change.path) \(change.kind.label)")
    }
}

struct BakeryFileRenameAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var file: String
        var name: String
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.file.rename", summary: "Benennt eine Datei um oder verschiebt sie in einen Ordner des Projekts; Verweise in anderen Dateien bleiben unverändert", kind: .write, security: .localWrite,
        input: .object(["bakery": bakeryProperty, "file": fileProperty, "name": .string("Neuer Name, z. B. css/style.css")], required: ["bakery", "file", "name"]),
        output: .freeObject(), groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try app.actionBakeryToChange(args.bakery)
        let file = try app.actionBakeryFile(args.file, in: bakery)
        let name = try checked { try app.bakeries.rename(file.path, to: args.name, in: bakery.id) }
        context.undoGroup.add(UndoStep(label: "Datei umbenennen", undo: { [weak app] in _ = try? app?.bakeries.rename(name, to: file.path, in: bakery.id) },
                                       redo: { [weak app] in _ = try? app?.bakeries.rename(file.path, to: name, in: bakery.id) }))
        return OKOutput(id: bakery.id.uuidString, message: name)
    }
}

struct BakeryFileDeleteAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var file: String
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.file.delete", summary: "Legt eine Datei einer CodeBakery in den Papierkorb", kind: .destructive, security: .destructive,
        input: .object(["bakery": bakeryProperty, "file": fileProperty], required: ["bakery", "file"]), output: .freeObject(), groups: ["bakery.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let bakery = try context.app.actionBakery(args.bakery)
        return ActionPreflight(target: "\(try context.app.actionBakeryFile(args.file, in: bakery).path) in „\(bakery.displayTitle)“")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try app.actionBakeryToChange(args.bakery)
        let file = try app.actionBakeryFile(args.file, in: bakery)
        var trashed = try checked { try app.bakeries.delete(file.path, in: bakery.id) }
        context.undoGroup.add(UndoStep(label: "Datei löschen", undo: { [weak app] in
            if let place = trashed { app?.bakeries.restore(file.path, from: place, in: bakery.id) }
        }, redo: { [weak app] in trashed = (try? app?.bakeries.delete(file.path, in: bakery.id)) ?? nil }))
        return OKOutput(id: bakery.id.uuidString, message: "\(file.path) gelöscht")
    }
}

struct BakeryImageAddAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var path: String
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.image.add", summary: "Kopiert eine Grafik (png, jpg, gif, webp, svg, avif, ico) in den Ordner Bilder des Projekts; die Antwort nennt den Pfad für den Code", kind: .write, security: .localWrite,
        input: .object(["bakery": bakeryProperty, "path": .string("Pfad der Grafik auf diesem Mac")], required: ["bakery", "path"]), output: .freeObject(),
        example: "llmd bakery image add --bakery Memory --path ~/logo.png"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        var check = ActionPreflight(target: args.path)
        // A model or a client names a path: the copy would bring any picture of this Mac into a project it can work with.
        if context.channel.asksBeforeReadingFiles { check.needsConsent = "Eine Grafik von dieser Stelle der Festplatte käme in die Bibliothek." }
        return check
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try app.actionBakeryToChange(args.bakery)
        let file = ActionExportFolder.expanded(args.path)
        guard FileManager.default.fileExists(atPath: file.path) else { throw RPCError.notFound("Die Datei gibt es nicht: \(file.path)") }
        let path = try checked { try app.bakeries.addPicture(from: file, in: bakery.id) }
        var trashed: URL?
        context.undoGroup.add(UndoStep(label: "Grafik hinzufügen", undo: { [weak app] in trashed = (try? app?.bakeries.delete(path, in: bakery.id)) ?? nil },
                                       redo: { [weak app] in if let place = trashed { app?.bakeries.restore(path, from: place, in: bakery.id) } }))
        return OKOutput(id: bakery.id.uuidString, message: path)
    }
}

struct BakeryFormatAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String
        var file: String?
    }
    struct Output: Encodable, Sendable { var changed: [String] }
    static let descriptor = ActionDescriptor(
        id: "bakery.format", summary: "Formatiert HTML, CSS und JavaScript einer CodeBakery (nur Einzüge, Leerzeichen und Zeilenumbrüche)", kind: .write, security: .localWrite,
        input: .object(["bakery": bakeryProperty, "file": .string("Nur diese Datei; weglassen: alle")], required: ["bakery"]), output: .freeObject(), groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let bakery = try app.actionBakeryToChange(args.bakery)
        let file = try args.file.map { try app.actionBakeryFile($0, in: bakery).path }
        let before = app.bakeries.texts(app.bakeries.files(of: bakery.id).filter(\.isCode).map(\.path), in: bakery.id)
        let changed = app.formatBakery(bakery.id, file: file)
        if !changed.isEmpty {
            context.undoGroup.add(app.bakeryStep("Formatieren", bakery.id, before: before.filter { changed.contains($0.key) }, after: app.bakeries.texts(changed, in: bakery.id)))
        }
        return Output(changed: changed)
    }
}

// MARK: - The studio

struct BakeryStudioOpenAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var bakery: String?
        var file: String?
    }
    static let descriptor = ActionDescriptor(
        id: "bakery.studio.open", summary: "Öffnet CodeBakery in der App, auf Wunsch bei einem Projekt und einer Datei", kind: .read, security: .plainRead,
        input: .object(["bakery": bakeryProperty, "file": fileProperty]), output: .freeObject(), groups: ["bakery.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let bakery = try args.bakery.map { try app.actionBakery($0) }
        if let bakery, let file = args.file { app.openBakeryFile(try app.actionBakeryFile(file, in: bakery).path, in: bakery.id) }
        app.openBakeryStudio(showing: bakery?.id, overview: bakery == nil)
        return OKOutput(id: bakery?.id.uuidString)
    }
}

struct BakeryStudioCloseAction: LLMDAction {
    static let descriptor = ActionDescriptor(id: "bakery.studio.close", summary: "Schließt CodeBakery", kind: .read, security: .plainRead, output: .freeObject())
    static func run(_ args: NoArgs, context: ActionContext) async throws -> OKOutput {
        context.app.closeBakeryStudio()
        return OKOutput()
    }
}
