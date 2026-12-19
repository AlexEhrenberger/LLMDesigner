import Foundation

/// Something that was open in the main area: a document or presentation, a note, a research, a podcast, a project, a
/// novel world, a calendar, an address book, a Learning Studio, an account, or a studio without items of its own.
/// The start page lists the latest ones.
struct RecentItem: Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        /// A Writer document or a presentation (both are documents; which one is read from the document).
        case document = "dokument"
        case note
        case research = "recherche"
        case bakery = "codebakery"
        case podcast
        case project = "projekt"
        case world = "romanwelt"
        case calendar = "kalender"
        case addressBook = "adressbuch"
        case learning = "lernstudio"
        case account = "konto"
        case citation
        case data
        case email
        case git
        case agents = "agenten"

        /// The application it opens in.
        var application: StudioApplication {
            switch self {
            case .document: .writer
            case .note: .notes
            case .research: .research
            case .bakery: .bakery
            case .podcast: .podcast
            case .project: .projects
            case .world: .stories
            case .calendar: .calendar
            case .addressBook: .contacts
            case .learning: .learning
            case .account: .finance
            case .citation: .citation
            case .data: .data
            case .email: .email
            case .git: .git
            case .agents: .agents
            }
        }

        /// Kinds that hold items: opened without one, they showed their overview.
        var hasItems: Bool {
            switch self {
            case .citation, .data, .email, .git, .agents: false
            default: true
            }
        }
    }

    /// Which thing it was; `id` is nil for a studio or a studio's overview.
    struct Key: Hashable, Sendable {
        var kind: Kind
        var id: UUID?
    }

    var key: Key
    var openedAt: Date

    var kind: Kind { key.kind }
    var id: UUID? { key.id }
}

/// The list of recently opened things, newest first. Kept in the library's settings as a list of small dictionaries
/// (`art`, `id`, `zeit`), read leniently: an entry of a kind this version doesn't know is skipped.
struct RecentItems: Equatable, Sendable {
    /// More than the start page shows: entries whose item was deleted fall out when it is drawn.
    static let limit = 30
    /// A studio opened without an item and then, within this time, one of its items: only the item stays. Opening the
    /// Notes studio on a note passes through its overview for a moment.
    static let overviewGrace: TimeInterval = 60

    private(set) var items: [RecentItem] = []

    init(items: [RecentItem] = []) {
        self.items = Array(items.prefix(Self.limit))
    }

    /// `key` was opened at `date`: it moves to the top.
    mutating func record(_ key: RecentItem.Key, at date: Date = Date()) {
        items.removeAll { $0.key == key }
        if key.id != nil {
            items.removeAll { $0.kind == key.kind && $0.id == nil && date.timeIntervalSince($0.openedAt) < Self.overviewGrace }
        }
        items.insert(RecentItem(key: key, openedAt: date), at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
    }

    /// Drops the entries `keep` says no to (their items are gone).
    mutating func prune(keeping keep: (RecentItem) -> Bool) {
        items.removeAll { !keep($0) }
    }

    mutating func removeAll() {
        items.removeAll()
    }

    // MARK: Storing

    static let settingsKey = "zuletztGeoeffnet"

    var propertyList: [[String: Any]] {
        items.map { item in
            var entry: [String: Any] = ["art": item.kind.rawValue, "zeit": item.openedAt]
            if let id = item.id { entry["id"] = id.uuidString }
            return entry
        }
    }

    init(propertyList: Any?) {
        let entries = propertyList as? [[String: Any]] ?? []
        var seen = Set<RecentItem.Key>()
        let items = entries.compactMap { entry -> RecentItem? in
            guard let kind = (entry["art"] as? String).flatMap(RecentItem.Kind.init(rawValue:)) else { return nil }
            let id = (entry["id"] as? String).flatMap(UUID.init(uuidString:))
            // An item kind without its id was written by something else; it would open an empty studio.
            if entry["id"] != nil, id == nil { return nil }
            let key = RecentItem.Key(kind: kind, id: id)
            guard seen.insert(key).inserted else { return nil }
            return RecentItem(key: key, openedAt: entry["zeit"] as? Date ?? .distantPast)
        }
        self.init(items: items.sorted { $0.openedAt > $1.openedAt })
    }
}
