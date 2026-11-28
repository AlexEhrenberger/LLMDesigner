import Foundation
import LLMDProtocol

// Several Learning Studios ("Studium", "Sprachen"): every other learning action works on the open one (its
// disciplines, pauses, settings and study), while courses are found by id in all of them.

extension ActionRegistry {
    func registerLearningStudioActions() {
        register(LearningStudiosListAction.self)
        register(LearningStudiosCreateAction.self)
        register(LearningStudiosSelectAction.self)
    }
}

let learningStudioProperty: JSONSchema = .string("Learning Studio (ID oder Name)")

extension AppModel {
    func actionLearningStudio(_ reference: String) throws -> LearningSpace {
        learning.loadSpacesIfNeeded()
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: reference) {
            guard let space = learning.space(id) else { throw RPCError.notFound("Learning Studio \(reference) gibt es nicht.") }
            return space
        }
        let found = learning.spaces.filter { $0.displayName.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        if found.count == 1 { return found[0] }
        let partial = learning.spaces.filter { $0.displayName.localizedCaseInsensitiveContains(reference) }
        if partial.count == 1 { return partial[0] }
        if found.count + partial.count > 1 { throw RPCError.invalidParams("„\(reference)“ passt auf mehrere Learning Studios; bitte die ID angeben.") }
        throw RPCError.notFound("Kein Learning Studio heißt „\(reference)“.")
    }
}

struct LearningStudiosListAction: LLMDAction {
    struct Item: Encodable, Sendable {
        var id: String
        var name: String
        var symbol: String
        var open: Bool
        var disciplines: Int
        var courses: Int
    }
    struct Output: Encodable, Sendable {
        var studios: [Item]
    }
    static let descriptor = ActionDescriptor(
        id: "learning.studios.list", summary: "Listet die Learning Studios der Bibliothek (z. B. Studium, Sprachen) mit Disziplinen und Kursen; open ist das geöffnete, auf das sich die anderen learning-Actions beziehen",
        kind: .read, security: .plainRead, output: .freeObject(), example: "llmd learning studios list", groups: ["learning.core"]
    )
    static func run(_ args: NoArgs, context: ActionContext) async throws -> Output {
        let library = context.app.learning
        library.loadIfNeeded()
        return Output(studios: library.spaces.map { space in
            Item(id: space.id.uuidString, name: space.displayName, symbol: space.symbol, open: space.id == library.currentSpaceID,
                 disciplines: space.state.disciplines.count, courses: library.courses(ofSpace: space.id).count)
        })
    }
}

struct LearningStudiosCreateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var name: String
        var symbol: String?
        var color: String?
    }
    static let descriptor = ActionDescriptor(
        id: "learning.studios.create", summary: "Legt ein weiteres Learning Studio an (eigener Garten, eigene Einstellungen und Pausen) und macht es zum geöffneten",
        kind: .write, security: .localWrite,
        input: .object(["name": .string("Name, z. B. Sprachen"), "symbol": .choice(LearningSpace.symbols, "Symbol in der Seitenleiste"), "color": ProjectArgs.colorSchema],
                       required: ["name"]),
        output: .freeObject(), example: "llmd learning studios create --name Sprachen", groups: ["learning.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw RPCError.invalidParams("Der Name fehlt.") }
        if let symbol = args.symbol, !LearningSpace.symbols.contains(symbol) { throw RPCError.invalidParams("Unbekanntes Symbol „\(symbol)“.") }
        let color = try ProjectArgs.color(args.color) ?? nil
        let library = context.app.learning
        library.loadIfNeeded()
        let before = library.currentSpaceID
        let made = library.addSpace(name: name, symbol: args.symbol ?? "leaf", color: color ?? .green)
        library.selectSpace(made.id)
        context.undoGroup.add(UndoStep(label: "Learning Studio anlegen", undo: { [weak library] in
            library?.selectSpace(before)
            library?.removeSpace(made.id)
        }, redo: { [weak library] in
            library?.restoreSpace(made)
            library?.selectSpace(made.id)
        }))
        return OKOutput(id: made.id.uuidString, message: made.displayName)
    }
}

struct LearningStudiosSelectAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var studio: String
        var open: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "learning.studios.select", summary: "Macht ein Learning Studio zum geöffneten: Garten, Disziplinen, Pausen und Einstellungen der anderen learning-Actions beziehen sich danach darauf",
        kind: .write, security: .localWrite,
        input: .object(["studio": learningStudioProperty, "open": .boolean("Auch in der App zeigen")], required: ["studio"]),
        output: .freeObject(), example: "llmd learning studios select --studio Sprachen", groups: ["learning.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let space = try app.actionLearningStudio(args.studio)
        let library = app.learning
        let before = library.currentSpaceID
        if args.open == true { app.openLearningStudio(studio: space.id) } else { library.selectSpace(space.id) }
        context.undoGroup.add(UndoStep(label: "Learning Studio wechseln", undo: { [weak library] in library?.selectSpace(before) },
                                       redo: { [weak library] in library?.selectSpace(space.id) }))
        return OKOutput(id: space.id.uuidString, message: space.displayName)
    }
}
