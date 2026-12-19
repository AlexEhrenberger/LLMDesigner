import Foundation

/// An entry of the start page's list, with what it shows of its item now (a renamed item shows its new name).
struct HomeRecentEntry: Identifiable, Equatable {
    let item: RecentItem
    let title: String
    /// What it is: "Präsentation", "Kalender", "Learning Studio" …
    let detail: String
    let symbol: String
    var color: FolderColor?
    /// FinanceStudio is shut while an outside source answers.
    var isLocked = false

    var id: RecentItem.Key { item.key }
}

/// The start page ("Home"): the composer of a new chat, the applications as panels and what was open lately. It is not
/// the empty chat page: "Neuer Chat" shows that one, without panels. Every application's cross and the launch lead
/// to the start page; writing in its composer begins a chat like the empty chat page does.
///
/// What the main area shows is noted as it changes, whoever opened it (the person, an action, an agent), so the list
/// is right without each studio reporting.
extension AppModel {
    /// Closes whatever application or document is open and shows the start page.
    func goHome() {
        newChat()
        showChats()
        homeOpen = true
    }

    /// Whether the start page is what the main area shows.
    var isHomeShown: Bool {
        sidebarMode == .chats && homeOpen && selectedChatID == nil && openHomeItem == nil && conversation == nil
    }

    /// What the main area shows, as an entry of the list; nil for a chat, the start page, Skills and Personas. The
    /// order is the one in which `RootView` picks the screen.
    var openHomeItem: RecentItem.Key? {
        guard sidebarMode == .chats else { return nil }
        if citationStudioOpen { return RecentItem.Key(kind: .citation) }
        if storiesStudioOpen { return RecentItem.Key(kind: .world, id: storiesWorldID) }
        if notesStudioOpen { return RecentItem.Key(kind: .note, id: selectedNoteID) }
        if let id = openProjectID { return RecentItem.Key(kind: .project, id: id) }
        if podcastStudioOpen { return RecentItem.Key(kind: .podcast, id: selectedPodcastID) }
        if dataStudioOpen { return RecentItem.Key(kind: .data) }
        if researchStudioOpen { return RecentItem.Key(kind: .research, id: selectedResearchID) }
        if bakeryStudioOpen { return RecentItem.Key(kind: .bakery, id: selectedBakeryID) }
        if learningStudioOpen { return RecentItem.Key(kind: .learning, id: learning.currentSpaceID) }
        if financeStudioOpen { return RecentItem.Key(kind: .account, id: financeAccounts.currentID) }
        if calendarStudioOpen { return RecentItem.Key(kind: .calendar, id: openCalendarID) }
        if contactsStudioOpen { return RecentItem.Key(kind: .addressBook, id: openAddressBookID) }
        if emailStudioOpen { return RecentItem.Key(kind: .email) }
        if gitStudioOpen { return RecentItem.Key(kind: .git) }
        if agentStepsOpen { return RecentItem.Key(kind: .agents) }
        if let id = selectedDocumentID { return RecentItem.Key(kind: .document, id: id) }
        return nil
    }

    // MARK: Noting what was open

    /// Notes what the main area shows now, and again whenever that changes. Observation calls back once per change
    /// (before it happens), so the next look is made a moment later and watches anew.
    func trackRecentItems() {
        let key = withObservationTracking { openHomeItem } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.trackRecentItems() }
        }
        guard key != lastHomeItem else { return }
        lastHomeItem = key
        if let key { noteRecent(key) }
    }

    /// `key` was opened: it goes to the top of the list. Entries whose item is gone are dropped on the way.
    func noteRecent(_ key: RecentItem.Key, at date: Date = Date()) {
        var items = recentItems
        items.record(key, at: date)
        items.prune { [unowned self] in $0.key == key || homeRecentEntry($0) != nil }
        setRecentItems(items)
    }

    func setRecentItems(_ items: RecentItems) {
        guard items != recentItems else { return }
        recentItems = items
        settings.set(items.propertyList, forKey: RecentItems.settingsKey)
    }

    // MARK: The list

    /// The latest entries whose items still exist.
    func recentHomeEntries(limit: Int = 8) -> [HomeRecentEntry] {
        Array(recentItems.items.lazy.compactMap { self.homeRecentEntry($0) }.prefix(limit))
    }

    /// How an entry looks now; nil when its item was deleted.
    func homeRecentEntry(_ item: RecentItem) -> HomeRecentEntry? {
        let application = item.kind.application
        func overview(_ title: String) -> HomeRecentEntry {
            HomeRecentEntry(item: item, title: title, detail: application.title, symbol: application.symbol)
        }
        guard let id = item.id else {
            switch item.kind {
            case .note: return overview("Alle Notes")
            case .research: return overview("Alle Recherchen")
            case .bakery: return overview("Alle CodeBakerys")
            case .podcast: return overview("Alle Podcasts")
            case .world: return overview("Romanwelten")
            case .citation, .data, .email, .git, .agents:
                return HomeRecentEntry(item: item, title: application.title, detail: "Applikation", symbol: application.symbol)
            case .document, .project, .calendar, .addressBook, .learning, .account:
                return nil
            }
        }
        switch item.kind {
        case .document:
            guard let document = document(id) else { return nil }
            let kind: StudioApplication = document.isPresentation ? .presenter : .writer
            return HomeRecentEntry(item: item, title: document.displayTitle, detail: document.isPresentation ? "Präsentation" : "Dokument", symbol: kind.symbol)
        case .note:
            return notes.note(id).map { HomeRecentEntry(item: item, title: $0.displayTitle, detail: "Note", symbol: application.symbol) }
        case .research:
            return research.research(id).map { HomeRecentEntry(item: item, title: $0.displayTitle, detail: "Recherche", symbol: application.symbol) }
        case .bakery:
            return bakeries.bakery(id).map { HomeRecentEntry(item: item, title: $0.displayTitle, detail: "CodeBakery", symbol: application.symbol) }
        case .podcast:
            return podcasts.podcast(id).map { HomeRecentEntry(item: item, title: $0.displayTitle, detail: "Podcast", symbol: application.symbol) }
        case .project:
            return projects.project(id).map { HomeRecentEntry(item: item, title: $0.displayTitle, detail: "Projekt", symbol: $0.symbol, color: $0.color) }
        case .world:
            return stories.world(id).map { HomeRecentEntry(item: item, title: $0.displayTitle, detail: "Romanwelt", symbol: application.symbol) }
        case .calendar:
            return calendars.record(id).map { HomeRecentEntry(item: item, title: $0.displayName, detail: "Kalender", symbol: $0.symbol, color: $0.color) }
        case .addressBook:
            return addressBooks.record(id).map { HomeRecentEntry(item: item, title: $0.displayName, detail: "Adressbuch", symbol: $0.symbol, color: $0.color) }
        case .learning:
            return learning.space(id).map { HomeRecentEntry(item: item, title: $0.displayName, detail: "Learning Studio", symbol: $0.symbol, color: $0.color) }
        case .account:
            return financeAccounts.account(id).map { account in
                let name = account.name.trimmingCharacters(in: .whitespaces)
                return HomeRecentEntry(item: item, title: name.isEmpty ? "Konto" : name, detail: account.bank.isEmpty ? "Konto" : "Konto · \(account.bank)",
                                       symbol: application.symbol, isLocked: financeLocked)
            }
        case .citation, .data, .email, .git, .agents:
            return HomeRecentEntry(item: item, title: application.title, detail: "Applikation", symbol: application.symbol)
        }
    }

    /// Opens an entry where it was open; false when its item is gone or FinanceStudio is locked.
    @discardableResult
    func openRecent(_ key: RecentItem.Key) -> Bool {
        guard let entry = homeRecentEntry(RecentItem(key: key, openedAt: Date())), !entry.isLocked else { return false }
        let id = key.id
        switch key.kind {
        case .document: if let id { selectDocument(id) }
        case .note: openNotesStudio(showing: id, overview: id == nil)
        case .research: openResearchStudio(showing: id, overview: id == nil)
        case .bakery: openBakeryStudio(showing: id, overview: id == nil)
        case .podcast: openPodcastStudio(showing: id)
        case .project: if let id { openProject(id) }
        case .world: if let id { selectStoryWorld(id) } else { openStoriesStudio() }
        case .calendar: openCalendarStudio(calendar: id)
        case .addressBook: openContactsStudio(book: id)
        case .learning: openLearningStudio(studio: id)
        case .account: openFinanceStudio(account: id)
        case .citation: openCitationStudio()
        case .data: openDataStudio()
        case .email: openEmailStudio()
        case .git: openGitStudio()
        case .agents: openAgentSteps()
        }
        return true
    }

    /// Empties the list; returns what it held, for ⌘Z.
    @discardableResult
    func clearRecentItems() -> RecentItems {
        let before = recentItems
        var empty = recentItems
        empty.removeAll()
        setRecentItems(empty)
        return before
    }
}
