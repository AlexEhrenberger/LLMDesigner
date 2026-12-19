import Foundation
import LLMDProtocol

extension ActionRegistry {
    func registerChatLinkActions() {
        register(ChatLinksListAction.self)
        register(ChatLinksAddAction.self)
        register(ChatLinksRemoveAction.self)
    }
}

private let linkProperties: [String: JSONSchema] = [
    "chat": .string("Chat (ID oder Titel)"),
    "doc": .string("Writer-Dokument (ID oder Titel)"),
    "deck": .string("Präsentation (ID oder Titel)"),
    "note": .string("Note (ID oder Titel)"),
    "research": .string("Recherche mit Bericht (ID oder Titel)"),
]

struct ChatLinkArgs: Decodable, Sendable {
    var chat: String
    var doc: String?
    var deck: String?
    var note: String?
    var research: String?

    /// The things the call names, at least one.
    @MainActor
    func links(app: AppModel) throws -> [ChatLink] {
        var links: [ChatLink] = []
        if let doc { links.append(ChatLink(kind: .document, id: try app.actionDocument(doc).id)) }
        if let deck { links.append(ChatLink(kind: .presentation, id: try app.actionDocument(deck, presentation: true).id)) }
        if let note { links.append(ChatLink(kind: .note, id: try app.actionNote(note).id)) }
        if let research {
            let item = try app.actionResearch(research)
            guard !item.report.isEmpty else { throw RPCError.invalidTarget("Die Recherche „\(item.displayTitle)“ hat noch keinen Bericht.") }
            links.append(ChatLink(kind: .research, id: item.id))
        }
        guard !links.isEmpty else { throw RPCError.invalidParams("Bitte doc, deck, note oder research angeben.") }
        return links
    }
}

struct ChatLinksOutput: Encodable, Sendable {
    struct Item: Encodable, Sendable {
        var kind: String
        var id: String
        var title: String
    }
    var links: [Item]

    @MainActor
    init(chat: Chat.ID, app: AppModel) {
        links = (app.chat(chat).map(app.linkedItems) ?? []).map { Item(kind: $0.link.kind.rawValue, id: $0.id.uuidString, title: $0.title) }
    }
}

struct ChatLinksListAction: LLMDAction {
    static let descriptor = ActionDescriptor(
        id: "chat.links.list", summary: "Zeigt, was mit einem Chat verknüpft ist: Dokumente, Präsentationen, Notes, Recherche-Berichte", kind: .read, security: .plainRead,
        input: .object(["chat": .string("Chat (ID oder Titel)")], required: ["chat"]), output: .freeObject()
    )
    static func run(_ args: ChatRefArgs, context: ActionContext) async throws -> ChatLinksOutput {
        ChatLinksOutput(chat: try context.app.actionChat(args.chat).id, app: context.app)
    }
}

/// A link lets the chat change the thing without asking, so only the person makes one: a model or a client on MCP could
/// otherwise open up whatever it likes.
struct ChatLinksAddAction: LLMDAction {
    static let descriptor = ActionDescriptor(
        id: "chat.links.add", summary: "Verknüpft Inhalte der Bibliothek mit einem Chat; er darf sie danach ohne Rückfrage lesen und ändern", kind: .write, security: .localWrite,
        input: .object(linkProperties, required: ["chat"]), output: .freeObject(), example: "llmd chat links add --chat X --doc Bericht"
    )
    static func preflight(_ args: ChatLinkArgs, context: ActionContext) throws -> ActionPreflight {
        try context.requireThePerson("Die Verknüpfungen eines Chats")
        let titles = try args.links(app: context.app).compactMap(context.app.linkedItem).map { "\($0.link.kind.label) „\($0.title)“" }
        var check = ActionPreflight(target: try context.app.actionChat(args.chat).title, detail: titles.joined(separator: "\n"))
        check.needsConsent = "Der Chat darf das Verknüpfte danach ohne Rückfrage lesen und ändern."
        return check
    }
    static func run(_ args: ChatLinkArgs, context: ActionContext) async throws -> ChatLinksOutput {
        let chat = try context.app.actionChat(args.chat)
        let added = try args.links(app: context.app)
        context.changeChat(chat.id, label: "Verknüpfen") { chat in
            var links = chat.links ?? []
            for link in added where !links.contains(link) { links.append(link) }
            chat.links = links
        }
        return ChatLinksOutput(chat: chat.id, app: context.app)
    }
}

struct ChatLinksRemoveAction: LLMDAction {
    static let descriptor = ActionDescriptor(
        id: "chat.links.remove", summary: "Löst Verknüpfungen eines Chats; die Inhalte selbst bleiben", kind: .write, security: .localWrite,
        input: .object(linkProperties, required: ["chat"]), output: .freeObject()
    )
    static func preflight(_ args: ChatLinkArgs, context: ActionContext) throws -> ActionPreflight {
        try context.requireThePerson("Die Verknüpfungen eines Chats")
        return ActionPreflight(target: try context.app.actionChat(args.chat).title)
    }
    static func run(_ args: ChatLinkArgs, context: ActionContext) async throws -> ChatLinksOutput {
        let chat = try context.app.actionChat(args.chat)
        let removed = try args.links(app: context.app)
        context.changeChat(chat.id, label: "Verknüpfung lösen") { chat in
            let links = (chat.links ?? []).filter { !removed.contains($0) }
            chat.links = links.isEmpty ? nil : links
        }
        return ChatLinksOutput(chat: chat.id, app: context.app)
    }
}
