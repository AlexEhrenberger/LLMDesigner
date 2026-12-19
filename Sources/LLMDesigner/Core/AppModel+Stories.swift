import Foundation

/// Stories Studio takes the main area like Citation Studio; choosing a chat or a document closes it again.
extension AppModel {
    func openStoriesStudio() {
        closeDocument()
        showChats()
        stories.loadIfNeeded()
        storiesStudioOpen = true
    }

    /// From the sidebar's Collections: the world opens in Stories Studio.
    func selectStoryWorld(_ id: UUID) {
        guard !(storiesStudioOpen && storiesWorldID == id) else { return }
        guard stories.world(id) != nil else { return }
        storiesStudioCommand = StoriesStudioCommand(world: id)
        openStoriesStudio()
    }

    /// A new, empty world, opened at once with its name to type.
    @discardableResult
    func newStoryWorld() -> StoryWorld {
        stories.loadIfNeeded()
        let world = stories.addWorld()
        storiesStudioCommand = StoriesStudioCommand(world: world.id)
        openStoriesStudio()
        return world
    }

    func renameStoryWorld(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, stories.world(id)?.title != title else { return }
        stories.update(id) { $0.title = title }
    }

    /// The world with its books, elements and pictures goes to the Trash.
    func deleteStoryWorld(_ id: UUID) {
        stories.deleteWorld(id)
        if storiesWorldID == id { storiesWorldID = nil }
    }

    func closeStoriesStudio() {
        stories.saveAll()
        storiesStudioOpen = false
    }

    /// The document of a part's manuscript, made when there is none or it was deleted. A new one starts with the part's
    /// title; deleting a part leaves its document alone, because the text must not go with the plan.
    func manuscript(ofPart partID: UUID, inWorld worldID: UUID, provenance: DocumentProvenance? = nil) -> (document: WriterDocument, isNew: Bool)? {
        guard let world = stories.world(worldID), let part = world.part(partID) else { return nil }
        if let id = part.manuscriptID, let document = document(id) { return (document, false) }
        let title = world.displayTitle(of: part)
        let document = createDocumentForAction(title: world.displayTitle + " – " + title, folderID: nil, markdown: "# " + WriterMarkdown.escape(title, atLineStart: false) + "\n", provenance: provenance)
        stories.update(worldID) { $0.updatePart(partID) { $0.manuscriptID = document.id } }
        return (document, true)
    }
}

extension AppModel {
    /// The sidebar's Collections have something to show: a project, a novel world, an account, a calendar, an address
    /// book, or Learning Studio once it was used (the one empty studio every library starts with doesn't count).
    var hasCollections: Bool {
        !projects.projects.isEmpty || !stories.worlds.isEmpty || !financeAccounts.accounts.isEmpty || learning.isInUse
            || !calendars.records.isEmpty || !addressBooks.records.isEmpty || !email.accountList.isEmpty
    }
}
