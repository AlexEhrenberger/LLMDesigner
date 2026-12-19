import Foundation
import LLMDProtocol

/// Something of the library the person linked with a chat ("Verknüpfen" under the composer). The link is the person's
/// word that this chat may read it and change it without asking; nothing else of the library comes with it.
struct ChatLink: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case document, presentation, note, research

        var label: String {
            switch self {
            case .document: "Dokument"
            case .presentation: "Präsentation"
            case .note: "Note"
            case .research: "Recherche-Bericht"
            }
        }

        var plural: String {
            switch self {
            case .document: "Dokumente"
            case .presentation: "Präsentationen"
            case .note: "Notes"
            case .research: "Recherche-Berichte"
            }
        }

        var symbol: String {
            switch self {
            case .document: StudioApplication.writer.symbol
            case .presentation: StudioApplication.presenter.symbol
            case .note: StudioApplication.notes.symbol
            case .research: StudioApplication.research.symbol
            }
        }

        /// The parameter the actions take such an item with.
        var parameter: String {
            switch self {
            case .document: "doc"
            case .presentation: "deck"
            case .note: "note"
            case .research: "research"
            }
        }
    }

    var kind: Kind
    var id: UUID
}

/// A link with what the library says about it now.
struct LinkedItem: Identifiable, Hashable, Sendable {
    var link: ChatLink
    var title: String
    var updatedAt: Date
    var folderID: Folder.ID?

    var id: UUID { link.id }
}

/// What a chat may do with the things linked to it, and the check that a call stays with them.
enum ChatLinkTools {
    static let members: [ChatLink.Kind: [String]] = [
        .document: ["writer.doc.read", "writer.blocks.list", "writer.find", "writer.text.insertMarkdown", "writer.text.replace", "writer.text.delete",
                    "writer.edit.undo"],
        .presentation: ["presenter.deck.read", "presenter.slide.add", "presenter.slide.setText", "presenter.slide.move", "presenter.slide.delete",
                        "presenter.notes.set"],
        .note: ["notes.note.read", "notes.note.update", "notes.todo.add", "notes.todo.addMany", "notes.todo.check", "notes.todo.update", "notes.todo.delete"],
        // A report is what a research found; it is read, not rewritten.
        .research: ["research.read", "research.report"],
    ]

    static let allActions = Set(members.values.joined())

    static func actions(for items: [LinkedItem]) -> Set<String> {
        Set(items.flatMap { members[$0.link.kind] ?? [] })
    }

    static func hint(for items: [LinkedItem]) -> String {
        let list = items.map { "- \($0.link.kind.label) „\($0.title)“ (\($0.link.kind.parameter): \($0.link.id.uuidString))" }
        var text = """
        Die Person hat mit diesem Chat verknüpft:
        \(list.joined(separator: "\n"))
        Diese Inhalte darfst du mit den Werkzeugen lesen und ändern, ohne vorher zu fragen. Gib als Parameter die ID an. Lies einen Inhalt, bevor du über ihn sprichst oder ihn änderst, \
        und sage danach kurz, was du geändert hast.
        """
        if items.contains(where: { $0.link.kind == .research }) { text += " Recherche-Berichte kannst du nur lesen." }
        return text
    }
}

extension AppModel {
    // MARK: The chat's links

    /// The links of the selected chat, or of the one being started.
    var activeLinks: [ChatLink] { selectedChat.map { $0.links ?? [] } ?? newChatLinks }
    var activeLinkedItems: [LinkedItem] { activeLinks.compactMap(linkedItem) }

    func setActiveLinks(_ links: [ChatLink]) {
        guard let id = selectedChatID else { return newChatLinks = links }
        setLinks(links, of: id)
    }

    func setLinks(_ links: [ChatLink], of chatID: Chat.ID) {
        updateChat(chatID) { $0.links = links.isEmpty ? nil : links }
    }

    func removeActiveLink(_ id: UUID) {
        setActiveLinks(activeLinks.filter { $0.id != id })
    }

    /// What is linked with a chat and still exists.
    func linkedItems(of chat: Chat) -> [LinkedItem] { (chat.links ?? []).compactMap(linkedItem) }

    func linkedItem(_ link: ChatLink) -> LinkedItem? {
        switch link.kind {
        case .document, .presentation:
            guard let document = document(link.id), document.isPresentation == (link.kind == .presentation) else { return nil }
            return LinkedItem(link: link, title: document.displayTitle, updatedAt: document.updatedAt, folderID: document.folderID)
        case .note:
            notes.loadIfNeeded()
            guard let note = notes.note(link.id) else { return nil }
            return LinkedItem(link: link, title: note.displayTitle, updatedAt: note.updatedAt, folderID: note.folderID)
        case .research:
            research.loadIfNeeded()
            guard let item = research.research(link.id), !item.report.isEmpty else { return nil }
            return LinkedItem(link: link, title: item.displayTitle, updatedAt: item.updatedAt, folderID: item.folderID)
        }
    }

    /// Everything the library browser offers, newest first. A research counts once it has a report.
    func linkableItems(kind: ChatLink.Kind? = nil, matching query: String = "") -> [LinkedItem] {
        notes.loadIfNeeded()
        research.loadIfNeeded()
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var links: [ChatLink] = []
        for document in documents where query.isEmpty || document.matches(query) {
            links.append(ChatLink(kind: document.isPresentation ? .presentation : .document, id: document.id))
        }
        links += notes.notes.filter { query.isEmpty || $0.matches(query) }.map { ChatLink(kind: .note, id: $0.id) }
        links += research.records.records.filter { query.isEmpty || $0.matches(query) }.map { ChatLink(kind: .research, id: $0.id) }
        return links.filter { kind == nil || $0.kind == kind }.compactMap(linkedItem).sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Shows a linked thing in its studio.
    func openLink(_ link: ChatLink) {
        switch link.kind {
        case .document, .presentation: selectDocument(link.id)
        case .note: openNotesStudio(showing: link.id)
        case .research: openResearchStudio(showing: link.id)
        }
    }

    // MARK: What a call may reach

    /// Whether a chat's call works only on things linked with that chat. It looks at the chat as it is now, so a link
    /// taken away while an answer is written counts at once. A title counts only if everything it could mean is linked:
    /// which of two things with the same name an action would pick is not for this check to guess.
    func linksCover(_ actionID: String, args: JSONValue, chatID: Chat.ID?) -> Bool {
        guard ChatLinkTools.allActions.contains(actionID), let chatID, let links = chat(chatID)?.links, !links.isEmpty else { return false }
        let linked = Set(links.map(\.id))
        let references = ChatLink.Kind.allCases.compactMap { kind in args[kind.parameter]?.stringValue.map { (kind, $0) } }
        guard !references.isEmpty else { return false }
        return references.allSatisfy { kind, reference in
            let meant = candidates(for: reference, kind: kind)
            return !meant.isEmpty && meant.isSubset(of: linked)
        }
    }

    private func candidates(for reference: String, kind: ChatLink.Kind) -> Set<UUID> {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: reference) { return [id] }
        func isNamed(_ title: String) -> Bool { title.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        switch kind {
        // `doc` also names presentations in some actions and the other way round.
        case .document, .presentation: return Set(documents.filter { isNamed($0.displayTitle) }.map(\.id))
        case .note: return Set(notes.notes.filter { isNamed($0.displayTitle) }.map(\.id))
        case .research:
            // Research is also found by a part of its title or question.
            return Set(research.records.records.filter {
                $0.displayTitle.localizedCaseInsensitiveContains(reference) || $0.question.localizedCaseInsensitiveContains(reference)
            }.map(\.id))
        }
    }

    /// The title behind an id in a call, for the step shown in the chat.
    func titleOfReference(_ reference: String) -> String {
        guard let id = UUID(uuidString: reference) else { return reference }
        return document(id)?.displayTitle ?? notes.note(id)?.displayTitle ?? research.research(id)?.displayTitle ?? reference
    }
}
