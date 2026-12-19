import Foundation

// CodeBakery: containers with a small web project each (HTML, CSS, JavaScript and pictures, no packages). One folder
// per container: `CodeBakery/<id>/bakery.json` holds its name and the talk with the model, `CodeBakery/<id>/Projekt/`
// the project's real files. Keys in the file are German.

/// What a file of a project is.
enum BakeryFileKind: String, CaseIterable, Sendable {
    case html, css, javascript, text, picture

    /// The file names that may stand in a project. Anything else (programs, archives, packages) stays out.
    static let extensions: [String: BakeryFileKind] = [
        "html": .html, "htm": .html, "css": .css, "js": .javascript,
        "json": .text, "txt": .text, "md": .text, "csv": .text,
        "svg": .picture, "png": .picture, "jpg": .picture, "jpeg": .picture, "gif": .picture, "webp": .picture, "avif": .picture, "ico": .picture,
    ]

    init?(path: String) {
        guard let kind = Self.extensions[(path as NSString).pathExtension.lowercased()] else { return nil }
        self = kind
    }

    var label: String {
        switch self {
        case .html: "HTML"
        case .css: "CSS"
        case .javascript: "JavaScript"
        case .text: "Text"
        case .picture: "Grafik"
        }
    }

    var symbol: String {
        switch self {
        case .html: "chevron.left.forwardslash.chevron.right"
        case .css: "paintbrush"
        case .javascript: "curlybraces"
        case .text: "doc.text"
        case .picture: "photo"
        }
    }

    /// Where a file that names this kind goes when nothing else is said.
    var standardName: String? {
        switch self {
        case .html: "index.html"
        case .css: "style.css"
        case .javascript: "script.js"
        case .text, .picture: nil
        }
    }

    fileprivate var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// A file of a project: its path inside `Projekt/` (`index.html`, `Bilder/logo.png`) and, for code, its text.
struct BakeryFile: Identifiable, Hashable, Sendable {
    var path: String
    var kind: BakeryFileKind
    /// nil for pictures.
    var text: String?
    var bytes = 0

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var folder: String { (path as NSString).deletingLastPathComponent }
    var isCode: Bool { text != nil }

    var language: CodeLanguage? {
        switch kind {
        case .html: .html
        case .css: .css
        case .javascript: .javascript
        case .text: path.lowercased().hasSuffix(".md") ? .markdown : nil
        case .picture: nil
        }
    }

    /// The start page first, then pages, styles, scripts, texts and pictures.
    static func sorted(_ files: [BakeryFile]) -> [BakeryFile] {
        files.sorted { a, b in
            let first = (a.path.lowercased() == "index.html", b.path.lowercased() == "index.html")
            if first.0 != first.1 { return first.0 }
            if a.kind != b.kind { return a.kind.order < b.kind.order }
            return a.path.localizedStandardCompare(b.path) == .orderedAscending
        }
    }
}

/// Names of files in a project. The model and other agents write names too, so a name can't lead out of the project,
/// can't hide and can't be anything but a web page's file.
enum BakeryPath {
    static let maximumDepth = 4

    enum Problem: LocalizedError, Equatable {
        case empty, outside, hidden, characters, tooDeep, unknownKind(String)

        var errorDescription: String? {
            switch self {
            case .empty: "Der Dateiname fehlt."
            case .outside: "Der Dateiname führt aus dem Projekt heraus."
            case .hidden: "Dateinamen dürfen nicht mit einem Punkt beginnen."
            case .characters: "Der Dateiname enthält Zeichen, die in Webadressen stören. Erlaubt sind Buchstaben, Ziffern, Leerzeichen, Punkt, Minus und Unterstrich."
            case .tooDeep: "So viele Unterordner sind nicht vorgesehen."
            case .unknownKind(let name): "„\(name)“ gehört nicht in eine CodeBakery. Möglich sind HTML, CSS, JavaScript, Texte (json, txt, md, csv) und Grafiken."
            }
        }
    }

    /// The path in its plain form, or why it can't be one: `./css//style.css` → `css/style.css`.
    static func checked(_ raw: String) throws -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !text.isEmpty else { throw Problem.empty }
        guard !text.hasPrefix("/"), !text.hasPrefix("~"), !text.contains("\\"), !text.contains(":") else { throw Problem.outside }
        let parts = text.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0 != "." && !$0.isEmpty }
        guard !parts.isEmpty else { throw Problem.empty }
        guard !parts.contains("..") else { throw Problem.outside }
        guard !parts.contains(where: { $0.hasPrefix(".") }) else { throw Problem.hidden }
        guard parts.count <= maximumDepth else { throw Problem.tooDeep }
        for part in parts {
            guard part.count <= 120, part.allSatisfy({ $0.isLetter || $0.isNumber || " ._-()".contains($0) }) else { throw Problem.characters }
        }
        let path = parts.joined(separator: "/")
        guard BakeryFileKind(path: path) != nil else { throw Problem.unknownKind(parts[parts.count - 1]) }
        return path
    }

    /// A picture's file name as a web address takes it well: `Mein Logo (2).PNG` → `mein-logo-2.png`.
    static func pictureName(_ name: String) -> String {
        let file = name as NSString
        let folded = file.deletingPathExtension.lowercased()
            .replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe").replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ß", with: "ss")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
        let stem = String(folded.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") ? $0 : "-" }).split(separator: "-").joined(separator: "-")
        return (stem.isEmpty ? "grafik" : String(stem.prefix(60))) + "." + file.pathExtension.lowercased()
    }
}

/// What the model did to a file.
struct BakeryChange: Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case neu, geaendert, geloescht

        var label: String {
            switch self {
            case .neu: "neu"
            case .geaendert: "geändert"
            case .geloescht: "gelöscht"
            }
        }
    }
    var path: String
    var kind: Kind
}

extension BakeryChange: Codable {
    private enum CodingKeys: String, CodingKey { case datei, art }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = c.soft(.datei, "")
        kind = c.soft(.art, Kind.geaendert)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(path, forKey: .datei)
        try c.encode(kind, forKey: .art)
    }
}

/// One turn of the talk about a project. The code of an answer isn't kept here: it stands in the files.
struct BakeryMessage: Identifiable, Hashable, Sendable {
    enum Role: String, Codable, Sendable { case person, ki }

    var id = UUID()
    var role: Role
    var text: String
    var changes: [BakeryChange] = []
    /// What couldn't be put into the project, or why there is no answer.
    var problem: String?
    var time = Date()
}

extension BakeryMessage: Codable {
    private enum CodingKeys: String, CodingKey { case id, rolle, text, aenderungen, problem, zeit }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.soft(.id, UUID())
        role = c.soft(.rolle, Role.ki)
        text = c.soft(.text, "")
        changes = c.soft(.aenderungen, [BakeryChange]())
        problem = c.soft(.problem, String?.none)
        time = c.soft(.zeit, Date.distantPast)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(role, forKey: .rolle)
        try c.encode(text, forKey: .text)
        if !changes.isEmpty { try c.encode(changes, forKey: .aenderungen) }
        try c.encodeIfPresent(problem, forKey: .problem)
        try c.encode(time, forKey: .zeit)
    }
}

/// A container: its name, its place in the sidebar and the talk with the model. Its files are in `BakeryLibrary`.
struct CodeBakery: StoredRecord {
    var id = UUID()
    var title = ""
    var messages: [BakeryMessage] = []
    /// The file shown last.
    var openPath: String?
    /// The folder of the sidebar it sits in; nil: outside every folder.
    var folderID: Folder.ID?
    var createdAt = Date()
    var updatedAt = Date()

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Neue CodeBakery" : trimmed
    }
}

extension CodeBakery: Codable {
    private enum CodingKeys: String, CodingKey { case id, titel, gespraech, offeneDatei, ordner, erstellt, geaendert }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.soft(.id, UUID())
        title = c.soft(.titel, "")
        messages = c.soft(.gespraech, [BakeryMessage]())
        openPath = c.soft(.offeneDatei, String?.none)
        folderID = c.soft(.ordner, UUID?.none)
        createdAt = c.soft(.erstellt, Date())
        updatedAt = c.soft(.geaendert, createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .titel)
        try c.encode(messages, forKey: .gespraech)
        try c.encodeIfPresent(openPath, forKey: .offeneDatei)
        try c.encodeIfPresent(folderID, forKey: .ordner)
        try c.encode(createdAt, forKey: .erstellt)
        try c.encode(updatedAt, forKey: .geaendert)
    }
}
