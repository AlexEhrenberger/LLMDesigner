import Foundation

/// What the model wrote, taken apart: the words for the person and the files for the project. A file comes as a line
/// with its name and a code block behind it; the block holds the whole file, or pieces to search and replace.
struct BakeryAnswer: Equatable, Sendable {
    struct Edit: Equatable, Sendable {
        var search: String
        var replacement: String
    }

    enum Step: Equatable, Sendable {
        case write(path: String, text: String)
        case edit(path: String, edits: [Edit])
        case delete(path: String)

        var path: String {
            switch self {
            case .write(let path, _), .edit(let path, _), .delete(let path): path
            }
        }
    }

    /// The answer without the files' code.
    var words = ""
    var steps: [Step] = []
    /// A code block that began and never ended: the answer was cut off in this file.
    var unfinished: String?
    /// How many lines of the unfinished file are there, for the progress while the model writes.
    var unfinishedLines = 0

    private static let name = #"[`*"„“]*([\p{L}\p{N} ._()/-]+?\.(?:html?|css|js|json|txt|md|csv|svg))[`*"“”]*"#
    private static let nameLine = try! NSRegularExpression(pattern: #"^\s*(?:#{1,6}\s*)?[*_`]*(?:datei|file|filename|dateiname)\s*:?[*_`]*\s*:?\s*"# + name + #"\s*(?:\([^)]*\))?\s*:?\s*$"#, options: [.caseInsensitive])
    /// Only the name on a line of its own, as a heading or in bold.
    private static let bareName = try! NSRegularExpression(pattern: #"^\s*(?:#{1,6}\s+)?"# + name + #"\s*:?[*`]*\s*$"#, options: [.caseInsensitive])
    private static let deleteLine = try! NSRegularExpression(pattern: #"^\s*[*_`]*(?:löschen|loeschen|delete)\s*:[*_`]*\s*"# + name + #"\s*$"#, options: [.caseInsensitive])
    private static let fenceName = try! NSRegularExpression(pattern: #"(?:^|[\s:="'])([\p{L}\p{N}._()/-]+\.(?:html?|css|js|json|txt|md|csv|svg))["']?\s*$"#, options: [.caseInsensitive])

    private static func match(_ expression: NSRegularExpression, _ line: String) -> String? {
        let range = NSRange(line.startIndex..., in: line)
        guard let found = expression.firstMatch(in: line, range: range), let name = Range(found.range(at: 1), in: line) else { return nil }
        return line[name].trimmingCharacters(in: .whitespaces)
    }

    static func parse(_ text: String) -> BakeryAnswer {
        var answer = BakeryAnswer()
        var words: [String] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let path = match(deleteLine, line) {
                answer.steps.append(.delete(path: path))
                index += 1
                continue
            }
            let ticks = trimmed.prefix { $0 == "`" }.count
            guard ticks >= 3 else { words.append(line); index += 1; continue }

            let info = String(trimmed.dropFirst(ticks)).trimmingCharacters(in: .whitespaces)
            var code: [String] = []
            var closed = false
            var scan = index + 1
            while scan < lines.count {
                let inner = lines[scan].trimmingCharacters(in: .whitespaces)
                if inner.count >= ticks, inner.allSatisfy({ $0 == "`" }) { closed = true; break }
                code.append(lines[scan])
                scan += 1
            }
            // The name stands in the line above, or behind the opening of the block.
            var path = match(fenceName, info)
            if path == nil, let last = words.lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
               let named = match(nameLine, words[last]) ?? match(bareName, words[last]) {
                path = named
                words.removeSubrange(last...)
            }
            index = scan + 1
            guard let path else {
                // An example in the talk: it stays in the words and never overwrites a file.
                words += lines[(index - code.count - 2)..<min(index, lines.count)]
                continue
            }
            guard closed else {
                answer.unfinished = path
                answer.unfinishedLines = code.count
                break
            }
            if let edits = edits(in: code) {
                answer.steps.append(.edit(path: path, edits: edits))
            } else {
                answer.steps.append(.write(path: path, text: code.joined(separator: "\n") + "\n"))
            }
        }
        var joined = words.joined(separator: "\n")
        while joined.contains("\n\n\n") { joined = joined.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        answer.words = joined.trimmingCharacters(in: .whitespacesAndNewlines)
        return answer
    }

    /// Pieces in the form `<<<<<<< SUCHEN … ======= … >>>>>>> ERSETZEN`; nil when the block is a whole file.
    private static func edits(in code: [String]) -> [Edit]? {
        guard code.contains(where: { $0.hasPrefix("<<<<<<<") }) else { return nil }
        var edits: [Edit] = []
        var search: [String] = []
        var replacement: [String] = []
        var part = 0
        for line in code {
            if line.hasPrefix("<<<<<<<") { part = 1; search = []; replacement = [] }
            else if line.hasPrefix("======="), part == 1 { part = 2 }
            else if line.hasPrefix(">>>>>>>"), part == 2 {
                edits.append(Edit(search: search.joined(separator: "\n"), replacement: replacement.joined(separator: "\n")))
                part = 0
            } else if part == 1 { search.append(line) } else if part == 2 { replacement.append(line) }
        }
        // A piece without its end: nothing of it is used.
        if part != 0 { edits.append(Edit(search: "", replacement: "")) }
        return edits
    }
}

/// The rules for code the model or another agent puts into a project.
enum BakeryRules {
    /// Packages and styles loaded from the web. CodeBakery works with plain HTML, CSS and JavaScript: what others
    /// host would change under the person's feet and tell a stranger who opens the page.
    static func externalPackage(in text: String, kind: BakeryFileKind) -> String? {
        let patterns: [String]
        switch kind {
        case .html:
            patterns = [#"<script\b[^>]*\bsrc\s*=\s*["']?\s*((?:https?:)?//[^"'\s>]+)"#,
                        #"<link\b(?=[^>]*\brel\s*=\s*["']?(?:stylesheet|preload|modulepreload))[^>]*\bhref\s*=\s*["']?\s*((?:https?:)?//[^"'\s>]+)"#,
                        #"@import\s+(?:url\(\s*)?["']?\s*((?:https?:)?//[^"'\s)]+)"#,
                        #"\b(?:import|from)\s*\(?\s*["']((?:https?:)?//[^"']+)["']"#]
        case .css:
            patterns = [#"@import\s+(?:url\(\s*)?["']?\s*((?:https?:)?//[^"'\s)]+)"#]
        case .javascript:
            patterns = [#"\b(?:import|from)\s*\(?\s*["']((?:https?:)?//[^"']+)["']"#, #"\bimportScripts\s*\(\s*["']((?:https?:)?//[^"']+)["']"#]
        case .text, .picture:
            return nil
        }
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let found = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(found.range(at: 1), in: text) else { continue }
            return String(text[range])
        }
        return nil
    }

    /// A line like `/* … Rest wie bisher … */`: the model left something out, and the file would lose it.
    static func leavesOut(_ text: String) -> Bool {
        let pattern = #"^\s*(?:/\*|//|<!--|\*)?\s*(?:\.\.\.|…|\[\.\.\.\]).{0,60}\b(?:rest|bisher\w*|bestehend\w*|unverändert\w*|restlich\w*|übrig\w*|existing|unchanged|remaining|same as before|previous)\b|^\s*(?:/\*|//|<!--)\s*(?:rest|restlich\w*|übrig\w*|bestehend\w*|existing|remaining)\b.{0,60}(?:bleibt|unverändert|wie bisher|unchanged|same|\.\.\.|…)"#
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .anchorsMatchLines]) else { return false }
        return expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The text with the pieces replaced, or nil when one isn't there exactly once.
    static func applying(_ edits: [BakeryAnswer.Edit], to text: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        for edit in edits {
            let search = trimmedEnds(edit.search.components(separatedBy: "\n"))
            guard !search.isEmpty else { return nil }
            let replacement = edit.replacement.isEmpty ? [] : edit.replacement.components(separatedBy: "\n")
            guard let range = place(of: search, in: lines) else { return nil }
            lines.replaceSubrange(range, with: replacement)
        }
        return lines.joined(separator: "\n")
    }

    private static func trimmedEnds(_ lines: [String]) -> [String] {
        func isBlank(_ line: String) -> Bool { line.allSatisfy(\.isWhitespace) }
        var lines = lines[...]
        while let first = lines.first, isBlank(first) { lines = lines.dropFirst() }
        while let last = lines.last, isBlank(last) { lines = lines.dropLast() }
        return Array(lines)
    }

    /// Where the lines stand: first exactly, then without looking at indentation, which small models get wrong.
    private static func place(of search: [String], in lines: [String]) -> Range<Int>? {
        guard search.count <= lines.count else { return nil }
        for normalized in [{ (line: String) in line }, { $0.trimmingCharacters(in: .whitespaces) }] {
            let wanted = search.map(normalized)
            let have = lines.map(normalized)
            let found = (0...(have.count - wanted.count)).filter { start in wanted.indices.allSatisfy { have[start + $0] == wanted[$0] } }
            if found.count == 1 { return found[0]..<(found[0] + wanted.count) }
            if found.count > 1 { return nil }
        }
        return nil
    }
}
