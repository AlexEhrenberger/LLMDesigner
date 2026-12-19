import Foundation

/// Colours HTML (with the CSS and JavaScript inside it) and Markdown (with the code inside it). Like the scanner of the
/// programming languages it only looks at the text, so a page that is still being written is coloured as far as it goes.
/// Tokens come in order and never overlap.
struct MarkupScanner {
    let units: [UInt16]
    private(set) var tokens: [CodeToken] = []

    init(units: [UInt16]) { self.units = units }

    mutating func html() { html(0, units.count) }
    /// A style sheet and a script of their own, as in the files of a CodeBakery.
    mutating func css() { css(0, units.count) }
    mutating func javaScript() { javaScript(0, units.count) }

    // MARK: Reading

    private mutating func add(_ start: Int, _ end: Int, _ kind: CodeTokenKind) {
        guard end > start else { return }
        tokens.append(CodeToken(range: NSRange(location: start, length: end - start), kind: kind))
    }

    private func text(_ start: Int, _ end: Int) -> String { String(decoding: units[start..<end], as: UTF16.self) }

    private func at(_ position: Int, _ end: Int) -> UInt16 { position < end ? units[position] : 0 }

    private static func isLetter(_ unit: UInt16) -> Bool { (unit | 0x20) >= 0x61 && (unit | 0x20) <= 0x7A }
    private static func isDigit(_ unit: UInt16) -> Bool { unit >= 0x30 && unit <= 0x39 }
    private static func isSpace(_ unit: UInt16) -> Bool { unit == 0x20 || (unit >= 0x09 && unit <= 0x0D) }
    private static func isWord(_ unit: UInt16) -> Bool { isLetter(unit) || isDigit(unit) || unit == 0x5F || unit == 0x24 || unit > 0x7F }
    private static func isName(_ unit: UInt16) -> Bool { isWord(unit) || unit == 0x2D }

    private func matches(_ word: String, at position: Int, _ end: Int) -> Bool {
        var position = position
        for unit in word.utf16 {
            guard position < end, units[position] == unit || (Self.isLetter(unit) && units[position] | 0x20 == unit) else { return false }
            position += 1
        }
        return true
    }

    /// Where `word` begins from `position` on, or nil.
    private func find(_ word: String, from position: Int, _ end: Int) -> Int? {
        guard let first = word.utf16.first else { return nil }
        var scan = position
        while scan < end {
            if units[scan] == first, matches(word, at: scan, end) { return scan }
            scan += 1
        }
        return nil
    }

    private func endOfLine(_ position: Int, _ end: Int) -> Int {
        var scan = position
        while scan < end, units[scan] != 0x0A { scan += 1 }
        return scan
    }

    private func skipSpaces(_ position: Int, _ end: Int) -> Int {
        var scan = position
        while scan < end, Self.isSpace(units[scan]) { scan += 1 }
        return scan
    }

    /// The end of a string that starts with its quote at `position`; without its end it stops at the line's.
    private func endOfString(_ position: Int, _ end: Int) -> Int {
        let quote = units[position]
        var scan = position + 1
        while scan < end {
            if units[scan] == 0x5C { scan += 2; continue }
            if units[scan] == quote { return scan + 1 }
            if units[scan] == 0x0A { return scan }
            scan += 1
        }
        return end
    }

    private func endOfNumber(_ position: Int, _ end: Int) -> Int {
        var scan = position
        while scan < end, Self.isWord(units[scan]) || units[scan] == 0x2E || units[scan] == 0x25 { scan += 1 }
        return scan
    }

    // MARK: HTML

    private mutating func html(_ start: Int, _ end: Int) {
        var index = start
        while index < end {
            let unit = units[index]
            if unit == 0x26 {                                                   // &amp;
                var scan = index + 1
                while scan < end, scan - index < 32, Self.isWord(units[scan]) || units[scan] == 0x23 { scan += 1 }
                if at(scan, end) == 0x3B, scan > index + 1 { add(index, scan + 1, .constant); index = scan + 1 } else { index += 1 }
            } else if unit != 0x3C {
                index += 1
            } else if matches("<!--", at: index, end) {
                let close = find("-->", from: index + 4, end).map { $0 + 3 } ?? end
                add(index, close, .comment)
                index = close
            } else if at(index + 1, end) == 0x21 || at(index + 1, end) == 0x3F { // <!DOCTYPE …>, <?xml …?>
                let close = find(">", from: index, end).map { $0 + 1 } ?? end
                add(index, close, .decorator)
                index = close
            } else {
                index = tag(index, end)
            }
        }
    }

    /// A tag from its `<` on, and the CSS or JavaScript behind it. Returns where the HTML goes on.
    private mutating func tag(_ start: Int, _ end: Int) -> Int {
        let closes = at(start + 1, end) == 0x2F
        let nameStart = start + (closes ? 2 : 1)
        guard Self.isLetter(at(nameStart, end)) else { return start + 1 }
        var index = nameStart
        while index < end, Self.isName(units[index]) || units[index] == 0x3A { index += 1 }
        add(nameStart, index, .type)
        let name = text(nameStart, index).lowercased()

        var selfClosing = false
        while index < end, units[index] != 0x3E {
            let unit = units[index]
            if Self.isSpace(unit) || unit == 0x2F {
                selfClosing = unit == 0x2F
                index += 1
            } else if unit == 0x3C {
                return index                                                    // the tag was never finished
            } else if unit == 0x3D {
                index = skipSpaces(index + 1, end)
                let quote = at(index, end)
                var close = index
                if quote == 0x22 || quote == 0x27 {
                    close += 1
                    while close < end, units[close] != quote { close += 1 }
                    close = min(close + 1, end)
                } else {
                    while close < end, !Self.isSpace(units[close]), units[close] != 0x3E { close += 1 }
                }
                add(index, close, .string)
                index = close
            } else {
                selfClosing = false
                let attribute = index
                while index < end, !Self.isSpace(units[index]), ![0x3D, 0x3E, 0x2F].contains(units[index]) { index += 1 }
                add(attribute, index, .constant)
            }
        }
        guard index < end else { return end }
        index += 1
        guard !closes, !selfClosing, name == "script" || name == "style" else { return index }
        let close = find("</" + name, from: index, end) ?? end
        if name == "style" { css(index, close) } else { javaScript(index, close) }
        return close
    }

    // MARK: CSS

    private mutating func css(_ start: Int, _ end: Int) {
        var index = start
        while index < end {
            if Self.isSpace(units[index]) || units[index] == 0x7B || units[index] == 0x7D || units[index] == 0x3B {
                index += 1
            } else if matches("/*", at: index, end) {
                index = cssComment(index, end)
            } else {
                // A statement up to its `{` is a selector, up to its `;` or `}` a declaration.
                var scan = index
                var depth = 0
                while scan < end {
                    let unit = units[scan]
                    if unit == 0x22 || unit == 0x27 { scan = endOfString(scan, end); continue }
                    if matches("/*", at: scan, end) { scan = find("*/", from: scan + 2, end).map { $0 + 2 } ?? end; continue }
                    if unit == 0x28 { depth += 1 }
                    if unit == 0x29 { depth = max(0, depth - 1) }
                    if unit == 0x7B || unit == 0x7D || (unit == 0x3B && depth == 0) { break }
                    scan += 1
                }
                if at(scan, end) == 0x7B, units[index] != 0x40 { cssSelector(index, scan) } else { cssDeclaration(index, scan) }
                index = max(scan, index + 1)
            }
        }
    }

    private mutating func cssComment(_ start: Int, _ end: Int) -> Int {
        let close = find("*/", from: start + 2, end).map { $0 + 2 } ?? end
        add(start, close, .comment)
        return close
    }

    private mutating func cssSelector(_ start: Int, _ end: Int) {
        var index = start
        while index < end {
            let unit = units[index]
            if matches("/*", at: index, end) {
                index = cssComment(index, end)
            } else if unit == 0x22 || unit == 0x27 {
                let close = endOfString(index, end)
                add(index, close, .string)
                index = close
            } else if Self.isName(unit) || unit == 0x2E || unit == 0x23 || unit == 0x3A {
                var close = index + 1
                while close < end, Self.isName(units[close]) || (unit == 0x3A && units[close] == 0x3A) { close += 1 }
                add(index, close, unit == 0x3A ? .builtin : .type)
                index = close
            } else {
                index += 1
            }
        }
    }

    /// `color: red` and `@media (min-width: 600px)`.
    private mutating func cssDeclaration(_ start: Int, _ end: Int) {
        var index = start
        var isValue = units[start] == 0x40
        while index < end {
            let unit = units[index]
            if matches("/*", at: index, end) {
                index = cssComment(index, end)
            } else if unit == 0x22 || unit == 0x27 {
                let close = endOfString(index, end)
                add(index, close, .string)
                index = close
            } else if unit == 0x3A {
                isValue = true
                index += 1
            } else if unit == 0x23 || Self.isDigit(unit) || (unit == 0x2E && Self.isDigit(at(index + 1, end))) {
                let close = endOfNumber(index + 1, end)
                add(index, close, .number)
                index = close
            } else if unit == 0x40 || unit == 0x21 {                             // @media, !important
                var close = index + 1
                while close < end, Self.isName(units[close]) { close += 1 }
                add(index, close, .keyword)
                index = close
            } else if Self.isName(unit) {
                var close = index
                while close < end, Self.isName(units[close]) { close += 1 }
                if matches("--", at: index, end) { add(index, close, .builtin) }
                else if !isValue { add(index, close, .constant) }
                else if at(close, end) == 0x28 { add(index, close, .function) }
                index = close
            } else {
                index += 1
            }
        }
    }

    // MARK: JavaScript

    private static let scriptKeywords: Set<String> = [
        "async", "await", "break", "case", "catch", "class", "const", "continue", "debugger", "default", "delete", "do", "else",
        "export", "extends", "finally", "for", "from", "function", "if", "import", "in", "instanceof", "let", "new", "of", "return",
        "static", "super", "switch", "this", "throw", "try", "typeof", "var", "void", "while", "with", "yield",
    ]
    private static let scriptConstants: Set<String> = ["true", "false", "null", "undefined", "NaN", "Infinity"]
    private static let scriptBuiltins: Set<String> = [
        "Array", "Boolean", "Date", "Error", "JSON", "Map", "Math", "Number", "Object", "Promise", "RegExp", "Set", "String",
        "Symbol", "console", "document", "fetch", "localStorage", "navigator", "window",
    ]

    private mutating func javaScript(_ start: Int, _ end: Int) {
        var index = start
        /// The last unit that is no space: it tells a division from a regular expression.
        var previous: UInt16 = 0
        var previousWord = ""
        while index < end {
            let unit = units[index]
            if Self.isSpace(unit) { index += 1; continue }
            var word = ""
            let begin = index
            if matches("//", at: index, end) {
                index = endOfLine(index, end)
                add(begin, index, .comment)
                continue
            } else if matches("/*", at: index, end) {
                index = cssComment(index, end)
                continue
            } else if unit == 0x22 || unit == 0x27 {
                index = endOfString(index, end)
                add(begin, index, .string)
            } else if unit == 0x60 {
                index = endOfTemplate(index, end)
                add(begin, index, .string)
            } else if unit == 0x2F, previousWord == "return" || previous == 0 || "(,=:[!&|?{};+>".utf16.contains(previous),
                      let close = endOfExpression(index, end) {
                index = close
                add(begin, index, .string)
            } else if Self.isDigit(unit) {
                index = endOfNumber(index, end)
                add(begin, index, .number)
            } else if Self.isWord(unit) {
                while index < end, Self.isWord(units[index]) { index += 1 }
                word = text(begin, index)
                let isCall = at(skipSpaces(index, end), end) == 0x28
                if previous == 0x2E {
                    if isCall { add(begin, index, .function) }
                } else if Self.scriptKeywords.contains(word) {
                    add(begin, index, .keyword)
                } else if Self.scriptConstants.contains(word) {
                    add(begin, index, .constant)
                } else if Self.scriptBuiltins.contains(word) {
                    add(begin, index, .builtin)
                } else if previousWord == "class" || previousWord == "new" || previousWord == "extends" {
                    add(begin, index, .type)
                } else if isCall {
                    add(begin, index, .function)
                }
            } else {
                index += 1
            }
            previous = units[min(index, end) - 1]
            previousWord = word
        }
    }

    /// The end of a template string; what stands in `${…}` may hold strings and templates of its own.
    private func endOfTemplate(_ position: Int, _ end: Int) -> Int {
        var scan = position + 1
        while scan < end {
            let unit = units[scan]
            if unit == 0x5C { scan += 2; continue }
            if unit == 0x60 { return scan + 1 }
            if unit == 0x24, at(scan + 1, end) == 0x7B {
                scan += 2
                var depth = 1
                while scan < end, depth > 0 {
                    let inner = units[scan]
                    if inner == 0x60 { scan = endOfTemplate(scan, end); continue }
                    if inner == 0x22 || inner == 0x27 { scan = endOfString(scan, end); continue }
                    if inner == 0x7B { depth += 1 }
                    if inner == 0x7D { depth -= 1 }
                    scan += 1
                }
                continue
            }
            scan += 1
        }
        return end
    }

    /// The end of `/…/flags`, or nil when the line ends first: then the slash divides.
    private func endOfExpression(_ position: Int, _ end: Int) -> Int? {
        var scan = position + 1
        var inClass = false
        while scan < end, units[scan] != 0x0A {
            let unit = units[scan]
            if unit == 0x5C { scan += 2; continue }
            if unit == 0x5B { inClass = true }
            if unit == 0x5D { inClass = false }
            if unit == 0x2F, !inClass {
                scan += 1
                while scan < end, Self.isLetter(units[scan]) { scan += 1 }
                return scan
            }
            scan += 1
        }
        return nil
    }

    // MARK: Markdown

    mutating func markdown() {
        let end = units.count
        var index = 0
        while index < end {
            let lineEnd = endOfLine(index, end)
            let next = min(lineEnd + 1, end)
            var first = index
            while first < lineEnd, units[first] == 0x20 || units[first] == 0x09 { first += 1 }
            let unit = at(first, lineEnd)

            if unit == 0x60 || unit == 0x7E, let fence = MarkdownParser.fenceOpening(text(first, lineEnd).trimmingCharacters(in: .whitespaces)) {
                index = fencedCode(fence, from: first, lineEnd, end)
                continue
            }
            if matches("<!--", at: first, end) {
                let close = find("-->", from: first + 4, end).map { $0 + 3 } ?? end
                add(first, close, .comment)
                index = close
                continue
            }
            if unit == 0x23 {                                                   // # Heading
                var scan = first
                while scan < lineEnd, units[scan] == 0x23 { scan += 1 }
                if scan - first <= 6, scan == lineEnd || units[scan] == 0x20 {
                    add(first, lineEnd, .constant)
                    index = next
                    continue
                }
            }
            if isRule(first, lineEnd) {
                add(first, lineEnd, .comment)
                index = next
                continue
            }
            while at(first, lineEnd) == 0x3E {                                  // > quote
                add(first, first + 1, .type)
                first += 1
                while first < lineEnd, units[first] == 0x20 { first += 1 }
            }
            var marker = first                                                  // - item, 1. item
            if [0x2D, 0x2A, 0x2B].contains(at(first, lineEnd)) {
                marker += 1
            } else {
                while marker < lineEnd, Self.isDigit(units[marker]) { marker += 1 }
                if marker > first, [0x2E, 0x29].contains(at(marker, lineEnd)) { marker += 1 } else { marker = first }
            }
            if marker > first, marker == lineEnd || units[marker] == 0x20 {
                add(first, marker, .keyword)
                first = marker
                let box = skipSpaces(first, lineEnd)                            // [ ] task
                if at(box, lineEnd) == 0x5B, [0x20, 0x78, 0x58].contains(at(box + 1, lineEnd)), at(box + 2, lineEnd) == 0x5D, at(box + 3, lineEnd) == 0x20 {
                    add(box, box + 3, .number)
                    first = box + 3
                }
            }
            inline(first, lineEnd)
            index = next
        }
    }

    /// `---`, `===` under a heading, `***` and the line under a table's header.
    private func isRule(_ start: Int, _ end: Int) -> Bool {
        var marks = 0
        for position in start..<max(start, end) {
            let unit = units[position]
            if [0x2D, 0x2A, 0x3D, 0x5F].contains(unit) { marks += 1 } else if ![0x20, 0x7C, 0x3A, 0x0D].contains(unit) { return false }
        }
        return marks >= 3
    }

    private mutating func fencedCode(_ fence: String, from start: Int, _ lineEnd: Int, _ end: Int) -> Int {
        add(start, lineEnd, .decorator)
        let name = text(start, lineEnd).trimmingCharacters(in: .whitespaces).dropFirst(fence.count).trimmingCharacters(in: .whitespaces)
        let codeStart = min(lineEnd + 1, end)
        var line = codeStart
        while line < end {
            let close = endOfLine(line, end)
            if MarkdownParser.closesFence(text(line, close).trimmingCharacters(in: .whitespaces), fence) {
                code(name, codeStart, line)
                add(line, close, .decorator)
                return min(close + 1, end)
            }
            line = close + 1
        }
        code(name, codeStart, end)
        return end
    }

    private mutating func code(_ name: String, _ start: Int, _ end: Int) {
        guard end > start, let language = CodeLanguage(fence: name) else { return }
        for token in CodeHighlighter.tokens(in: text(start, end), language: language) {
            add(start + token.range.location, start + NSMaxRange(token.range), token.kind)
        }
    }

    /// Code, emphasis, links and tags within one line.
    private mutating func inline(_ start: Int, _ end: Int) {
        var index = start
        while index < end {
            let unit = units[index]
            switch unit {
            case 0x5C:
                index += 2
            case 0x60:                                                          // `code`
                let length = run(of: unit, at: index, end)
                var scan = index + length
                while scan < end, run(of: unit, at: scan, end) != length { scan += max(1, run(of: unit, at: scan, end)) }
                if scan < end { add(index, scan + length, .string); index = scan + length } else { index += length }
            case 0x2A, 0x5F, 0x7E:                                              // **bold**, _italic_, ~~gone~~
                let length = run(of: unit, at: index, end)
                let opens = index + length < end && !Self.isSpace(units[index + length])
                    && (unit != 0x5F || index == start || !Self.isWord(units[index - 1]))
                var scan = index + length
                while opens, scan < end, run(of: unit, at: scan, end) != length || Self.isSpace(units[scan - 1]) { scan += max(1, run(of: unit, at: scan, end)) }
                if opens, scan < end, length <= 3, unit != 0x7E || length == 2 {
                    add(index, scan + length, .builtin)
                    index = scan + length
                } else {
                    index += length
                }
            case 0x5B:                                                          // [text](address)
                var scan = index + 1
                while scan < end, units[scan] != 0x5D { scan += 1 }
                if at(scan, end) == 0x5D, at(scan + 1, end) == 0x28, let close = find(")", from: scan + 2, end) {
                    add(index, scan + 1, .function)
                    add(scan + 1, close + 1, .string)
                    index = close + 1
                } else {
                    index += 1
                }
            case 0x3C:                                                          // <b>, <https://…>
                guard let close = find(">", from: index, end), Self.isLetter(at(index + 1, end)) || at(index + 1, end) == 0x2F else { index += 1; continue }
                if find("://", from: index, close) != nil, find(" ", from: index, close) == nil {
                    add(index, close + 1, .string)
                    index = close + 1
                } else {
                    index = max(index + 1, tag(index, close + 1))
                }
            default:
                index += 1
            }
        }
    }

    private func run(of unit: UInt16, at position: Int, _ end: Int) -> Int {
        var scan = position
        while scan < end, units[scan] == unit { scan += 1 }
        return scan - position
    }
}
