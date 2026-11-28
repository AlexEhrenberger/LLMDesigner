import Foundation
import Testing
@testable import LLMDesigner

/// The Tresor: the key derivation, and a real encrypted disk image in a temporary folder – made, mounted, written,
/// locked, opened again, its password changed. Test passwords are made up here; no image of the person is touched.
@Suite("Tresor: AES-256-Bibliothek", .serialized)
struct LibraryVaultTests {
    /// Few rounds keep the tests quick; the app uses `LibraryVault.defaultRounds`.
    private static let rounds = 2_000
    private static let password = "Testpasswort-\(UUID().uuidString.prefix(8))"
    private static var hasDiskImages: Bool { FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil") }

    /// The read-only mount point a locked Tresor leaves behind, taken away after a test.
    private func removeMountPoint(of vault: LibraryVault) {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: vault.mountPoint.path)
        try? FileManager.default.removeItem(at: vault.mountPoint)
    }

    private func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TresorTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func theKeyIsDerivedNotThePassword() throws {
        let salt = try LibraryVault.randomSalt()
        let key = try LibraryVault.passphrase(for: "geheim123", salt: salt, rounds: Self.rounds)
        #expect(key.count == 64)
        #expect(key.allSatisfy { $0.isHexDigit })
        #expect(key != "geheim123")
        #expect(try LibraryVault.passphrase(for: "geheim123", salt: salt, rounds: Self.rounds) == key, "the same password and salt give the same key")
        #expect(try LibraryVault.passphrase(for: "geheim124", salt: salt, rounds: Self.rounds) != key)
        #expect(try LibraryVault.passphrase(for: "geheim123", salt: LibraryVault.randomSalt(), rounds: Self.rounds) != key, "another Tresor, another key")
        #expect(salt.count == 32)
        // A known vector of PBKDF2-HMAC-SHA256 (RFC 7914, section 11): the derivation is the standard one.
        let vector = try LibraryVault.passphrase(for: "passwd", salt: Data("salt".utf8), rounds: 1)
        #expect(vector.hasPrefix("55ac046e56e3089fec1691c22544b605"))
    }

    @Test func passwordRules() {
        #expect(throws: VaultError.passwordTooShort) { try LibraryVault.checkPassword("kurz", repeated: "kurz") }
        #expect(throws: VaultError.passwordsDiffer) { try LibraryVault.checkPassword("langgenug1", repeated: "langgenug2") }
        #expect(throws: Never.self) { try LibraryVault.checkPassword("langgenug1", repeated: "langgenug1") }
    }

    @Test(.enabled(if: hasDiskImages)) func aLibraryIsReadableOnlyThroughTheApp() throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        // A small plain library with a secret in it.
        let plain = try AppLibrary.create(at: folder.appendingPathComponent("Klartext.llmdlibrary"))
        let secret = "Geheimnis-\(UUID().uuidString)"
        try Data("# Tagebuch\n\n\(secret)\n".utf8).write(to: plain.url.appendingPathComponent("Documents/notiz.md"))

        let vault = try LibraryVault.create(at: folder.appendingPathComponent("Klartext.llmdtresor"), password: Self.password, rounds: Self.rounds)
        defer { removeMountPoint(of: vault) }
        #expect(LibraryVault.isVault(vault.url))
        #expect(!AppLibrary.isLibrary(vault.url))
        let session = try VaultSession.unlock(vault, password: Self.password)
        var locked = false
        defer { if !locked { try? session.lock() } }
        #expect(LibraryVault.isMounted(session.mountPoint))
        try LibraryVault.copyVerified(plain.url, to: vault.libraryURL(at: session.mountPoint))
        let inside = try session.library()
        #expect(inside.isEncrypted)
        #expect(inside.name == "Klartext")
        #expect(inside.isAt(vault.url))
        #expect(inside.location.path == vault.url.path)
        #expect(try String(contentsOf: inside.url.appendingPathComponent("Documents/notiz.md"), encoding: .utf8).contains(secret))
        try session.lock()
        locked = true
        #expect(!LibraryVault.isMounted(session.mountPoint))
        // Whatever writes late finds the empty mount point read-only, not a place for plain files.
        #expect(throws: (any Error).self) {
            try Data("spät".utf8).write(to: session.mountPoint.appendingPathComponent("spaet.txt"))
        }
        #expect(throws: (any Error).self) {
            try FileManager.default.createDirectory(at: session.mountPoint.appendingPathComponent("Chats"), withIntermediateDirectories: true)
        }

        // At rest no file of the Tresor holds the secret, nor the password.
        let enumerator = FileManager.default.enumerator(at: vault.url, includingPropertiesForKeys: [.isRegularFileKey])
        var files = 0
        while let file = enumerator?.nextObject() as? URL {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true, let data = try? Data(contentsOf: file) else { continue }
            files += 1
            #expect(data.range(of: Data(secret.utf8)) == nil, "\(file.lastPathComponent) holds the plain text")
            #expect(data.range(of: Data(Self.password.utf8)) == nil, "\(file.lastPathComponent) holds the password")
        }
        #expect(files > 1)

        // The Finder's way – the image with the plain password – doesn't open it.
        #expect(throws: VaultError.wrongPassword) {
            try DiskImageTool.run(["attach", "-stdinpass", "-nobrowse", "-noautoopen", "-mountpoint", session.mountPoint.path, vault.imageURL.path], input: Self.password)
        }
        #expect(throws: VaultError.wrongPassword) { try VaultSession.unlock(vault, password: "falsches-Passwort") }

        // With the password it opens again, with everything in it.
        let again = try VaultSession.unlock(try LibraryVault.open(vault.url), password: Self.password)
        defer { try? again.lock() }
        #expect(try String(contentsOf: again.library().url.appendingPathComponent("Documents/notiz.md"), encoding: .utf8).contains(secret))
    }

    @Test(.enabled(if: hasDiskImages)) func aNewPasswordReplacesTheOld() throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let vault = try LibraryVault.create(at: folder.appendingPathComponent("Wechsel.llmdtresor"), password: Self.password, rounds: Self.rounds)
        defer { removeMountPoint(of: vault) }
        let newPassword = Self.password + "-neu"
        try vault.changePassword(from: Self.password, to: newPassword)
        #expect(throws: VaultError.wrongPassword) { try VaultSession.unlock(vault, password: Self.password) }
        let session = try VaultSession.unlock(vault, password: newPassword)
        try session.lock()
        #expect(throws: VaultError.wrongPassword) { try vault.changePassword(from: "nicht-das-alte", to: "egal-egal") }
    }

    @Test func aCopyIsCheckedFileByFile() throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("Quelle", isDirectory: true)
        try FileManager.default.createDirectory(at: source.appendingPathComponent("Unter"), withIntermediateDirectories: true)
        try Data("eins".utf8).write(to: source.appendingPathComponent("a.txt"))
        try Data("zwei zwei".utf8).write(to: source.appendingPathComponent("Unter/b.txt"))
        let target = folder.appendingPathComponent("Ziel", isDirectory: true)
        try LibraryVault.copyVerified(source, to: target)
        let copied = LibraryVault.inventory(target)
        #expect(copied.count == 2)
        #expect(copied.bytes == 13)
        #expect(LibraryVault.freeURL(named: "Ziel", in: folder).lastPathComponent == "Ziel.llmdtresor")
    }

    @Test func notATresor() throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(throws: VaultError.notAVault("Nichts")) { try LibraryVault.open(folder.appendingPathComponent("Nichts.llmdtresor")) }
    }
}
