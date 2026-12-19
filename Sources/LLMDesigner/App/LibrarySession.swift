import SwiftUI
import UniformTypeIdentifiers

/// Holds the open library and the app's model for it. Switching libraries closes the model (pending saves are
/// written, running work stops) and makes a new one for the other library, so no state crosses over.
@MainActor
@Observable
final class LibrarySession {
    /// For the app delegate (a library double-clicked in the Finder).
    nonisolated(unsafe) static weak var shared: LibrarySession?

    private(set) var app: AppModel {
        // The search bar belongs to the library: its shortcut and its chats.
        didSet { QuickBarController.shared.libraryChanged() }
    }
    private(set) var library: AppLibrary
    private(set) var recent: [LibraryRegistry.Entry] = []
    private(set) var isSwitching = false
    /// A message for the user (shown as an alert), e.g. a library that couldn't be opened.
    var message: String?
    /// What a Tresor operation is doing right now ("Tresor wird angelegt …"); the window shows it over everything.
    private(set) var vaultActivity: String?

    init() {
        // HTTP answers are never cached on disk: nothing of a library ends up in ~/Library/Caches.
        URLCache.shared = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 0, directory: nil)
        // For tests of the whole app: a throwaway library that the list of recent libraries doesn't learn about.
        let override = ProcessInfo.processInfo.environment["LLMD_TEST_LIBRARY"].map { URL(fileURLWithPath: $0) }
        let (library, message) = override.flatMap { (try? AppLibrary.create(at: $0)) ?? (AppLibrary.isLibrary($0) ? AppLibrary(url: $0) : nil) }
            .map { ($0, String?.none) } ?? Self.libraryAtLaunch()
        AppLibrary.current = library
        if override == nil { LibraryRegistry.remember(library.url) }
        self.library = library
        self.message = message
        app = AppModel()
        recent = LibraryRegistry.entries
        Self.shared = self
        bind(app)
    }

    /// Lets the model ask for a reload of its library (Git changed the files under it).
    private func bind(_ model: AppModel) {
        model.onLibraryReload = { [weak self] in
            guard let self else { return }
            Task { await self.reload() }
        }
    }

    /// Reads the open library anew, the way a switch does, and shows again what was open. Git uses it after a
    /// checkout, a merge or a change in the Terminal.
    func reload() async {
        guard !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }
        let state = LibraryViewState(app)
        await app.close()
        app = AppModel()
        bind(app)
        state.restore(in: app)
    }

    /// The library that was open last; on the very first start the data of earlier versions moves into a new one.
    /// A Tresor asks for its password first; without it the next library opens.
    private static func libraryAtLaunch() -> (AppLibrary, String?) {
        var entries = LibraryRegistry.entries
        var skipped: String?
        // Only the Tresor that was open last asks; without its password the newest plain library opens.
        if let last = entries.first, last.isAvailable, last.isVault {
            if let library = VaultPrompt.unlock(last.url, reason: "LLM Designer öffnet den Tresor „\(last.name)“.") { return (library, nil) }
            skipped = "Der Tresor „\(last.name)“ bleibt verschlossen."
            entries = entries.filter { !$0.isVault }
        }
        if let last = entries.first, last.isAvailable {
            let library = AppLibrary(url: last.url)
            // Settings an older version left behind join the library that is in use.
            if LegacyMigration.hasLegacyData || LegacyMigration.hasLegacySettings { try? LegacyMigration.run(into: library) }
            return (library, nil)
        }
        var message = entries.first.map { "Die Bibliothek „\($0.name)“ ist nicht verfügbar (verschoben oder auf einem Laufwerk, das nicht angeschlossen ist)." }
        if LegacyMigration.hasLegacyData || LegacyMigration.hasLegacySettings {
            do {
                let library = try AppLibrary.create(at: AppLibrary.freeURL(named: "Meine Bibliothek", in: AppLibrary.defaultFolder))
                try LegacyMigration.run(into: library)
                return (library, message)
            } catch {
                message = error.localizedDescription
            }
        }
        if let other = entries.dropFirst().first(where: { $0.isAvailable && !$0.isVault }) {
            return (AppLibrary(url: other.url), (message ?? skipped).map { $0 + " Geöffnet ist „\(other.name)“." })
        }
        let url = AppLibrary.freeURL(named: "Meine Bibliothek", in: AppLibrary.defaultFolder)
        let library = (try? AppLibrary.create(at: url)) ?? AppLibrary(url: url)
        return (library, message ?? skipped)
    }

    // MARK: Switching

    func open(_ url: URL) async {
        let url = AppLibrary.normalized(url)
        guard !library.isAt(url) else { return }
        if LibraryVault.isVault(url) {
            guard let unlocked = VaultPrompt.unlock(url, reason: "Der Tresor „\(AppLibrary.name(of: url))“ ist mit AES-256 verschlüsselt.") else { return }
            await switchTo(unlocked)
            return
        }
        guard AppLibrary.isLibrary(url) else {
            message = FileManager.default.fileExists(atPath: url.path)
                ? LibraryError.notALibrary(AppLibrary.name(of: url)).localizedDescription
                : LibraryError.missing(AppLibrary.name(of: url)).localizedDescription
            refreshRecent()
            return
        }
        await switchTo(AppLibrary(url: url))
    }

    private func switchTo(_ next: AppLibrary) async {
        guard !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }
        await app.close()
        // Pages made from code blocks belong to the library; those of a Tresor don't stay behind as plain files.
        CodePreviewWindow.closeAll()
        if library.isEncrypted { CodeRunner.clear() }
        // The Tresor that was open locks once everything of it is written.
        if let previous = library.vault, previous.mountPoint != next.vault?.mountPoint { lock(previous) }
        AppLibrary.current = next
        library = next
        LibraryRegistry.remember(next.location)
        app = AppModel()
        bind(app)
        refreshRecent()
    }

    private func lock(_ vault: VaultSession) {
        do {
            try vault.lock()
        } catch {
            message = "Der Tresor „\(vault.vault.name)“ ließ sich nicht schließen: \(error.localizedDescription) Er wird spätestens beim Abmelden gesperrt."
        }
    }

    /// Before the app quits: an open Tresor is written and locked. Returns false while that is still running.
    func closeForQuit(_ done: @escaping @MainActor () -> Void) {
        guard let vault = library.vault else { return done() }
        Task {
            await app.close()
            CodeRunner.clear()
            try? vault.lock()
            done()
        }
    }

    func refreshRecent() {
        recent = LibraryRegistry.entries
    }

    // MARK: Commands

    /// Asks for a name and a place, makes the library and opens it.
    func createLibrary() {
        let panel = NSSavePanel()
        panel.title = "Neue Bibliothek"
        panel.message = "Eine Bibliothek enthält Chats, Dokumente, Personas, Skills und Einstellungen – getrennt von allen anderen."
        panel.prompt = "Anlegen"
        panel.nameFieldLabel = "Name:"
        panel.nameFieldStringValue = "Neue Bibliothek"
        panel.allowedContentTypes = [AppLibrary.contentType]
        panel.canCreateDirectories = true
        try? FileManager.default.createDirectory(at: AppLibrary.defaultFolder, withIntermediateDirectories: true)
        panel.directoryURL = AppLibrary.defaultFolder
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension != AppLibrary.fileExtension { url.appendPathExtension(AppLibrary.fileExtension) }
        do {
            // The save panel already asked whether to replace an existing item; a library is never overwritten.
            let library = try AppLibrary.create(at: url)
            Task { await switchTo(library) }
        } catch {
            message = error.localizedDescription
        }
    }

    func chooseLibrary() {
        let panel = NSOpenPanel()
        panel.title = "Bibliothek öffnen"
        panel.prompt = "Öffnen"
        panel.allowedContentTypes = [AppLibrary.contentType, LibraryVault.contentType]
        // Without the type registered (a library copied from elsewhere), it is still a folder that can be chosen.
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = library.url.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await open(url) }
    }

    func revealInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([library.location])
    }

    /// Renames the library on disk (it is closed while it moves) and opens it again.
    func renameLibrary() {
        let alert = NSAlert()
        alert.messageText = "Bibliothek umbenennen"
        alert.informativeText = "Der Name ist der Dateiname der Bibliothek."
        let field = NSTextField(string: library.name)
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Umbenennen")
        alert.addButton(withTitle: "Abbrechen")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        guard !name.isEmpty, name != library.name else { return }
        if let vault = library.vault { return renameVault(vault, to: name) }
        let target = library.url.deletingLastPathComponent().appendingPathComponent(name).appendingPathExtension(AppLibrary.fileExtension)
        guard !FileManager.default.fileExists(atPath: target.path) else {
            message = LibraryError.exists(name).localizedDescription
            return
        }
        let old = library.url
        Task {
            isSwitching = true
            await app.close()
            do {
                try FileManager.default.moveItem(at: old, to: target)
                LibraryRegistry.forget(old)
                let renamed = AppLibrary(url: target)
                AppLibrary.current = renamed
                library = renamed
                LibraryRegistry.remember(target)
            } catch {
                message = error.localizedDescription
                AppLibrary.current = library
            }
            app = AppModel()
            refreshRecent()
            isSwitching = false
        }
    }

    func forget(_ entry: LibraryRegistry.Entry) {
        LibraryRegistry.forget(entry.url)
        refreshRecent()
    }

    /// The open library was moved or renamed in the Finder while the app ran: it is opened from its new place.
    func checkLibraryLocation() {
        guard !isSwitching, !library.exists else { return }
        let moved = LibraryRegistry.entries.first { $0.isAvailable && !library.isAt($0.url) && library.id != nil && AppLibrary.id(at: $0.url) == library.id }
        guard let moved else {
            message = LibraryError.missing(library.name).localizedDescription
            return
        }
        Task {
            await app.close()
            let library = AppLibrary(url: moved.url)
            AppLibrary.current = library
            self.library = library
            LibraryRegistry.remember(moved.url)
            app = AppModel()
            refreshRecent()
        }
    }
}

/// What was open before a reload, put back where it still exists.
@MainActor
struct LibraryViewState {
    var chat: UUID?
    var document: UUID?
    var project: UUID?
    var bakeryID: UUID?
    var citation, stories, notes, podcast, data, research, bakery, learning, finance, calendar, contacts, email: Bool

    init(_ app: AppModel) {
        chat = app.selectedChatID
        document = app.selectedDocumentID
        project = app.openProjectID
        citation = app.citationStudioOpen
        stories = app.storiesStudioOpen
        notes = app.notesStudioOpen
        podcast = app.podcastStudioOpen
        data = app.dataStudioOpen
        research = app.researchStudioOpen
        bakery = app.bakeryStudioOpen
        bakeryID = app.selectedBakeryID
        learning = app.learningStudioOpen
        finance = app.financeStudioOpen
        calendar = app.calendarStudioOpen
        contacts = app.contactsStudioOpen
        email = app.emailStudioOpen
    }

    func restore(in app: AppModel) {
        if let chat, app.chats.contains(where: { $0.id == chat }) { app.selectedChatID = chat }
        if let document, app.document(document) != nil { app.selectedDocumentID = document }
        if let project, app.projects.project(project) != nil { app.openProjectID = project }
        app.citationStudioOpen = citation
        app.storiesStudioOpen = stories
        app.notesStudioOpen = notes
        app.podcastStudioOpen = podcast
        app.dataStudioOpen = data
        app.researchStudioOpen = research
        if let bakeryID, app.bakeries.bakery(bakeryID) != nil { app.selectedBakeryID = bakeryID }
        app.bakeryStudioOpen = bakery
        app.learningStudioOpen = learning
        app.financeStudioOpen = finance
        app.calendarStudioOpen = calendar
        app.contactsStudioOpen = contacts
        app.emailStudioOpen = email
    }
}

// MARK: - Tresor

/// Encrypting the library and what an open Tresor offers. The slow parts (making the image, copying) run off the main
/// thread; the window shows `vaultActivity` meanwhile.
extension LibrarySession {
    /// Moves the open library into a new Tresor next to it: the model closes, the library is copied into the
    /// encrypted image and checked file by file, the plain original goes to the Trash, and the Tresor opens.
    func encryptLibrary() {
        guard library.vault == nil, !isSwitching else { return }
        guard let password = VaultPrompt.newPassword(
            title: "„\(library.name)“ verschlüsseln",
            text: "Die ganze Bibliothek kommt in einen Tresor (AES-256). Außerhalb von LLM Designer ist sie dann nicht mehr lesbar – auch der Finder öffnet sie mit deinem Passwort nicht. Ohne Passwort kommt niemand an die Daten, auch du nicht: Es gibt keine Wiederherstellung.\n\nDanach liegt die unverschlüsselte Bibliothek im Papierkorb. Erst wenn du ihn leerst, ist der Klartext weg."
        ) else { return }
        let source = library
        let target = LibraryVault.freeURL(named: source.name, in: source.url.deletingLastPathComponent())
        Task {
            isSwitching = true
            vaultActivity = "Tresor wird angelegt …"
            await app.close()
            do {
                let vault = try await Self.background { try LibraryVault.create(at: target, password: password) }
                vaultActivity = "Bibliothek wird verschlüsselt …"
                let session = try await Self.background { try VaultSession.unlock(vault, password: password) }
                do {
                    try await Self.background { try LibraryVault.copyVerified(source.url, to: vault.libraryURL(at: session.mountPoint)) }
                } catch {
                    try? session.lock()
                    try? FileManager.default.removeItem(at: vault.url)
                    throw error
                }
                let opened = try session.library()
                LibraryRegistry.forget(source.url)
                var trashed = true
                do { try FileManager.default.trashItem(at: source.url, resultingItemURL: nil) } catch { trashed = false }
                AppLibrary.current = opened
                library = opened
                LibraryRegistry.remember(vault.url)
                message = trashed
                    ? "„\(opened.name)“ ist jetzt ein Tresor. Die unverschlüsselte Bibliothek liegt im Papierkorb – leere ihn, damit der Klartext wirklich weg ist."
                    : "„\(opened.name)“ ist jetzt ein Tresor. Die unverschlüsselte Bibliothek ließ sich nicht in den Papierkorb legen; lösche sie selbst: \(source.url.path)"
            } catch {
                AppLibrary.current = source
                message = "Der Tresor wurde nicht angelegt: \(error.localizedDescription)"
            }
            app = AppModel()
            bind(app)
            refreshRecent()
            vaultActivity = nil
            isSwitching = false
        }
    }

    func changeVaultPassword() {
        guard let vault = library.vault else { return }
        guard let old = VaultPrompt.password(title: "Tresor-Passwort ändern", text: "Gib zuerst das bisherige Passwort von „\(vault.vault.name)“ ein.") else { return }
        guard let new = VaultPrompt.newPassword(title: "Neues Passwort", text: "Das neue Passwort gilt ab sofort; das alte öffnet den Tresor dann nicht mehr. Ältere Sicherungen des Tresors behalten ihr altes Passwort.") else { return }
        vaultActivity = "Passwort wird geändert …"
        Task {
            do {
                try await Self.background { try vault.vault.changePassword(from: old, to: new) }
                // The next remount (after a rename or a backup) takes the new key.
                let key = try vault.vault.passphrase(for: new)
                let renewed = VaultSession(vault: vault.vault, mountPoint: vault.mountPoint, passphrase: key)
                let reopened = AppLibrary(url: library.url, vault: renewed)
                AppLibrary.current = reopened
                library = reopened
                message = "Das Passwort von „\(vault.vault.name)“ ist geändert."
            } catch {
                message = "Das Passwort wurde nicht geändert: \(error.localizedDescription)"
            }
            vaultActivity = nil
        }
    }

    /// Copies the locked Tresor into a folder (iCloud Drive, a drive): the library closes for a moment so the copy is
    /// consistent, and opens again without asking for the password.
    func backUpVault() {
        guard let vault = library.vault, !isSwitching else { return }
        let panel = NSOpenPanel()
        panel.title = "Tresor sichern"
        panel.message = "Wohin soll die verschlüsselte Sicherung von „\(vault.vault.name)“? Sie ist ohne Passwort nicht lesbar, auch nicht in iCloud."
        panel.prompt = "Hier sichern"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let stamp = Date().formatted(.iso8601.year().month().day())
        let target = LibraryVault.freeURL(named: "\(vault.vault.name) \(stamp)", in: folder)
        let state = LibraryViewState(app)
        Task {
            isSwitching = true
            vaultActivity = "Tresor wird gesichert …"
            await app.close()
            do {
                try vault.lock()
                try await Self.background { try LibraryVault.copyVerified(vault.vault.url, to: target) }
                message = "Gesichert: \(target.path)"
            } catch {
                message = "Die Sicherung ging nicht: \(error.localizedDescription)"
            }
            do {
                let point = try await Self.background { try vault.vault.attach(passphrase: vault.passphrase) }
                let reopened = try VaultSession(vault: vault.vault, mountPoint: point, passphrase: vault.passphrase).library()
                AppLibrary.current = reopened
                library = reopened
            } catch {
                message = (message.map { $0 + "\n" } ?? "") + "Der Tresor ließ sich nicht wieder öffnen: \(error.localizedDescription)"
                openFallback()
            }
            app = AppModel()
            bind(app)
            state.restore(in: app)
            vaultActivity = nil
            isSwitching = false
        }
    }

    /// Writes an unencrypted copy of the open Tresor's library to a place the person picks (to leave the Tresor).
    func exportPlainCopy() {
        guard library.vault != nil, !isSwitching else { return }
        let alert = NSAlert()
        alert.messageText = "Unverschlüsselte Kopie anlegen?"
        alert.informativeText = "Die Kopie ist eine gewöhnliche Bibliothek: Jeder, der an die Datei kommt, kann sie lesen. Der Tresor selbst bleibt, wie er ist."
        alert.addButton(withTitle: "Kopie anlegen …")
        alert.addButton(withTitle: "Abbrechen")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSSavePanel()
        panel.title = "Unverschlüsselte Kopie"
        panel.prompt = "Sichern"
        panel.nameFieldStringValue = library.name + " (unverschlüsselt)"
        panel.allowedContentTypes = [AppLibrary.contentType]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, var target = panel.url else { return }
        if target.pathExtension != AppLibrary.fileExtension { target.appendPathExtension(AppLibrary.fileExtension) }
        guard !FileManager.default.fileExists(atPath: target.path) else {
            message = LibraryError.exists(AppLibrary.name(of: target)).localizedDescription
            return
        }
        let source = library.url
        let state = LibraryViewState(app)
        Task {
            isSwitching = true
            vaultActivity = "Kopie wird geschrieben …"
            // Closing writes everything first; the Tresor stays open.
            await app.close()
            do {
                try await Self.background { try LibraryVault.copyVerified(source, to: target) }
                message = "Unverschlüsselte Kopie: \(target.path)"
            } catch {
                message = "Die Kopie ging nicht: \(error.localizedDescription)"
            }
            app = AppModel()
            bind(app)
            state.restore(in: app)
            vaultActivity = nil
            isSwitching = false
        }
    }

    /// Renames the Tresor package: the image is unmounted while it moves and mounted again with the key in memory.
    func renameVault(_ vault: VaultSession, to name: String) {
        let target = vault.vault.url.deletingLastPathComponent().appendingPathComponent(name).appendingPathExtension(LibraryVault.fileExtension)
        guard !FileManager.default.fileExists(atPath: target.path) else {
            message = LibraryError.exists(name).localizedDescription
            return
        }
        Task {
            isSwitching = true
            vaultActivity = "Tresor wird umbenannt …"
            await app.close()
            var current = vault.vault
            do {
                try vault.lock()
                try FileManager.default.moveItem(at: vault.vault.url, to: target)
                LibraryRegistry.forget(vault.vault.url)
                current = try LibraryVault.open(target)
            } catch {
                message = error.localizedDescription
            }
            do {
                let point = try await Self.background { try current.attach(passphrase: vault.passphrase) }
                let reopened = try VaultSession(vault: current, mountPoint: point, passphrase: vault.passphrase).library()
                AppLibrary.current = reopened
                library = reopened
                LibraryRegistry.remember(current.url)
            } catch {
                message = "Der Tresor ließ sich nicht wieder öffnen: \(error.localizedDescription)"
                openFallback()
            }
            app = AppModel()
            bind(app)
            refreshRecent()
            vaultActivity = nil
            isSwitching = false
        }
    }

    /// A Tresor that couldn't be mounted again must not get a model: its stores would make plain folders where the
    /// image was. Another library takes its place (a plain one from the list, or a new one).
    private func openFallback() {
        let other = LibraryRegistry.entries.first { $0.isAvailable && !$0.isVault }
        let fallback = other.map { AppLibrary(url: $0.url) }
            ?? (try? AppLibrary.create(at: AppLibrary.freeURL(named: "Meine Bibliothek", in: AppLibrary.defaultFolder)))
            ?? AppLibrary(url: AppLibrary.freeURL(named: "Meine Bibliothek", in: AppLibrary.defaultFolder))
        AppLibrary.current = fallback
        library = fallback
        LibraryRegistry.remember(fallback.url)
    }

    /// Runs slow file work (hdiutil, ditto) off the main thread.
    private static func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try work() }.value
    }
}
