import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

extension ActionSuites {
/// Notes and researches in the sidebar beside chats and documents; Collections with several Learning Studios and
/// several accounts. Every test puts the open studio and account back, since the whole run shares one model.
@MainActor
@Suite("Seitenleiste und Collections", .serialized)
struct CollectionsTests {
    let h = ActionHarness()

    // MARK: Notes and researches in the sidebar

    @Test func notesAndResearchesAreSidebarEntriesWithFolders() async throws {
        let app = h.app
        let title = "Sidebar-Note \(UUID().uuidString)"
        let note = app.newNote(title: title)
        let research = app.newResearch(question: "Sidebar-Frage \(UUID().uuidString)", open: false)
        defer {
            app.notes.deleteNote(note.id)
            app.research.records.remove(research.id)
        }
        let ids = Set(app.allSidebarEntries.map(\.id))
        #expect(ids.contains(note.id))
        #expect(ids.contains(research.id))

        app.searchText = title
        #expect(app.sidebarEntries.map(\.id) == [note.id], "the search finds the note by its title")
        app.searchText = ""

        let folder = app.createFolder(for: .chats)
        app.renamingID = nil
        app.moveSidebarItem(note.id, to: folder)
        app.moveSidebarItem(research.id, to: folder)
        #expect(app.notes.note(note.id)?.folderID == folder)
        #expect(app.research.research(research.id)?.folderID == folder)
        let section = try #require(app.chatFolderSections.first { $0.folder.id == folder })
        #expect(Set(section.items.map(\.id)) == [note.id, research.id])
        #expect(!app.chatGroups.flatMap(\.entries).contains { $0.id == note.id }, "in a folder, not in the date groups")

        // A folder deleted without its contents gives them back to the list.
        app.deleteFolder(folder, includingContents: false)
        #expect(app.notes.note(note.id)?.folderID == nil)
        #expect(app.research.research(research.id)?.folderID == nil)
        #expect(app.chatGroups.flatMap(\.entries).contains { $0.id == note.id })
    }

    @Test func choosingANoteOrResearchOpensItsStudio() {
        let app = h.app
        let note = app.newNote(title: "Öffnen \(UUID().uuidString)")
        let research = app.newResearch(question: "Öffnen?", open: false)
        defer {
            app.closeDocument()
            app.notes.deleteNote(note.id)
            app.research.records.remove(research.id)
        }
        app.selectNote(note.id)
        #expect(app.notesStudioOpen)
        #expect(app.selectedNoteID == note.id)
        #expect(app.activeApplication == .notes)
        app.selectResearch(research.id)
        #expect(!app.notesStudioOpen)
        #expect(app.researchStudioOpen)
        #expect(app.selectedResearchID == research.id)
        app.renameResearch(research.id, to: "Umbenannt")
        #expect(app.research.research(research.id)?.title == "Umbenannt")
        app.renameNote(note.id, to: "Auch umbenannt")
        #expect(app.notes.note(note.id)?.title == "Auch umbenannt")
    }

    @Test func folderAndStackKeysAreStored() throws {
        var note = Note(title: "Mit Ordner")
        note.folderID = UUID()
        let data = try JSONEncoder().encode(note)
        #expect(String(decoding: data, as: UTF8.self).contains("\"ordner\""))
        #expect(try JSONDecoder().decode(Note.self, from: data).folderID == note.folderID)
        // Notes written before keep working without the key.
        #expect(try JSONDecoder().decode(Note.self, from: Data(#"{"titel":"Alt","anzeige":"balken","todos":[]}"#.utf8)).folderID == nil)

        var research = Research()
        research.folderID = UUID()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(Research.self, from: encoder.encode(research)).folderID == research.folderID)

        let stacks = SidebarStacking.byType([.note(Note(title: "A")), .research(Research()), .note(Note(title: "B"))])
        #expect(stacks.map(\.title) == ["Notes", "Recherchen"])
        #expect(stacks.map(\.entries.count) == [2, 1])
    }

    // MARK: Learning Studios

    @Test func formatOneBecomesTheFirstStudio() throws {
        let old = #"""
        {"format":1,"disziplinen":[{"id":"9E4A1D4C-6E1B-4C2B-9B39-1E2A3B4C5D6E","name":"Psychologie","baum":"kirsche","farbe":"pink"}],
         "einstellungen":{"neueProTag":7},"pausen":[],"studium":{"programm":"iu-baaki-180","beginn":"2026-10","modell":"vollzeit"}}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(LearningFile.self, from: Data(old.utf8))
        #expect(file.wasMigrated)
        #expect(file.spaces.count == 1)
        let space = try #require(file.spaces.first)
        #expect(space.displayName == LearningSpace.defaultName)
        #expect(space.state.disciplines.map(\.name) == ["Psychologie"])
        #expect(space.state.settings.newPerDay == 7)
        #expect(space.state.study != nil, "the study program stays")

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let written = try encoder.encode(file)
        let object = try #require(JSONSerialization.jsonObject(with: written) as? [String: Any])
        #expect(object["format"] as? Int == 2)
        #expect((object["lernstudios"] as? [[String: Any]])?.first?["disziplinen"] != nil)
        let again = try decoder.decode(LearningFile.self, from: written)
        #expect(!again.wasMigrated)
        #expect(again.spaces.first?.id == space.id)
        // Dates lose their fractions of a second in the file; what matters is that nothing else changes.
        #expect(again.spaces.first?.state.disciplines.map(\.id) == space.state.disciplines.map(\.id))
        #expect(again.spaces.first?.state.settings == space.state.settings)
        #expect(again.spaces.first?.state.study?.catalog == space.state.study?.catalog)
    }

    @Test func studiosKeepTheirOwnGardenSettingsAndPauses() async throws {
        let app = h.app
        let library = app.learning
        library.loadIfNeeded()
        let home = library.currentSpaceID
        defer { library.selectSpace(home) }

        let homeDiscipline = app.newDiscipline(name: "Heim \(UUID().uuidString.prefix(6))")
        let homeCourse = app.newCourse(name: "Heimkurs", in: homeDiscipline.id)
        let created = try await h.call("learning.studios.create", ["name": .string("Sprachen \(UUID().uuidString.prefix(6))"), "symbol": "character.bubble"])
        let studioID = try #require(created["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
        defer {
            library.selectSpace(home)
            app.deleteLearningStudio(studioID)
            library.courses.remove(homeCourse.id)
            app.deleteDiscipline(homeDiscipline.id)
        }
        #expect(library.currentSpaceID == studioID, "a new studio is the open one")
        #expect(library.state.disciplines.isEmpty, "with a garden of its own")
        #expect(!library.studioCourses.contains { $0.id == homeCourse.id })

        // A course without a discipline belongs to the studio it was made in.
        let loose = app.newCourse(name: "Vokabeln", in: nil)
        #expect(library.spaceID(of: try #require(library.course(loose.id))) == studioID)
        #expect(library.courses(in: nil).contains { $0.id == loose.id })
        let encoded = String(decoding: try JSONEncoder().encode(try #require(library.course(loose.id))), as: UTF8.self)
        #expect(encoded.contains("lernstudio"))

        // Settings are the studio's.
        let homeNew = library.space(home)?.state.settings.newPerDay
        try await h.call("learning.settings", ["newPerDay": 3])
        #expect(library.space(studioID)?.state.settings.newPerDay == 3)
        #expect(library.space(home)?.state.settings.newPerDay == homeNew)

        // A pause of "everything" in this studio leaves the other studio's cards alone.
        library.courses.update(homeCourse.id) { course in
            var card = LearningCard(front: "Haus", back: "house")
            card.state = .review
            card.due = Date().addingTimeInterval(86_400)
            course.cards = [card]
        }
        library.courses.update(loose.id) { course in
            var card = LearningCard(front: "Baum", back: "tree")
            card.state = .review
            card.due = Date().addingTimeInterval(86_400)
            course.cards = [card]
        }
        let homeDue = try #require(library.course(homeCourse.id)?.cards.first?.due)
        let looseDue = try #require(library.course(loose.id)?.cards.first?.due)
        let pause = library.startPause(start: Date().addingTimeInterval(-3 * 86_400))
        #expect(library.activePause(for: try #require(library.course(loose.id))) != nil)
        #expect(library.activePause(for: try #require(library.course(homeCourse.id))) == nil, "the other studio isn't paused")
        library.endPause(pause.id)
        #expect(try #require(library.course(loose.id)?.cards.first?.due) > looseDue)
        #expect(library.course(homeCourse.id)?.cards.first?.due == homeDue)

        let listed = try await h.call("learning.studios.list")
        let studios = try #require(listed["studios"]?.arrayValue)
        #expect(studios.contains { $0["id"]?.stringValue == studioID.uuidString && $0["open"] == true && $0["courses"] == 1 })
        let overview = try await h.call("learning.overview")
        #expect(overview["studio"]?.stringValue == library.space(studioID)?.displayName)

        // Selecting by name, and back; opening a course of the other studio brings that studio along.
        try await h.call("learning.studios.select", ["studio": .string(library.space(home)!.displayName)])
        #expect(library.currentSpaceID == home)
        app.openLearningStudio(LearningStudioCommand(course: loose.id))
        #expect(library.currentSpaceID == studioID)
        app.closeLearningStudio()
        library.courses.remove(loose.id)
        #expect(await h.errorCode("learning.studios.select", ["studio": "Gibt es nicht"]) == RPCError.notFoundCode)
    }

    @Test func theLastStudioStaysAndADeletedOneComesBack() {
        let app = h.app
        let library = app.learning
        library.loadIfNeeded()
        let home = library.currentSpaceID
        let undo = UndoManager()
        let made = app.newLearningStudio(name: "Wegwerf \(UUID().uuidString.prefix(6))")
        app.closeLearningStudio()
        let course = app.newCourse(name: "Wegwerfkurs", in: nil)
        #expect(library.spaceID(of: course) == made.id)
        #expect(app.deleteLearningStudio(made.id, undo: undo))
        #expect(library.space(made.id) == nil)
        #expect(library.course(course.id) == nil)
        #expect(library.currentSpaceID != made.id)
        undo.undo()
        #expect(library.space(made.id) != nil)
        #expect(library.course(course.id) != nil)
        app.deleteLearningStudio(made.id)
        library.selectSpace(home)
        if library.spaces.count == 1 { #expect(!app.deleteLearningStudio(home), "the last studio stays") }
    }

    // MARK: Accounts

    @Test func theOldAccountMovesIntoItsOwnFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Finanzen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Buchungen"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(#"{"format":1,"konto":{"name":"Beispielkonto","bank":"Beispielbank","waehrung":"EUR"}}"#.utf8).write(to: root.appendingPathComponent("finanzen.json"))
        try Data(#"{"format":1,"monat":"2026-11","buchungen":[]}"#.utf8).write(to: root.appendingPathComponent("Buchungen/2026-11.json"))
        let settings = AppLibrary.current.settings
        let stored = settings.string(forKey: FinanceAccountList.currentKey)
        defer { settings.set(stored, forKey: FinanceAccountList.currentKey) }

        let list = FinanceAccountList(root: root)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("finanzen.json").path))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Buchungen").path))
        let account = try #require(list.accounts.first)
        #expect(list.accounts.count == 1)
        #expect(account.name == "Beispielkonto")
        #expect(account.bank == "Beispielbank")
        #expect(list.currentID == account.id)
        let folder = list.folder(of: account.id)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Buchungen/2026-11.json").path))
        // Nothing to move a second time.
        FinanceAccountList.migrateLegacyAccount(in: root)
        #expect(FinanceAccountList.scan(list.accountsFolder).count == 1)

        // A new account starts with the categories of the old one, its own planning and no bookings.
        var state = try #require(FinanceAccountList.readState(in: folder))
        state.categories = Array(state.categories.prefix(3))
        let made = try list.add(name: "Tagesgeld", state: state)
        #expect(list.accounts.map(\.name) == ["Beispielkonto", "Tagesgeld"])
        let copied = try #require(FinanceAccountList.readState(in: list.folder(of: made.id)))
        #expect(copied.categories.map(\.key) == state.categories.map(\.key))
        #expect(copied.account.bank.isEmpty)
        try list.renameClosed(made.id, to: "Sparkonto")
        #expect(list.account(made.id)?.name == "Sparkonto")
    }

    @Test func accountsAreCreatedListedAndSwitched() async throws {
        let app = h.app
        app.financeAccounts.materializeCurrent()
        let home = app.financeAccounts.currentID
        defer { app.selectFinanceAccount(home) }
        let homeLibrary = app.finance
        homeLibrary.loadIfNeeded()

        let name = "Konto \(UUID().uuidString.prefix(6))"
        let created = try await h.call("finance.accounts.create", ["name": .string(name)])
        let id = try #require(created["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
        defer {
            app.selectFinanceAccount(home)
            try? app.deleteFinanceAccount(id)
        }
        #expect(app.financeAccounts.currentID == id)
        #expect(app.finance !== homeLibrary)
        #expect(app.finance.state.account.name == name)
        #expect(app.finance.bookings.isEmpty, "a new account has no bookings")
        #expect(app.finance.state.categories.map(\.key) == homeLibrary.state.categories.map(\.key))

        // A booking goes to the open account only.
        let counterparty = "Nur hier \(UUID().uuidString.prefix(6))"
        try await h.call("finance.transaction.add", ["amount": .double(-1.5), "counterparty": .string(counterparty)])
        #expect(app.finance.bookings.contains { $0.counterparty == counterparty })
        #expect(!homeLibrary.bookings.contains { $0.counterparty == counterparty })

        let listed = try await h.call("finance.accounts.list")
        let accounts = try #require(listed["accounts"]?.arrayValue)
        #expect(accounts.contains { $0["id"]?.stringValue == id.uuidString && $0["open"] == true })

        // A new name shows in the list as soon as it is set.
        try await h.call("finance.account.update", ["name": .string(name + " neu")])
        #expect(app.financeAccounts.account(id)?.name == name + " neu")

        try await h.call("finance.accounts.select", ["account": .string(home.uuidString)])
        #expect(app.financeAccounts.currentID == home)
        #expect(!app.finance.bookings.contains { $0.counterparty == counterparty })
        try await h.call("finance.accounts.select", ["account": .string(name + " neu")])
        #expect(app.finance.bookings.contains { $0.counterparty == counterparty }, "its bookings were saved with it")
        #expect(await h.errorCode("finance.accounts.select", ["account": "Gibt es nicht"]) == RPCError.notFoundCode)

        // Deleting the open account opens another one first; ⌘Z brings it back.
        let undo = UndoManager()
        try app.deleteFinanceAccount(id, undo: undo)
        #expect(app.financeAccounts.account(id) == nil)
        #expect(app.financeAccounts.currentID != id)
        undo.undo()
        #expect(app.financeAccounts.account(id) != nil)
    }

    @Test func gitNamesAccountFiles() {
        let id = UUID().uuidString
        let account = LibraryItemResolver.place(of: "Finanzen/Konten/\(id)/finanzen.json")
        #expect(account.kind == .finance)
        #expect(account.key == "Finanzen/Konten/\(id)")
        #expect(account.mainPath == "Finanzen/Konten/\(id)/finanzen.json")
        let month = LibraryItemResolver.place(of: "Finanzen/Konten/\(id)/Buchungen/2026-11.json")
        #expect(month.key == "Finanzen/Konten/\(id)/Buchungen/2026-11.json")
        #expect(LibraryItemResolver.place(of: "Finanzen/finanzen.json").key == "Finanzen")
    }

    @Test func collectionsListWorldsStudiosAndAccounts() {
        let app = h.app
        let world = app.stories.addWorld(title: "Welt \(UUID().uuidString.prefix(6))")
        defer { app.deleteStoryWorld(world.id) }
        #expect(app.hasCollections)
        app.selectStoryWorld(world.id)
        #expect(app.storiesStudioOpen)
        #expect(app.storiesStudioCommand?.world == world.id)
        app.renameStoryWorld(world.id, to: "Eisland")
        #expect(app.stories.world(world.id)?.title == "Eisland")
        app.closeDocument()
    }
}
}
