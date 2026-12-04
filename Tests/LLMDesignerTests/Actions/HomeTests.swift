import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

extension ActionSuites {
/// The start page: distinct from the empty chat page, reached by the applications' cross, with the list of what was
/// open lately. The whole run shares one model, so the tests look for what they opened themselves.
@MainActor
@Suite("Startseite und zuletzt Geöffnetes", .serialized)
struct HomeTests {
    let h = ActionHarness()

    /// The list is noted a moment after the main area changed (see `trackRecentItems`).
    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(60))
    }

    private func listed() async throws -> [JSONValue] {
        try #require(try await h.call("view.recent.list", ["limit": .int(RecentItems.limit)])["entries"]?.arrayValue)
    }

    private func index(of id: String, in entries: [JSONValue]) -> Int? {
        entries.first { $0["id"]?.stringValue == id }?["index"]?.intValue
    }

    // MARK: The list itself

    @Test func recordingMovesAnEntryToTheTopAndKeepsItOnce() {
        let a = RecentItem.Key(kind: .document, id: UUID())
        let b = RecentItem.Key(kind: .calendar, id: UUID())
        var items = RecentItems()
        let start = Date(timeIntervalSince1970: 1_000_000)
        items.record(a, at: start)
        items.record(b, at: start.addingTimeInterval(10))
        items.record(a, at: start.addingTimeInterval(20))
        #expect(items.items.map(\.key) == [a, b])
        #expect(items.items.first?.openedAt == start.addingTimeInterval(20))
    }

    @Test func anOverviewPassedThroughGivesWayToItsItem() {
        let start = Date(timeIntervalSince1970: 2_000_000)
        let note = RecentItem.Key(kind: .note, id: UUID())
        var items = RecentItems()
        items.record(RecentItem.Key(kind: .note), at: start)
        items.record(note, at: start.addingTimeInterval(1))
        #expect(items.items.map(\.key) == [note], "the overview was only on the way to the note")

        // An overview that stood for a while stays.
        items.record(RecentItem.Key(kind: .research), at: start.addingTimeInterval(10))
        items.record(RecentItem.Key(kind: .research, id: UUID()), at: start.addingTimeInterval(10 + RecentItems.overviewGrace + 1))
        #expect(items.items.contains { $0.key == RecentItem.Key(kind: .research) })
    }

    @Test func theListKeepsItsLimit() {
        var items = RecentItems()
        for offset in 0..<(RecentItems.limit + 5) {
            items.record(RecentItem.Key(kind: .document, id: UUID()), at: Date(timeIntervalSince1970: Double(offset)))
        }
        #expect(items.items.count == RecentItems.limit)
        #expect(items.items.first?.openedAt == Date(timeIntervalSince1970: Double(RecentItems.limit + 4)))
    }

    @Test func storedListReadsBackLeniently() {
        let id = UUID()
        var items = RecentItems()
        items.record(RecentItem.Key(kind: .git), at: Date(timeIntervalSince1970: 10))
        items.record(RecentItem.Key(kind: .addressBook, id: id), at: Date(timeIntervalSince1970: 20))
        var stored = items.propertyList
        #expect(stored.first?["art"] as? String == "adressbuch")
        #expect(stored.first?["id"] as? String == id.uuidString)
        // A kind from a later version, a broken id and a twin are skipped.
        stored.append(["art": "zukunft", "zeit": Date()])
        stored.append(["art": "dokument", "id": "kaputt", "zeit": Date()])
        stored.append(["art": "git", "zeit": Date(timeIntervalSince1970: 5)])
        let read = RecentItems(propertyList: stored)
        #expect(read.items.map(\.key) == items.items.map(\.key))
        #expect(RecentItems(propertyList: "Unsinn").items.isEmpty)
    }

    // MARK: Start page

    @Test func theCrossLeadsHomeAndNewChatToTheEmptyChatPage() async throws {
        let id = try await h.document("# Startseite")
        h.app.selectDocument(UUID(uuidString: id)!)
        #expect(!h.app.isHomeShown)

        try await h.call("view.home")
        #expect(h.app.selectedDocumentID == nil)
        #expect(h.app.selectedChatID == nil)
        #expect(h.app.homeOpen)
        #expect(h.app.isHomeShown)

        // "Neuer Chat" is the empty chat page, not the start page.
        h.app.newChat()
        #expect(!h.app.homeOpen)
        #expect(!h.app.isHomeShown)
        h.app.goHome()
        #expect(h.app.isHomeShown)
    }

    /// What "Startseite" (⇧⌘H) does from a chat; the menu item is off while the start page shows.
    @Test func aChosenChatLeavesTheStartPageAndHomeComesBack() async throws {
        let chat = try #require(try await h.call("chat.create", ["title": .string("Chat \(UUID().uuidString)")])["id"]?.stringValue)
        h.app.goHome()
        #expect(h.app.isHomeShown)
        h.app.selectedChatID = UUID(uuidString: chat)
        #expect(!h.app.homeOpen, "a chosen chat leaves the start page")
        #expect(!h.app.isHomeShown)

        h.app.goHome()
        #expect(h.app.selectedChatID == nil)
        #expect(h.app.isHomeShown)
    }

    @Test func openedDocumentsAndPresentationsAreListedNewestFirst() async throws {
        let document = try await h.document("# Bericht")
        h.app.selectDocument(UUID(uuidString: document)!)
        try await settle()
        let deck = try #require(try await h.call("presenter.deck.create", ["title": .string("Vortrag \(UUID().uuidString)")])["id"]?.stringValue)
        try await h.call("presenter.deck.open", ["deck": .string(deck)])
        try await settle()
        h.app.goHome()

        let entries = try await listed()
        let deckIndex = try #require(index(of: deck, in: entries))
        let documentIndex = try #require(index(of: document, in: entries))
        #expect(deckIndex < documentIndex)
        let deckEntry = try #require(entries.first { $0["id"]?.stringValue == deck })
        #expect(deckEntry["kind"] == "dokument")
        #expect(deckEntry["detail"] == "Präsentation")
        let documentEntry = try #require(entries.first { $0["id"]?.stringValue == document })
        #expect(documentEntry["detail"] == "Dokument")
        #expect(documentEntry["application"] == .string(StudioApplication.writer.title))
    }

    @Test func aCalendarIsListedUnderItsName() async throws {
        try await h.call("calendar.studio.open")
        try await settle()
        let open = try #require(h.app.openCalendarID)
        h.app.goHome()
        let entries = try await listed()
        let entry = try #require(entries.first { $0["id"]?.stringValue == open.uuidString })
        #expect(entry["kind"] == "kalender")
        #expect(entry["title"] == .string(h.app.calendars.record(open)?.displayName ?? ""))
    }

    @Test func anEntryOpensWhereItWasAndDeletedOnesVanish() async throws {
        let document = try await h.document("# Wieder öffnen")
        h.app.selectDocument(UUID(uuidString: document)!)
        try await settle()
        h.app.goHome()

        let position = try #require(index(of: document, in: try await listed()))
        try await h.call("view.recent.open", ["index": .int(position)])
        #expect(h.app.selectedDocumentID?.uuidString == document)
        h.app.goHome()
        try await h.call("view.recent.open", ["id": .string(document)])
        #expect(h.app.selectedDocumentID?.uuidString == document)
        h.app.goHome()

        #expect(await h.errorCode("view.recent.open", ["index": 999]) == RPCError.notFoundCode)
        #expect(await h.errorCode("view.recent.open") == RPCError.invalidParamsCode)

        h.app.deleteDocument(UUID(uuidString: document)!)
        #expect(index(of: document, in: try await listed()) == nil)
        #expect(await h.errorCode("view.recent.open", ["id": .string(document)]) == RPCError.notFoundCode)
    }

    @Test func clearingEmptiesTheListAndUndoBringsItBack() async throws {
        let document = try await h.document("# Leeren")
        h.app.selectDocument(UUID(uuidString: document)!)
        try await settle()
        h.app.goHome()
        #expect(index(of: document, in: try await listed()) != nil)

        try await h.call("view.recent.clear")
        #expect(h.app.recentHomeEntries().isEmpty)
        #expect(RecentItems(propertyList: h.app.settings.object(forKey: RecentItems.settingsKey)).items.isEmpty, "the cleared list is stored")
        try await h.call("writer.edit.undo")
        #expect(index(of: document, in: try await listed()) != nil)
    }
}
}
