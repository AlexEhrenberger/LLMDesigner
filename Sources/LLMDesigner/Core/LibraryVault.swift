import CommonCrypto
import Foundation
import Security
import UniformTypeIdentifiers

/// A Tresor: a whole library encrypted with AES-256, for backups in iCloud or on drives others can read.
///
/// A Tresor is a package `Name.llmdtresor` with two things in it: `Tresor.json` (format, id, salt, rounds – nothing
/// secret) and `Bibliothek.sparsebundle`, an encrypted macOS disk image (AES-256, APFS inside). The library lies in
/// the image as `Name.llmdlibrary`, with all its files as they always are, so every part of the app (Git, LaTeX,
/// PDFs, llmd) works on it unchanged while it is open.
///
/// The image's passphrase is not the person's password: the app derives it from the password with PBKDF2-HMAC-SHA256
/// and the Tresor's own salt. So even the Finder, offered the password, can't open the image; only LLM Designer can.
/// While the library is open the image is mounted where only this user can reach it, hidden from the Finder and
/// Spotlight; closing the library or quitting the app unmounts it, and then nothing of it is readable without the
/// password. A forgotten password can't be recovered.
struct LibraryVault: Sendable {
    static let fileExtension = "llmdtresor"
    static let contentType = UTType(exportedAs: "app.llmdesigner.vault", conformingTo: .package)
    static let infoFileName = "Tresor.json"
    static let imageName = "Bibliothek.sparsebundle"
    static let formatVersion = 1
    /// PBKDF2 rounds for new Tresors; a Tresor keeps the count it was made with.
    static let defaultRounds = 600_000
    static let minimumPasswordLength = 8
    /// How big the image may grow; a sparse bundle only takes the space it uses.
    static let maximumSize = "1t"

    struct Info: Codable, Sendable {
        var format = LibraryVault.formatVersion
        var id: String
        var salt: String
        var rounds: Int
        var created: Date
        /// "AES-256", for whoever finds the file.
        var encryption = "AES-256 (macOS-Disk-Image), Schlüssel per PBKDF2-HMAC-SHA256"
    }

    let url: URL
    let info: Info

    var name: String { url.deletingPathExtension().lastPathComponent }
    var imageURL: URL { url.appendingPathComponent(Self.imageName, isDirectory: true) }

    // MARK: Finding

    static func isVault(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        return fileManager.fileExists(atPath: url.appendingPathComponent(infoFileName).path)
            && fileManager.fileExists(atPath: url.appendingPathComponent(imageName).path)
    }

    static func open(_ url: URL) throws -> LibraryVault {
        guard isVault(url) else { throw VaultError.notAVault(url.deletingPathExtension().lastPathComponent) }
        let data = try Data(contentsOf: url.appendingPathComponent(infoFileName))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let info = try decoder.decode(Info.self, from: data)
        guard info.format <= formatVersion else { throw VaultError.newerFormat }
        return LibraryVault(url: AppLibrary.normalized(url), info: info)
    }

    // MARK: Keys

    /// The image's passphrase: 32 bytes of PBKDF2-HMAC-SHA256 over the password, as hex.
    static func passphrase(for password: String, salt: Data, rounds: Int) throws -> String {
        var derived = [UInt8](repeating: 0, count: 32)
        let passwordBytes = Array(password.utf8)
        let status = salt.withUnsafeBytes { saltBuffer in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2),
                password, passwordBytes.count,
                saltBuffer.bindMemory(to: UInt8.self).baseAddress, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds),
                &derived, derived.count
            )
        }
        guard status == kCCSuccess else { throw VaultError.keyDerivation }
        let hex = derived.map { String(format: "%02x", $0) }.joined()
        for index in derived.indices { derived[index] = 0 }
        return hex
    }

    func passphrase(for password: String) throws -> String {
        guard let salt = Data(base64Encoded: info.salt) else { throw VaultError.damaged }
        return try Self.passphrase(for: password, salt: salt, rounds: info.rounds)
    }

    static func randomSalt() throws -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw VaultError.keyDerivation }
        return Data(bytes)
    }

    static func checkPassword(_ password: String, repeated: String) throws {
        guard password.count >= minimumPasswordLength else { throw VaultError.passwordTooShort }
        guard password == repeated else { throw VaultError.passwordsDiffer }
    }

    // MARK: Making

    /// A new, empty Tresor at `url` (ending in `.llmdtresor`).
    static func create(at url: URL, password: String, rounds: Int = defaultRounds) throws -> LibraryVault {
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: url.path) else { throw LibraryError.exists(url.deletingPathExtension().lastPathComponent) }
        let salt = try randomSalt()
        let info = Info(id: UUID().uuidString, salt: salt.base64EncodedString(), rounds: rounds, created: Date())
        let vault = LibraryVault(url: AppLibrary.normalized(url), info: info)
        let key = try passphrase(for: password, salt: salt, rounds: rounds)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(info).write(to: url.appendingPathComponent(infoFileName), options: .atomic)
            try DiskImageTool.run(["create", "-type", "SPARSEBUNDLE", "-fs", "APFS", "-encryption", "AES-256", "-stdinpass",
                                   "-volname", String(vault.name.prefix(27)), "-size", maximumSize, vault.imageURL.path], input: key)
        } catch {
            try? fileManager.removeItem(at: url)
            throw error
        }
        return vault
    }

    // MARK: Opening and closing

    /// Where the image is mounted while it is open: under the user's own temporary folder, which only they can read.
    var mountPoint: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("LLMDesigner-Tresor", isDirectory: true)
            .appendingPathComponent(info.id, isDirectory: true)
    }

    /// The library inside the mounted image.
    func libraryURL(at mountPoint: URL) -> URL {
        mountPoint.appendingPathComponent(name).appendingPathExtension(AppLibrary.fileExtension)
    }

    /// The library in an open Tresor: the one folder package on its volume (its name may differ after a rename).
    static func library(in mountPoint: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: mountPoint, includingPropertiesForKeys: nil)) ?? []
        return items.first { $0.pathExtension == AppLibrary.fileExtension && AppLibrary.isLibrary($0) }
    }

    /// Mounts the image with the derived passphrase; returns where. A mount left from a crash is taken off first.
    @discardableResult
    func attach(passphrase: String) throws -> URL {
        let point = mountPoint
        let fileManager = FileManager.default
        if Self.isMounted(point) { try? Self.detach(point, force: true) }
        try fileManager.createDirectory(at: point, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: point.deletingLastPathComponent().path)
        // A detached Tresor leaves its mount point read-only (see `detach`); the image needs it writable again.
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: point.path)
        do {
            try DiskImageTool.run(["attach", "-stdinpass", "-nobrowse", "-noautoopen", "-owners", "on", "-mountpoint", point.path, imageURL.path], input: passphrase)
        } catch {
            try? fileManager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: point.path)
            throw error
        }
        // Spotlight keeps its index of a volume on the volume, but it needn't read the library at all.
        let marker = point.appendingPathComponent(".metadata_never_index")
        if !fileManager.fileExists(atPath: marker.path) { fileManager.createFile(atPath: marker.path, contents: Data()) }
        return point
    }

    static func isMounted(_ point: URL) -> Bool {
        let path = point.standardizedFileURL.resolvingSymlinksInPath().path
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) ?? []
        return volumes.contains { $0.standardizedFileURL.resolvingSymlinksInPath().path == path }
    }

    /// Unmounts; `force` when a file is still held open (only after everything was written). The empty mount point
    /// stays behind read-only: work that still writes late (a cancelled answer saving itself) then fails instead of
    /// making plain folders where the encrypted volume was.
    static func detach(_ point: URL, force: Bool = false) throws {
        if isMounted(point) {
            do {
                try DiskImageTool.run(["detach", point.path] + (force ? ["-force"] : []), input: nil)
            } catch where !force {
                try DiskImageTool.run(["detach", point.path, "-force"], input: nil)
            }
        }
        guard !isMounted(point), FileManager.default.fileExists(atPath: point.path) else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: point.path)
    }

    func detach() throws { try Self.detach(mountPoint) }

    /// A new password: the image's passphrase changes, its contents stay.
    func changePassword(from old: String, to new: String) throws {
        let oldKey = try passphrase(for: old)
        let newKey = try passphrase(for: new)
        try DiskImageTool.run(["chpass", "-oldstdinpass", "-newstdinpass", imageURL.path], input: oldKey + "\0" + newKey)
    }

    // MARK: Copies

    /// Copies a folder with everything (permissions, dates, extended attributes) and checks that every file arrived
    /// with its size; the copy is removed if not.
    static func copyVerified(_ source: URL, to target: URL) throws {
        try DiskImageTool.runTool("/usr/bin/ditto", [source.path, target.path])
        let expected = inventory(source)
        let arrived = inventory(target)
        guard expected.count == arrived.count, expected.bytes == arrived.bytes else {
            try? FileManager.default.removeItem(at: target)
            throw VaultError.copyIncomplete(arrived.count, expected.count)
        }
    }

    /// Files and bytes under a folder (Finder's `.DS_Store` left out).
    static func inventory(_ folder: URL) -> (count: Int, bytes: Int64) {
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
        var count = 0
        var bytes: Int64 = 0
        while let file = enumerator?.nextObject() as? URL {
            guard file.lastPathComponent != ".DS_Store",
                  let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else { continue }
            count += 1
            bytes += Int64(values.fileSize ?? 0)
        }
        return (count, bytes)
    }

    /// A free place for a Tresor with this name in `folder`: "Name", "Name 2", …
    static func freeURL(named name: String, in folder: URL) -> URL {
        var candidate = folder.appendingPathComponent(name).appendingPathExtension(fileExtension)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(name) \(number)").appendingPathExtension(fileExtension)
            number += 1
        }
        return candidate
    }
}

/// An open Tresor: where its image is mounted, and its passphrase for a remount (after a rename or a backup) without
/// asking again. The passphrase stays in memory only, never on disk or in a log.
final class VaultSession: @unchecked Sendable {
    let vault: LibraryVault
    let mountPoint: URL
    let passphrase: String

    init(vault: LibraryVault, mountPoint: URL, passphrase: String) {
        self.vault = vault
        self.mountPoint = mountPoint
        self.passphrase = passphrase
    }

    /// Opens a Tresor with the person's password.
    static func unlock(_ vault: LibraryVault, password: String) throws -> VaultSession {
        let key = try vault.passphrase(for: password)
        let point = try vault.attach(passphrase: key)
        return VaultSession(vault: vault, mountPoint: point, passphrase: key)
    }

    /// The library inside, as an `AppLibrary` that knows its Tresor.
    func library() throws -> AppLibrary {
        guard let url = LibraryVault.library(in: mountPoint) else { throw VaultError.noLibraryInside }
        return AppLibrary(url: url, vault: self)
    }

    func lock() throws { try LibraryVault.detach(mountPoint) }
}

enum VaultError: LocalizedError, Equatable {
    case notAVault(String)
    case newerFormat
    case damaged
    case wrongPassword
    case passwordTooShort
    case passwordsDiffer
    case keyDerivation
    case noLibraryInside
    case copyIncomplete(Int, Int)
    case tool(String)

    var errorDescription: String? {
        switch self {
        case .notAVault(let name): "„\(name)“ ist kein Tresor von LLM Designer."
        case .newerFormat: "Dieser Tresor stammt aus einer neueren Version von LLM Designer."
        case .damaged: "Die Datei „\(LibraryVault.infoFileName)“ des Tresors ist beschädigt."
        case .wrongPassword: "Das Passwort stimmt nicht."
        case .passwordTooShort: "Das Passwort braucht mindestens \(LibraryVault.minimumPasswordLength) Zeichen."
        case .passwordsDiffer: "Die beiden Passwörter sind nicht gleich."
        case .keyDerivation: "Der Schlüssel konnte nicht berechnet werden."
        case .noLibraryInside: "Im Tresor liegt keine Bibliothek."
        case .copyIncomplete(let copied, let expected): "Beim Kopieren kamen nur \(copied) von \(expected) Dateien an. Das Original bleibt, wie es ist."
        case .tool(let message): message
        }
    }
}

/// `hdiutil` (and `ditto`), the system's own tools for disk images. A passphrase goes in through standard input,
/// never as an argument (others could see those in the process list), and never into an error message.
enum DiskImageTool {
    static func run(_ arguments: [String], input: String?) throws {
        try runTool("/usr/bin/hdiutil", arguments, input: input)
    }

    static func runTool(_ tool: String, _ arguments: [String], input: String? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let errors = Pipe()
        let output = Pipe()
        process.standardError = errors
        process.standardOutput = output
        let stdin = Pipe()
        process.standardInput = stdin
        try process.run()
        if let input {
            stdin.fileHandleForWriting.write(Data(input.utf8))
        }
        try? stdin.fileHandleForWriting.close()
        // Read while it runs: a full pipe would make the tool wait forever.
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        _ = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errorData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = message.lowercased()
            if lower.contains("authentifizierung") || lower.contains("authentication") { throw VaultError.wrongPassword }
            let name = (tool as NSString).lastPathComponent
            throw VaultError.tool(message.isEmpty ? "\(name) ist mit Code \(process.terminationStatus) beendet worden." : "\(name): \(message)")
        }
    }
}
