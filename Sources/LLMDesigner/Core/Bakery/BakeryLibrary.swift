import Foundation
import Observation

enum BakeryError: LocalizedError, Equatable {
    case gone, exists(String), missing(String), notText(String), tooLarge(String), notWritable(String), changedSince([String])

    var errorDescription: String? {
        switch self {
        case .gone: "Die CodeBakery gibt es nicht mehr."
        case .exists(let path): "„\(path)“ gibt es schon."
        case .missing(let path): "„\(path)“ gibt es in dieser CodeBakery nicht."
        case .notText(let path): "„\(path)“ ist eine Grafik, kein Text."
        case .tooLarge(let path): "„\(path)“ ist zu groß für eine CodeBakery (Texte bis 1 MB, Grafiken bis 20 MB)."
        case .notWritable(let path): "„\(path)“ konnte nicht gespeichert werden."
        case .changedSince(let paths): "Seitdem wurde weitergearbeitet an: \(paths.joined(separator: ", "))."
        }
    }
}

/// What the model is writing for a project right now.
struct BakeryWork: Equatable, Sendable {
    /// Its words so far.
    var words = ""
    /// The files that are ready, and the one in the making.
    var ready: [String] = []
    var writing: String?
    var writtenLines = 0
    var isRepairing = false
}

/// The texts of the files an answer changed, before and after it, so the whole change can be taken back. Kept while
/// the library is open; Git keeps what is older.
struct BakeryUndo: Equatable, Sendable {
    var before: [String: String?]
    var after: [String: String?]
    var isUndone = false
}

/// The containers of the open library and the files of their projects. The files on disk are the project; the text of
/// the code is held in memory while the app runs and written back half a second after a change.
@MainActor
@Observable
final class BakeryLibrary {
    static let folderName = "CodeBakery"
    static let projectFolder = "Projekt"
    static let pictureFolder = "Bilder"
    nonisolated static let textLimit = 1_000_000
    nonisolated static let pictureLimit = 20_000_000

    let records: RecordLibrary<CodeBakery>
    /// The files of each container, read when first needed.
    private var files: [UUID: [BakeryFile]] = [:]

    /// Answers being written, by container.
    var work: [UUID: BakeryWork] = [:]
    @ObservationIgnored var tasks: [UUID: Task<Void, Never>] = [:]
    /// What can be taken back, by message.
    var undo: [UUID: BakeryUndo] = [:]
    /// What stands in the input, by container.
    var drafts: [UUID: String] = [:]
    /// The containers whose files the sidebar lists.
    var expanded: Set<UUID> = []

    /// The talk under the editor: whether it is open and how high.
    var isTalkShown = true
    var talkHeight: CGFloat = 230

    private struct FileKey: Hashable { var bakery: UUID; var path: String }
    @ObservationIgnored private var saveTasks: [FileKey: Task<Void, Never>] = [:]

    init(directory: URL = AppLibrary.current.folder(BakeryLibrary.folderName)) {
        records = RecordLibrary(store: RecordStore(directory: directory, root: "bakery", layout: .folder("bakery")))
    }

    func loadIfNeeded() { records.loadIfNeeded() }

    func bakery(_ id: UUID) -> CodeBakery? { records.record(id) }

    func projectURL(_ id: UUID) -> URL {
        records.store.folder(of: id).appendingPathComponent(Self.projectFolder, isDirectory: true)
    }

    func url(_ path: String, in id: UUID) -> URL { projectURL(id).appendingPathComponent(path) }

    // MARK: Reading

    func files(of id: UUID) -> [BakeryFile] {
        if let known = files[id] { return known }
        return Self.read(projectURL(id))
    }

    /// The files read so far, without a look at the disk (the sidebar's search asks for every container).
    func knownFiles(of id: UUID) -> [BakeryFile] { files[id] ?? [] }

    /// File systems here don't tell `Index.html` from `index.html`, so neither does the library.
    func file(_ path: String, in id: UUID) -> BakeryFile? {
        files(of: id).first { $0.path.caseInsensitiveCompare(path) == .orderedSame }
    }

    /// Reads the project's files into memory, and again when another program (or Git) changed them. A text with a
    /// change that isn't on disk yet keeps the version of the app.
    func refresh(_ id: UUID) {
        guard bakery(id) != nil else { return }
        var found = Self.read(projectURL(id))
        for (key, _) in saveTasks where key.bakery == id {
            guard let ours = files[id]?.first(where: { $0.path == key.path }) else { continue }
            found.removeAll { $0.path == key.path }
            found.append(ours)
        }
        found = BakeryFile.sorted(found)
        if files[id] != found { files[id] = found }
    }

    /// The files of a project folder. Links are left out: they could lead anywhere on this Mac.
    nonisolated static func read(_ folder: URL) -> [BakeryFile] {
        guard !isLink(folder), !isLink(folder.deletingLastPathComponent()) else { return [] }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants, .producesRelativePathURLs]) else { return [] }
        var found: [BakeryFile] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            let path = url.relativePath.precomposedStringWithCanonicalMapping
            guard let kind = BakeryFileKind(path: path) else { continue }
            let bytes = values.fileSize ?? 0
            var text: String?
            if kind != .picture {
                guard bytes <= textLimit, let data = try? Data(contentsOf: url) else { continue }
                text = decoded(data)
            }
            found.append(BakeryFile(path: path, kind: kind, text: text, bytes: bytes))
        }
        return BakeryFile.sorted(found)
    }

    nonisolated private static func decoded(_ data: Data) -> String {
        let data = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
    }

    // MARK: Changing

    private func ensureLoaded(_ id: UUID) {
        if files[id] == nil { files[id] = Self.read(projectURL(id)) }
    }

    /// Creates a file or replaces its text.
    @discardableResult
    func write(_ raw: String, to rawPath: String, in id: UUID) throws -> BakeryChange {
        let text = raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw
        guard bakery(id) != nil else { throw BakeryError.gone }
        var path = try BakeryPath.checked(rawPath)
        guard BakeryFileKind(path: path) != .picture else { throw BakeryError.notText(path) }
        guard text.utf8.count <= Self.textLimit else { throw BakeryError.tooLarge(path) }
        ensureLoaded(id)
        let known = file(path, in: id)
        if let known { path = known.path }
        try checkFolder(of: path, in: id)
        setText(text, of: path, in: id, saveNow: known == nil)
        return BakeryChange(path: path, kind: known == nil ? .neu : .geaendert)
    }

    /// A change made while typing.
    func type(_ text: String, into path: String, in id: UUID) {
        guard let known = file(path, in: id), known.text != nil, known.text != text else { return }
        setText(text, of: known.path, in: id, saveNow: false)
    }

    private func setText(_ text: String, of path: String, in id: UUID, saveNow: Bool) {
        ensureLoaded(id)
        var list = files[id] ?? []
        if let index = list.firstIndex(where: { $0.path == path }) {
            guard list[index].text != text else { return }
            list[index].text = text
            list[index].bytes = text.utf8.count
        } else {
            list.append(BakeryFile(path: path, kind: BakeryFileKind(path: path) ?? .text, text: text, bytes: text.utf8.count))
            list = BakeryFile.sorted(list)
        }
        files[id] = list
        touch(id)
        let key = FileKey(bakery: id, path: path)
        saveTasks[key]?.cancel()
        if saveNow {
            saveTasks[key] = nil
            save(key)
        } else {
            saveTasks[key] = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                self?.saveTasks[key] = nil
                self?.save(key)
            }
        }
    }

    /// The container was worked on: it moves up in the sidebar, at most once a minute while typing.
    private func touch(_ id: UUID) {
        guard let bakery = bakery(id), Date().timeIntervalSince(bakery.updatedAt) > 60 else { return }
        records.update(id, touch: false) { $0.updatedAt = Date() }
    }

    /// A folder on the way could be a link out of the project (a library from somebody else): nothing is written there.
    private func checkFolder(of path: String, in id: UUID) throws {
        let project = projectURL(id)
        try? FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        var steps = [records.store.folder(of: id), project]
        for part in path.split(separator: "/") { steps.append(steps[steps.count - 1].appendingPathComponent(String(part))) }
        for step in steps where Self.isLink(step) { throw BakeryPath.Problem.outside }
    }

    nonisolated private static func isLink(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    /// Renames or moves a file inside the project. The pages that name it stay as they are.
    @discardableResult
    func rename(_ path: String, to rawPath: String, in id: UUID) throws -> String {
        guard bakery(id) != nil else { throw BakeryError.gone }
        ensureLoaded(id)
        guard let known = file(path, in: id) else { throw BakeryError.missing(path) }
        let target = try BakeryPath.checked(rawPath)
        guard target != known.path else { return target }
        // Text stays text and a picture a picture; otherwise the app would read the one as the other.
        guard (BakeryFileKind(path: target) == .picture) == (known.kind == .picture) else { throw BakeryPath.Problem.unknownKind(target) }
        if let other = file(target, in: id), other.path != known.path { throw BakeryError.exists(other.path) }
        saveNow(FileKey(bakery: id, path: known.path))
        try checkFolder(of: target, in: id)
        let destination = url(target, in: id)
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url(known.path, in: id), to: destination)
        } catch { throw BakeryError.notWritable(target) }
        removeEmptyFolders(above: known.path, in: id)
        var list = files[id] ?? []
        list.removeAll { $0.path == known.path }
        var moved = known
        moved.path = target
        moved.kind = BakeryFileKind(path: target) ?? known.kind
        list.append(moved)
        files[id] = BakeryFile.sorted(list)
        records.update(id) { if $0.openPath == known.path { $0.openPath = target } }
        return target
    }

    /// Puts a file into the Trash; returns where it went.
    @discardableResult
    func delete(_ path: String, in id: UUID) throws -> URL? {
        ensureLoaded(id)
        guard let known = file(path, in: id) else { throw BakeryError.missing(path) }
        // The last words go into the Trash too.
        saveNow(FileKey(bakery: id, path: known.path))
        var trashed: NSURL?
        do { try FileManager.default.trashItem(at: url(known.path, in: id), resultingItemURL: &trashed) } catch { throw BakeryError.notWritable(known.path) }
        removeEmptyFolders(above: known.path, in: id)
        files[id]?.removeAll { $0.path == known.path }
        records.update(id) { if $0.openPath == known.path { $0.openPath = nil } }
        return trashed as URL?
    }

    /// Brings a deleted file back from the Trash.
    func restore(_ path: String, from trashed: URL, in id: UUID) {
        guard bakery(id) != nil, file(path, in: id) == nil else { return }
        let target = url(path, in: id)
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.moveItem(at: trashed, to: target)
        refresh(id)
    }

    private func removeEmptyFolders(above path: String, in id: UUID) {
        var folder = (path as NSString).deletingLastPathComponent
        while !folder.isEmpty {
            let url = url(folder, in: id)
            let items = ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0 != ".DS_Store" }
            guard items.isEmpty else { return }
            try? FileManager.default.removeItem(at: url)
            folder = (folder as NSString).deletingLastPathComponent
        }
    }

    /// Copies a picture into `Bilder/`; the same name gets a number. Returns the path pages refer to it by.
    @discardableResult
    func addPicture(_ data: Data, named name: String, in id: UUID) throws -> String {
        guard bakery(id) != nil else { throw BakeryError.gone }
        let clean = BakeryPath.pictureName(name)
        guard BakeryFileKind(path: clean) == .picture else { throw BakeryPath.Problem.unknownKind(name) }
        guard data.count <= Self.pictureLimit else { throw BakeryError.tooLarge(name) }
        ensureLoaded(id)
        let stem = (clean as NSString).deletingPathExtension
        let ending = (clean as NSString).pathExtension
        var path = "\(Self.pictureFolder)/\(clean)"
        var number = 2
        while file(path, in: id) != nil {
            path = "\(Self.pictureFolder)/\(stem)-\(number).\(ending)"
            number += 1
        }
        try checkFolder(of: path, in: id)
        let target = url(path, in: id)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        } catch { throw BakeryError.notWritable(path) }
        files[id] = BakeryFile.sorted((files[id] ?? []) + [BakeryFile(path: path, kind: .picture, bytes: data.count)])
        touch(id)
        return path
    }

    @discardableResult
    func addPicture(from url: URL, in id: UUID) throws -> String {
        guard BakeryFileKind(path: url.lastPathComponent) == .picture else { throw BakeryPath.Problem.unknownKind(url.lastPathComponent) }
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > Self.pictureLimit { throw BakeryError.tooLarge(url.lastPathComponent) }
        guard let data = try? Data(contentsOf: url) else { throw BakeryError.missing(url.lastPathComponent) }
        return try addPicture(data, named: url.lastPathComponent, in: id)
    }

    // MARK: States

    /// The texts of these files as they are now; nil for one that isn't there.
    func texts(_ paths: [String], in id: UUID) -> [String: String?] {
        Dictionary(paths.map { ($0, file($0, in: id)?.text) }, uniquingKeysWith: { first, _ in first })
    }

    /// Puts files back to these texts; nil deletes the file.
    func apply(_ texts: [String: String?], in id: UUID) throws {
        for (path, text) in texts.sorted(by: { $0.key < $1.key }) {
            if let text { try write(text, to: path, in: id) } else if file(path, in: id) != nil { try delete(path, in: id) }
        }
    }

    // MARK: Saving

    private func save(_ key: FileKey) {
        guard bakery(key.bakery) != nil, let text = files[key.bakery]?.first(where: { $0.path == key.path })?.text else { return }
        let target = url(key.path, in: key.bakery)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: target, options: .atomic)
        } catch {
            print("LLMDesigner: \(target.path) konnte nicht gespeichert werden: \(error)")
        }
    }

    private func saveNow(_ key: FileKey) {
        guard let task = saveTasks.removeValue(forKey: key) else { return }
        task.cancel()
        save(key)
    }

    func saveFiles(of id: UUID) {
        for key in saveTasks.keys where key.bakery == id { saveNow(key) }
    }

    func saveAll() {
        for key in Array(saveTasks.keys) { saveNow(key) }
        records.saveAll()
    }

    var pendingSaveIDs: Set<UUID> { records.pendingSaveIDs.union(saveTasks.keys.map(\.bakery)) }

    func discardPendingSave(_ id: UUID) {
        for key in Array(saveTasks.keys) where key.bakery == id {
            saveTasks[key]?.cancel()
            saveTasks[key] = nil
        }
        records.discardPendingSave(id)
        files[id] = nil
    }

    // MARK: Containers

    @discardableResult
    func create(title: String = "", folder: Folder.ID? = nil) -> CodeBakery {
        loadIfNeeded()
        var made = CodeBakery(title: title)
        made.folderID = folder
        let added = records.add(made)
        // On disk at once: its files are written before the record's pause is over.
        records.saveNow(added.id)
        try? FileManager.default.createDirectory(at: projectURL(added.id), withIntermediateDirectories: true)
        files[added.id] = []
        return added
    }

    /// The whole container goes to the Trash; returns what brings it back.
    func delete(_ id: UUID) -> (@MainActor () -> Void)? {
        guard let record = bakery(id) else { return nil }
        saveFiles(of: id)
        records.saveNow(id)
        tasks[id]?.cancel()
        tasks[id] = nil
        work[id] = nil
        let folder = records.store.folder(of: id)
        var trashed: NSURL?
        try? FileManager.default.trashItem(at: folder, resultingItemURL: &trashed)
        files[id] = nil
        records.remove(id)
        let place = trashed as URL?
        return { [weak self] in
            guard let self, self.bakery(id) == nil else { return }
            if let place { try? FileManager.default.moveItem(at: place, to: folder) }
            self.records.restore(record)
        }
    }
}
