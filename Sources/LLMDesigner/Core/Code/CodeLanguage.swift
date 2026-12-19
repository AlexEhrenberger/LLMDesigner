import Foundation

/// The languages the app knows in code blocks, in the chat as in Writer Studio and Presenter Studio: they are coloured,
/// indented and formatted for their language. Python and SQL can also be shown as a flow chart in the content analysis.
enum CodeLanguage: String, CaseIterable, Identifiable, Sendable {
    case python, sql, html, css, javascript, markdown

    var id: String { rawValue }

    var label: String {
        switch self {
        case .python: "Python"
        case .sql: "SQL"
        case .html: "HTML"
        case .css: "CSS"
        case .javascript: "JavaScript"
        case .markdown: "Markdown"
        }
    }

    /// What the code block's fence says in Markdown: ```` ```python ````.
    var fence: String { rawValue }

    /// One level of indentation: four spaces in Python and SQL, two in the languages of the web and Markdown, as their formatters have it.
    var indent: String {
        switch self {
        case .python, .sql: "    "
        case .html, .css, .javascript, .markdown: "  "
        }
    }

    /// Whether the code has steps that can be drawn as a flow chart.
    var hasFlowcharts: Bool { self == .python || self == .sql }

    /// The language a fence's name stands for: `python`, `py`, `sql`, `postgresql`, …
    init?(fence name: String) {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "{" || $0 == "," }).first.map(String.init) ?? ""
        switch name {
        case "python", "py", "python3", "py3", "ipython", "pycon": self = .python
        case "sql", "mysql", "postgres", "postgresql", "pgsql", "plpgsql", "sqlite", "tsql", "plsql", "mariadb", "sparksql", "hiveql", "bigquery":
            self = .sql
        case "html", "htm", "html5", "xhtml", "svg": self = .html
        case "css": self = .css
        case "javascript", "js", "mjs", "cjs", "ecmascript", "node": self = .javascript
        case "markdown", "md", "mdown", "mkd", "commonmark", "gfm": self = .markdown
        default: return nil
        }
    }

    /// The language of a block: what its fence says, or a guess when the fence says nothing.
    static func of(fence: String, code: String) -> CodeLanguage? {
        if !fence.isEmpty { return CodeLanguage(fence: fence) }
        // The beginning tells; a growing block is asked again with every piece.
        return detect(code.utf16.count > 4000 ? String(code.prefix(4000)) : code)
    }

    /// A guess for code without a language: only when the code clearly is one (a tag of HTML, a statement of SQL, a
    /// `def` or an `import` of Python, several kinds of Markdown's markup).
    static func detect(_ code: String) -> CodeLanguage? {
        if looksLikeHTML(code) { return .html }
        let lines = code.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("--") }
        guard let first = lines.first else { return nil }

        let words = Set(code.uppercased().split(whereSeparator: { !$0.isLetter && $0 != "_" }).map(String.init))
        let firstWord = first.uppercased().split(whereSeparator: { !$0.isLetter && $0 != "_" }).first.map(String.init) ?? ""
        let starters: Set<String> = ["SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "ALTER", "DROP", "WITH", "TRUNCATE", "MERGE"]
        let companions: Set<String> = ["FROM", "INTO", "SET", "TABLE", "VALUES", "WHERE", "JOIN", "AS", "VIEW", "INDEX", "SELECT"]
        // Prose that starts with "select" or "with" has no SQL punctuation and no capitalised keyword.
        let firstOriginal = first.split(whereSeparator: { !$0.isLetter && $0 != "_" }).first.map(String.init) ?? ""
        let looksLikeSQL = firstOriginal == firstOriginal.uppercased() || code.contains(where: { ";*(=,".contains($0) })
        if looksLikeSQL, starters.contains(firstWord), !words.isDisjoint(with: companions.subtracting([firstWord])) { return .sql }
        if looksLikeSQL, firstWord == "SELECT" || firstWord == "WITH", lines.count > 1 { return .sql }

        let pythonStarts = ["def ", "class ", "import ", "from ", "elif ", "else:", "try:", "except", "finally:", "with ", "lambda ", "return ", "@", "async def ", "print("]
        let signals = lines.filter { line in
            if line.hasPrefix("from "), !line.contains(" import ") { return false }
            if line.hasPrefix("with "), !line.hasSuffix(":") { return false }
            if line.hasPrefix("class "), !line.hasSuffix(":") { return false }
            return pythonStarts.contains { line.hasPrefix($0) }
                || ((line.hasPrefix("if ") || line.hasPrefix("for ") || line.hasPrefix("while ")) && line.hasSuffix(":"))
        }
        if signals.count >= 1, lines.contains(where: { $0.hasSuffix(":") || $0.hasPrefix("import ") || $0.hasPrefix("from ") || $0.hasPrefix("print(") }) {
            return .python
        }
        return looksLikeMarkdown(code) ? .markdown : nil
    }

    private static func looksLikeHTML(_ code: String) -> Bool {
        let start = code.drop { $0.isWhitespace }
        guard start.first == "<" else { return false }
        if start.hasPrefix("<!--") { return code.contains("</") }
        if start.prefix(14).lowercased() == "<!doctype html" { return true }
        let name = start.dropFirst().prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }.lowercased()
        return HTMLTags.known.contains(name) && start.contains(">")
    }

    /// Two kinds of markup that other languages don't have. A `#` line or a `-` line alone is also a comment or YAML.
    private static func looksLikeMarkdown(_ code: String) -> Bool {
        let patterns = [#"(?m)^#{2,6} \S"#, #"\*\*[^*\s][^*\n]*\*\*"#, #"\[[^\]\n]+\]\([^)\s]+\)"#, #"(?m)^\|?\s*:?-{3,}:?\s*\|"#]
        return patterns.filter { code.range(of: $0, options: .regularExpression) != nil }.count >= 2
    }
}
