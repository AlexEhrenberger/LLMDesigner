import Foundation

/// One account of FinanceStudio as the sidebar lists it.
struct FinanceAccountEntry: Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var bank: String
}

/// FinanceStudio's accounts. Each account is a folder of its own, `Finanzen/Konten/<id>/` with `finanzen.json` and
/// `Buchungen/` (the same files one account always had), so an account is whole in itself: categories, rules,
/// planning, balance and bookings. One account is open at a time (`AppModel.finance`); the library's settings
/// remember which.
///
/// Before there were several accounts, the one account lay directly in `Finanzen/`. The first start moves it into
/// its own folder (a rename on the same disk, nothing is copied), keeping everything it had.
@MainActor
@Observable
final class FinanceAccountList {
    private(set) var accounts: [FinanceAccountEntry] = []
    private(set) var currentID: UUID

    @ObservationIgnored let root: URL

    static let currentKey = "financeAccount"
    static let defaultName = "Girokonto"

    init(root: URL = AppLibrary.current.folder("Finanzen")) {
        self.root = root
        Self.migrateLegacyAccount(in: root)
        currentID = UUID()
        reload()
    }

    var accountsFolder: URL { root.appendingPathComponent("Konten", isDirectory: true) }

    func folder(of id: UUID) -> URL { accountsFolder.appendingPathComponent(id.uuidString, isDirectory: true) }

    func account(_ id: UUID) -> FinanceAccountEntry? { accounts.first { $0.id == id } }

    var current: FinanceAccountEntry? { account(currentID) }

    /// Reads the folders anew. Without any account the current id is one whose folder is made when it is first
    /// used, so a library that never opened FinanceStudio gets no empty folders.
    func reload() {
        accounts = Self.scan(accountsFolder)
        let stored = AppLibrary.current.settings.string(forKey: Self.currentKey).flatMap(UUID.init(uuidString:))
        if let stored, account(stored) != nil {
            currentID = stored
        } else if let first = accounts.first {
            currentID = first.id
        } else if let stored {
            currentID = stored
        } else {
            AppLibrary.current.settings.set(currentID.uuidString, forKey: Self.currentKey)
        }
    }

    /// The open account's folder exists from now on and is listed.
    func materializeCurrent() {
        let folder = folder(of: currentID)
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        accounts = Self.scan(accountsFolder)
    }

    func select(_ id: UUID) {
        currentID = id
        AppLibrary.current.settings.set(id.uuidString, forKey: Self.currentKey)
    }

    /// A new account whose `finanzen.json` starts with `state` (the categories and rules of the open account).
    @discardableResult
    func add(name: String, state: FinanceState) throws -> FinanceAccountEntry {
        let id = UUID()
        var state = state
        state.account = FinanceAccount()
        state.account.name = name
        state.plan = FinancePlan()
        try Self.write(state, to: folder(of: id))
        accounts = Self.scan(accountsFolder)
        return account(id) ?? FinanceAccountEntry(id: id, name: name, bank: "")
    }

    /// The name shown for an account changed (in its own `finanzen.json`, written by its library).
    func noteName(_ name: String, bank: String, of id: UUID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        guard accounts[index].name != name || accounts[index].bank != bank else { return }
        accounts[index].name = name
        accounts[index].bank = bank
        accounts.sort(by: Self.order)
    }

    /// Renames an account that isn't open: its file on disk changes.
    func renameClosed(_ id: UUID, to name: String) throws {
        let folder = folder(of: id)
        var state = Self.readState(in: folder) ?? FinanceState()
        state.account.name = name
        try Self.write(state, to: folder)
        accounts = Self.scan(accountsFolder)
    }

    /// Puts an account's folder in the Trash; the open account can't go (open another first).
    func trash(_ id: UUID) throws -> URL? {
        guard id != currentID else { return nil }
        var trashed: NSURL?
        try FileManager.default.trashItem(at: folder(of: id), resultingItemURL: &trashed)
        accounts = Self.scan(accountsFolder)
        return trashed as URL?
    }

    /// Back from the Trash (undo of a deletion).
    func restore(_ id: UUID, from trashed: URL) throws {
        try FileManager.default.moveItem(at: trashed, to: folder(of: id))
        accounts = Self.scan(accountsFolder)
    }

    // MARK: Files

    nonisolated static func scan(_ folder: URL) -> [FinanceAccountEntry] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.compactMap { url -> FinanceAccountEntry? in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true, let id = UUID(uuidString: url.lastPathComponent) else { return nil }
            let account = readState(in: url)?.account
            return FinanceAccountEntry(id: id, name: account?.name ?? defaultName, bank: account?.bank ?? "")
        }
        .sorted(by: order)
    }

    nonisolated private static func order(_ a: FinanceAccountEntry, _ b: FinanceAccountEntry) -> Bool {
        let compared = a.name.localizedStandardCompare(b.name)
        return compared == .orderedSame ? a.id.uuidString < b.id.uuidString : compared == .orderedAscending
    }

    nonisolated static func readState(in folder: URL) -> FinanceState? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("finanzen.json")) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(FinanceState.self, from: data)
    }

    nonisolated private static func write(_ state: FinanceState, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(state).write(to: folder.appendingPathComponent("finanzen.json"), options: .atomic)
    }

    /// `Finanzen/finanzen.json` and `Finanzen/Buchungen/` of the one account there used to be move into
    /// `Finanzen/Konten/<new id>/`. Both moves are renames on the same disk; if the second fails, the first is
    /// undone, so the account is never split.
    nonisolated static func migrateLegacyAccount(in root: URL) {
        let fileManager = FileManager.default
        let state = root.appendingPathComponent("finanzen.json")
        let bookings = root.appendingPathComponent("Buchungen", isDirectory: true)
        let hasState = fileManager.fileExists(atPath: state.path)
        let hasBookings = fileManager.fileExists(atPath: bookings.path)
        guard hasState || hasBookings else { return }
        let target = root.appendingPathComponent("Konten", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
            if hasState { try fileManager.moveItem(at: state, to: target.appendingPathComponent("finanzen.json")) }
            do {
                if hasBookings { try fileManager.moveItem(at: bookings, to: target.appendingPathComponent("Buchungen", isDirectory: true)) }
            } catch {
                if hasState { try? fileManager.moveItem(at: target.appendingPathComponent("finanzen.json"), to: state) }
                throw error
            }
        } catch {
            // Only an empty folder goes: whatever did arrive there stays rather than being lost.
            if ((try? fileManager.contentsOfDirectory(atPath: target.path)) ?? []).isEmpty { try? fileManager.removeItem(at: target) }
            print("LLMDesigner: Das Konto konnte nicht nach Finanzen/Konten verschoben werden: \(error)")
        }
    }
}
