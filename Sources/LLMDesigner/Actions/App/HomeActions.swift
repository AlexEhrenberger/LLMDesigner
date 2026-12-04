import Foundation
import LLMDProtocol

extension ActionRegistry {
    func registerHomeActions() {
        register(ViewHomeAction.self)
        register(ViewRecentListAction.self)
        register(ViewRecentOpenAction.self)
        register(ViewRecentClearAction.self)
    }
}

/// The start page, as the cross of every application leads to it.
struct ViewHomeAction: LLMDAction {
    typealias Output = OKOutput
    static let descriptor = ActionDescriptor(
        id: "view.home", summary: "Zeigt die Startseite: Eingabe für einen neuen Chat, die Applikationen und zuletzt Geöffnetes; schließt, was offen ist",
        kind: .read, security: .plainRead, output: .freeObject(), example: "llmd view home"
    )
    static func run(_ args: NoArgs, context: ActionContext) async throws -> Output {
        context.app.goHome()
        return OKOutput()
    }
}

/// An entry of the list as agents read it.
struct RecentEntryInfo: Encodable, Sendable {
    var index: Int
    /// "dokument", "note", "kalender" … (see `RecentItem.Kind`).
    var kind: String
    var id: String?
    var title: String
    /// What it is: "Präsentation", "Kalender" …
    var detail: String
    var application: String
    var openedAt: Date
    var locked: Bool?
}

/// Entries addressed by agents: a position from `view.recent.list` or an item's ID.
struct RecentReference: Decodable, Sendable {
    var index: Int?
    var id: String?

    @MainActor
    func entry(in app: AppModel) throws -> HomeRecentEntry {
        let entries = app.recentHomeEntries(limit: RecentItems.limit)
        if let index {
            guard entries.indices.contains(index - 1) else {
                throw RPCError.notFound("Die Liste hat \(entries.count) Einträge, Nummer \(index) gibt es nicht.")
            }
            return entries[index - 1]
        }
        if let id = id?.trimmingCharacters(in: .whitespaces), !id.isEmpty {
            if let found = entries.first(where: { $0.item.id?.uuidString.caseInsensitiveCompare(id) == .orderedSame }) { return found }
            // Studios without items are named by their kind.
            if let found = entries.first(where: { $0.item.id == nil && $0.item.kind.rawValue == id.lowercased() }) { return found }
            throw RPCError.notFound("„\(id)“ steht nicht in der Liste des zuletzt Geöffneten.")
        }
        throw RPCError.invalidParams("Bitte index oder id angeben.")
    }
}

struct ViewRecentListAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var limit: Int?
    }
    struct Output: Encodable, Sendable {
        var entries: [RecentEntryInfo]
    }
    static let descriptor = ActionDescriptor(
        id: "view.recent.list", summary: "Listet, was zuletzt geöffnet war (Dokumente, Präsentationen, Notes, Kalender …), das Neueste zuerst",
        kind: .read, security: .plainRead,
        input: .object(["limit": .integer("Höchstens so viele; Standard 8", minimum: 1, maximum: RecentItems.limit)]),
        output: .freeObject(), example: "llmd view recent list --json"
    )
    private static func entries(_ args: Args, _ app: AppModel) -> [HomeRecentEntry] {
        app.recentHomeEntries(limit: min(max(args.limit ?? 8, 1), RecentItems.limit))
    }
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        // Titles are read; one of a foreign document counts as foreign.
        let app = context.app
        let foreign = entries(args, app).contains { $0.item.kind == .document && ($0.item.id.flatMap { app.document($0) }?.isForeign ?? false) }
        return ActionPreflight(readsUntrusted: foreign)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        Output(entries: entries(args, context.app).enumerated().map { index, entry in
            RecentEntryInfo(index: index + 1, kind: entry.item.kind.rawValue, id: entry.item.id?.uuidString, title: entry.title, detail: entry.detail,
                            application: entry.item.kind.application.title, openedAt: entry.item.openedAt, locked: entry.isLocked ? true : nil)
        })
    }
}

struct ViewRecentOpenAction: LLMDAction {
    typealias Args = RecentReference
    typealias Output = OKOutput
    static let descriptor = ActionDescriptor(
        id: "view.recent.open", summary: "Öffnet einen Eintrag aus view.recent.list dort, wo er offen war",
        kind: .read, security: .plainRead,
        input: .object(["index": .integer("Position in view.recent.list, ab 1", minimum: 1), "id": .string("ID des Elements, oder die Art bei Applikationen (citation, data, git, agenten)")]),
        output: .freeObject(), example: "llmd view recent open --index 1"
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let entry = try args.entry(in: context.app)
        guard !entry.isLocked else { throw RPCError.invalidTarget(FinanceFirewall.reason) }
        guard context.app.openRecent(entry.id) else { throw RPCError.notFound("„\(entry.title)“ gibt es nicht mehr.") }
        return OKOutput(id: entry.item.id?.uuidString, message: entry.title)
    }
}

struct ViewRecentClearAction: LLMDAction {
    typealias Output = OKOutput
    static let descriptor = ActionDescriptor(
        id: "view.recent.clear", summary: "Leert die Liste des zuletzt Geöffneten auf der Startseite; die Elemente selbst bleiben",
        kind: .write, security: .localWrite, output: .freeObject(), example: "llmd view recent clear"
    )
    static func run(_ args: NoArgs, context: ActionContext) async throws -> Output {
        let app = context.app
        let before = app.clearRecentItems()
        let after = app.recentItems
        context.undoGroup.add(UndoStep(label: "Liste leeren", undo: { app.setRecentItems(before) }, redo: { app.setRecentItems(after) }))
        return OKOutput()
    }
}
