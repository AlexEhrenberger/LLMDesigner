import Foundation

/// The CometAPI key, in a file of its own in the library (`cometapi.token`), readable only by this user and kept out of
/// Git: a key in `Einstellungen.plist` would travel with every copy of the settings, and one in the code with every
/// clone. The settings field writes it here; it can also be put there by hand.
enum CometAPIToken {
    static let fileName = "cometapi.token"
    static let ignoreLine = "/\(fileName)"

    static func url(in library: URL) -> URL {
        library.appendingPathComponent(fileName)
    }

    /// The key, without the line break an editor adds; empty when there is none.
    static func read(in library: URL) -> String {
        guard let text = try? String(contentsOf: url(in: library), encoding: .utf8) else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Writes the key (an empty one removes the file). The ignore rule goes in first, so Git never sees the file.
    static func write(_ token: String, in library: URL) throws {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = url(in: library)
        guard !value.isEmpty else {
            try? FileManager.default.removeItem(at: target)
            return
        }
        try ensureIgnored(in: library)
        try Data((value + "\n").utf8).write(to: target, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }

    /// Libraries with Git from before CometAPI have a `.gitignore` without the line.
    static func ensureIgnored(in library: URL) throws {
        let ignore = library.appendingPathComponent(".gitignore")
        guard FileManager.default.fileExists(atPath: ignore.path) else { return }
        var text = try String(contentsOf: ignore, encoding: .utf8)
        guard !text.split(separator: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces) == ignoreLine }) else { return }
        if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
        text += "\n# CometAPI: Schlüssel, nie in Git\n\(ignoreLine)\n"
        try text.write(to: ignore, atomically: true, encoding: .utf8)
    }
}
