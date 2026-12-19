import Foundation

/// Lays out HTML by its nesting, two spaces per level. The rules are those of the usual formatters (Prettier,
/// js-beautify): elements that make blocks stand on lines of their own, elements that flow with the text stay in it,
/// because white space around them shows in the browser; `pre` and `textarea` are left as they are. CSS gets one
/// declaration per line, JavaScript moves as a whole. Only white space changes, otherwise the code comes back untouched.
enum HTMLFormatter {
    static func format(_ code: String) -> String {
        var parser = Parser(bytes: Array(code.utf8))
        let lines = printed(parser.parse(), level: 0)
        let result = lines.joined(separator: "\n")
        return CodeFormatter.withoutSpace(result) == CodeFormatter.withoutSpace(code) ? result : code
    }

    private static let unit = "  "
    /// Text breaks at a space when its line gets longer.
    private static let lineLength = 100

    private static func indent(_ level: Int) -> String { String(repeating: unit, count: level) }

    // MARK: Elements

    private final class Node {
        enum Kind {
            case text, comment, element
            /// `<!DOCTYPE …>`, `<?xml …?>` and end tags without a start.
            case directive
        }
        let kind: Kind
        /// The text, the comment, the directive or the start tag, as written.
        let source: String
        let name: String
        var children: [Node] = []
        /// The content of `script`, `style`, `pre` and `textarea`.
        var raw: String?
        var end: String?
        /// Whether the element stands on lines of its own; settled when the tree is complete.
        var isBlock = false

        init(_ kind: Kind, _ source: String, name: String = "") {
            self.kind = kind
            self.source = source
            self.name = name
        }
    }

    // MARK: Reading

    /// Reads tags as browsers forgive them: missing and surplus end tags stay what they are.
    private struct Parser {
        let bytes: [UInt8]
        private var index = 0
        private let root = Node(.element, "")
        private var stack: [Node] = []

        init(bytes: [UInt8]) { self.bytes = bytes }

        /// What a start tag ends without an end tag, and the element that keeps it from looking further up.
        private static let implied: [String: (ends: Set<String>, within: Set<String>)] = [
            "li": (["li"], ["ul", "ol", "menu"]),
            "dt": (["dt", "dd"], ["dl"]), "dd": (["dt", "dd"], ["dl"]),
            "td": (["td", "th"], ["tr", "table"]), "th": (["td", "th"], ["tr", "table"]),
            "tr": (["tr"], ["table"]),
            "tbody": (["thead", "tbody", "tfoot"], ["table"]), "tfoot": (["thead", "tbody", "tfoot"], ["table"]),
            "option": (["option"], ["select", "datalist"]), "optgroup": (["optgroup", "option"], ["select"]),
        ]

        mutating func parse() -> [Node] {
            stack = [root]
            var textStart = 0
            while index < bytes.count {
                guard bytes[index] == 0x3C, let node = markup() else { index += 1; continue }
                let end = index
                addText(textStart, node.start)
                index = end
                textStart = end
                take(node.value)
            }
            addText(textStart, bytes.count)
            HTMLFormatter.settle(root)
            return root.children
        }

        private func string(_ start: Int, _ end: Int) -> String { String(decoding: bytes[start..<end], as: UTF8.self) }

        private func addText(_ start: Int, _ end: Int) {
            if end > start { stack[stack.count - 1].children.append(Node(.text, string(start, end))) }
        }

        private enum Markup {
            case single(Node)
            case open(Node, isEmpty: Bool)
            case close(name: String, source: String)
        }

        private func find(_ word: String, from position: Int) -> Int? {
            let word = Array(word.utf8)
            var scan = position
            while scan + word.count <= bytes.count {
                if (0..<word.count).allSatisfy({ bytes[scan + $0] == word[$0] || ((0x61...0x7A).contains(word[$0]) && bytes[scan + $0] | 0x20 == word[$0]) }) { return scan }
                scan += 1
            }
            return nil
        }

        private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte | 0x20) }

        /// The tag, comment or directive at `index`, which moves behind it; nil when the `<` is only a character.
        private mutating func markup() -> (start: Int, value: Markup)? {
            let start = index
            guard start + 1 < bytes.count else { return nil }
            let next = bytes[start + 1]
            if next == 0x21 || next == 0x3F {
                let isComment = bytes[start...].starts(with: "<!--".utf8)
                let closing = isComment ? "-->" : bytes[start...].starts(with: "<![CDATA[".utf8) ? "]]>" : ">"
                guard let end = find(closing, from: start + (isComment ? 4 : 2)) else { return nil }
                index = end + closing.utf8.count
                return (start, .single(Node(isComment ? .comment : .directive, string(start, index))))
            }
            let closes = next == 0x2F
            let nameStart = start + (closes ? 2 : 1)
            guard nameStart < bytes.count, Self.isLetter(bytes[nameStart]), let end = endOfTag(nameStart) else { return nil }
            var nameEnd = nameStart
            while nameEnd < end, !HTMLFormatter.isSpace(bytes[nameEnd]), bytes[nameEnd] != 0x3E, bytes[nameEnd] != 0x2F { nameEnd += 1 }
            let name = string(nameStart, nameEnd).lowercased()
            index = end
            if closes { return (start, .close(name: name, source: string(start, end))) }
            let node = Node(.element, string(start, end), name: name)
            let isEmpty = HTMLTags.void.contains(name) || bytes[end - 2] == 0x2F
            if HTMLTags.raw.contains(name), !isEmpty {
                let close = find("</" + name, from: end)
                node.raw = string(end, close ?? bytes.count)
                index = bytes.count
                if let close {
                    index = endOfTag(close) ?? bytes.count
                    node.end = string(close, index)
                }
                return (start, .single(node))
            }
            return (start, .open(node, isEmpty: isEmpty))
        }

        /// Behind the `>` of the tag; one inside a quoted value doesn't count.
        private func endOfTag(_ position: Int) -> Int? {
            var scan = position
            var afterEquals = false
            while scan < bytes.count {
                let byte = bytes[scan]
                if byte == 0x3E { return scan + 1 }
                if afterEquals, byte == 0x22 || byte == 0x27 {
                    scan += 1
                    while scan < bytes.count, bytes[scan] != byte { scan += 1 }
                }
                if !HTMLFormatter.isSpace(byte) { afterEquals = byte == 0x3D }
                scan += 1
            }
            return nil
        }

        private mutating func take(_ markup: Markup) {
            switch markup {
            case .single(let node):
                stack[stack.count - 1].children.append(node)
            case .open(let node, let isEmpty):
                if let rule = Self.implied[node.name] {
                    var scan = stack.count - 1
                    var found: Int?
                    while scan > 0, !rule.within.contains(stack[scan].name) {
                        if rule.ends.contains(stack[scan].name) { found = scan }
                        scan -= 1
                    }
                    if let found { stack.removeSubrange(found...) }
                }
                if stack.count > 1, stack[stack.count - 1].name == "p", HTMLTags.block.contains(node.name) { stack.removeLast() }
                stack[stack.count - 1].children.append(node)
                if !isEmpty { stack.append(node) }
            case .close(let name, let source):
                if let open = stack.lastIndex(where: { $0.name == name }), open > 0 {
                    stack[open].end = source
                    stack.removeSubrange(open...)
                } else {
                    stack[stack.count - 1].children.append(Node(.directive, source, name: name))
                }
            }
        }
    }

    fileprivate static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

    /// Decides which elements stand on lines of their own: the block elements, and those of the text that hold blocks
    /// (`<a><div>…`, `<select><option>…`), unless text touches them, which would get a gap.
    private static func settle(_ node: Node) {
        node.children.forEach(settle)
        for child in node.children {
            switch child.kind {
            case .text, .comment: child.isBlock = false
            case .directive: child.isBlock = child.name.isEmpty || HTMLTags.block.contains(child.name)
            case .element: child.isBlock = HTMLTags.block.contains(child.name) || child.children.contains(where: \.isBlock)
            }
        }
        for (index, child) in node.children.enumerated() where child.isBlock && child.kind == .element && !HTMLTags.block.contains(child.name) {
            let before = index > 0 ? node.children[index - 1] : nil
            let after = index + 1 < node.children.count ? node.children[index + 1] : nil
            if touches(before, atEnd: true) || touches(after, atEnd: false) { child.isBlock = false }
        }
    }

    private static func touches(_ neighbour: Node?, atEnd: Bool) -> Bool {
        guard let neighbour else { return false }
        if neighbour.kind == .text { return (atEnd ? neighbour.source.utf8.last : neighbour.source.utf8.first).map { !isSpace($0) } ?? false }
        return neighbour.kind == .element && !neighbour.isBlock
    }

    // MARK: Writing

    private static func printed(_ nodes: [Node], level: Int) -> [String] {
        var lines: [String] = []
        var run: [Node] = []
        var wantsBlank = false

        func flush() {
            guard !run.isEmpty else { return }
            let text = words(of: run)
            run = []
            if text.leading == .blank, !lines.isEmpty { wantsBlank = true }
            if !text.words.isEmpty {
                if wantsBlank, !lines.isEmpty { lines.append("") }
                lines += laidOut(text.words, level: level)
                wantsBlank = text.trailing == .blank
            }
        }

        for node in nodes {
            guard node.isBlock else { run.append(node); continue }
            flush()
            if wantsBlank, !lines.isEmpty { lines.append("") }
            wantsBlank = false
            lines += printed(node, level: level)
        }
        flush()
        return lines
    }

    private static func printed(_ node: Node, level: Int) -> [String] {
        let margin = indent(level)
        guard node.kind == .element else { return [margin + node.source] }
        let open = startTag(node.source, level: level)
        let end = node.end ?? ""

        if let raw = node.raw {
            let content = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if node.name == "pre" || node.name == "textarea" { return [margin + open + raw + end] }
            if content.isEmpty { return [margin + open + end] }
            if node.name == "script", !content.contains("\n"), content.count <= lineLength { return [margin + open + content + end] }
            let body = node.name == "style" ? css(raw, level: level + 1) : script(raw, level: level + 1)
            return [margin + open] + body + (end.isEmpty ? [] : [margin + end])
        }

        if !node.children.contains(where: \.isBlock) {
            let text = words(of: node.children)
            if text.words.isEmpty { return [margin + open + end] }
            // Short text stays between its tags, unless it was written on lines of its own.
            if text.leading < .newline, text.trailing < .newline, !open.contains("\n") {
                let lines = laidOut(text.words, level: 0)
                if lines.count == 1, open.count + lines[0].count + end.count <= lineLength + 20 { return [margin + open + lines[0] + end] }
            }
        }
        let content = printed(node.children, level: level + 1)
        return [margin + open] + content + (end.isEmpty ? [] : [margin + end])
    }

    /// A start tag written over several lines goes on one when it fits, else every attribute gets its own.
    private static func startTag(_ source: String, level: Int?) -> String {
        guard source.utf8.contains(0x0A) else { return source }
        var parts: [String] = []
        var current: [UInt8] = []
        var quote: UInt8?
        for byte in source.utf8 {
            if let open = quote {
                current.append(byte)
                if byte == open { quote = nil }
            } else if isSpace(byte) {
                if !current.isEmpty { parts.append(String(decoding: current, as: UTF8.self)); current = [] }
            } else {
                if byte == 0x22 || byte == 0x27, current.last == 0x3D || current.isEmpty { quote = byte }
                current.append(byte)
            }
        }
        if !current.isEmpty { parts.append(String(decoding: current, as: UTF8.self)) }
        // The closing bracket on a line of its own belongs to the last attribute.
        if parts.count > 1, parts.last == ">" { parts.removeLast(); parts[parts.count - 1] += ">" }
        let joined = parts.joined(separator: " ")
        guard let level, joined.count > lineLength else { return joined }
        return parts.joined(separator: "\n" + indent(level + 1))
    }

    // MARK: Text

    private enum Gap: Int, Comparable {
        case none, space, newline, blank
        static func < (a: Gap, b: Gap) -> Bool { a.rawValue < b.rawValue }
    }

    /// What can't be broken: a word with the tags that touch it.
    private struct Word {
        var text: String
        /// How many elements of the text are open where it begins.
        let depth: Int
        var gap: Gap
    }

    private static func words(of nodes: [Node]) -> (words: [Word], leading: Gap, trailing: Gap) {
        var words: [Word] = []
        var gap = Gap.none

        func put(_ text: String, _ depth: Int) {
            if gap == .none, !words.isEmpty { words[words.count - 1].text += text }
            else { words.append(Word(text: text, depth: depth, gap: gap)) }
            gap = .none
        }
        func add(_ node: Node, _ depth: Int) {
            switch node.kind {
            case .text:
                var word: [UInt8] = []
                var breaks = 0
                var spaces = false
                func endSpaces() {
                    if spaces { gap = max(gap, breaks > 1 ? .blank : breaks == 1 ? .newline : .space) }
                    spaces = false
                    breaks = 0
                }
                for byte in node.source.utf8 {
                    if isSpace(byte) {
                        if !word.isEmpty { put(String(decoding: word, as: UTF8.self), depth); word = [] }
                        spaces = true
                        if byte == 0x0A { breaks += 1 }
                    } else {
                        endSpaces()
                        word.append(byte)
                    }
                }
                if !word.isEmpty { put(String(decoding: word, as: UTF8.self), depth) }
                endSpaces()
            case .comment, .directive:
                put(node.source, depth)
            case .element:
                put(startTag(node.source, level: nil), depth)
                if let raw = node.raw {
                    put(raw + (node.end ?? ""), depth)
                } else {
                    node.children.forEach { add($0, depth + 1) }
                    if let end = node.end { put(end, depth) }
                }
                // Behind a line break a new line changes nothing.
                if node.name == "br" { gap = .newline }
            }
        }
        nodes.forEach { add($0, 0) }
        return (words, words.first?.gap ?? gap, gap)
    }

    /// Lines of text: the breaks that were written stay, and long lines break at a space.
    private static func laidOut(_ words: [Word], level: Int) -> [String] {
        var lines: [String] = []
        var current = ""
        var length = 0
        var margin = ""
        for word in words {
            let count = word.text.count
            if current.isEmpty || word.gap >= .newline || length + 1 + count > lineLength {
                if !current.isEmpty { lines.append(margin + current) }
                if word.gap == .blank, !lines.isEmpty { lines.append("") }
                margin = indent(level + word.depth)
                current = word.text
                length = count
            } else {
                current += " " + word.text
                length += 1 + count
            }
        }
        if !current.isEmpty { lines.append(margin + current) }
        return lines
    }

    // MARK: JavaScript

    /// JavaScript moves to its level and keeps its own indentation; code without any is indented by its brackets.
    /// Lines inside a template string are text and stay.
    private static func script(_ raw: String, level: Int) -> [String] {
        // The scanner colours JavaScript only inside its element; the opening tag is taken off again.
        let opening = "<script>"
        let offset = opening.utf16.count
        let units = Array(raw.utf16)
        var quiet = [Bool](repeating: false, count: units.count + 1)
        var inTemplate = quiet
        for token in CodeHighlighter.tokens(in: opening + raw, language: .html) where token.range.location >= offset && (token.kind == .string || token.kind == .comment) {
            let start = token.range.location - offset
            for position in start..<min(start + token.range.length, units.count) {
                quiet[position] = true
                if token.kind == .string, position > start { inTemplate[position] = true }
            }
        }

        struct Line { var text: String; var width: Int; var isText: Bool; var depth: Int }
        var lines: [Line] = []
        var start = 0
        var depth = 0
        for source in raw.components(separatedBy: "\n") {
            let end = start + source.utf16.count
            let leading = source.prefix { $0 == " " || $0 == "\t" }
            let isText = inTemplate[start]
            var text = isText ? source : String(source.dropFirst(leading.count))
            // The end of the line belongs to a template string that goes on.
            if !inTemplate[end] { while let last = text.last, last == " " || last == "\t" || last == "\r" { text.removeLast() } }
            var closers = 0
            for byte in text.utf8 { if [0x29, 0x5D, 0x7D].contains(byte) { closers += 1 } else { break } }
            lines.append(Line(text: text, width: leading.reduce(0) { $0 + ($1 == "\t" ? unit.count : 1) }, isText: isText, depth: max(0, depth - closers)))
            for position in start..<end where !quiet[position] {
                if [0x28, 0x5B, 0x7B].contains(units[position]) { depth += 1 }
                if [0x29, 0x5D, 0x7D].contains(units[position]) { depth = max(0, depth - 1) }
            }
            start = end + 1
        }
        while let first = lines.first, first.text.isEmpty, !first.isText { lines.removeFirst() }
        while let last = lines.last, last.text.trimmingCharacters(in: .whitespaces).isEmpty, !last.isText { lines.removeLast() }

        let widths = lines.filter { !$0.isText && !$0.text.isEmpty }.map(\.width)
        let least = widths.min() ?? 0
        let isFlat = widths.allSatisfy { $0 == least }
        return lines.map { line in
            if line.isText || line.text.isEmpty { return line.text }
            return indent(level) + (isFlat ? indent(line.depth) : String(repeating: " ", count: line.width - least)) + line.text
        }
    }

    // MARK: CSS

    /// One selector and one declaration per line; line breaks inside a value stay.
    private static func css(_ raw: String, level: Int) -> [String] {
        // Placeholders of a template engine look like rules: such a sheet only moves.
        if raw.contains("{{") || raw.contains("{%") { return script(raw, level: level) }
        let bytes = Array(raw.utf8)
        var lines: [String] = []
        var depth = 0
        var buffer = ""
        var brackets = 0
        var breaks = 0
        var spaces = false
        var index = 0

        func string(_ start: Int, _ end: Int) -> String { String(decoding: bytes[start..<end], as: UTF8.self) }
        func beginStatement() {
            if breaks > 1, !lines.isEmpty, lines.last?.hasSuffix("{") == false { lines.append("") }
        }
        func put(_ text: String) {
            if buffer.isEmpty { beginStatement() } else if spaces { buffer += breaks > 0 ? "\n" : " " }
            spaces = false
            breaks = 0
            buffer += text
        }
        func flush(_ suffix: String) {
            var text = buffer
            buffer = ""
            spaces = false
            breaks = 0
            let isRule = suffix.hasSuffix("{")
            if !isRule, depth > 0, !text.hasPrefix("@"), let colon = text.firstIndex(of: ":") {
                let name = text[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
                let value = text[text.index(after: colon)...].drop { $0 == " " }
                text = name + (value.isEmpty || value.first == "\n" ? ":" : ": ") + value
            }
            guard !text.isEmpty || !suffix.isEmpty else { return }
            let parts = (text + (isRule && text.isEmpty ? "{" : suffix)).components(separatedBy: "\n")
            for (number, part) in parts.enumerated() {
                lines.append(indent(level + depth + (number > 0 && !isRule ? 1 : 0)) + part)
            }
        }

        while index < bytes.count {
            let byte = bytes[index]
            if isSpace(byte) {
                spaces = true
                if byte == 0x0A { breaks += 1 }
                index += 1
            } else if byte == 0x2F, index + 1 < bytes.count, bytes[index + 1] == 0x2A {
                var end = index + 2
                while end + 1 < bytes.count, !(bytes[end] == 0x2A && bytes[end + 1] == 0x2F) { end += 1 }
                end = min(end + 2, bytes.count)
                let comment = string(index, end)
                if !buffer.isEmpty {
                    put(comment)
                } else if breaks == 0, !lines.isEmpty {
                    lines[lines.count - 1] += " " + comment        // behind a declaration
                } else {
                    beginStatement()
                    lines.append(indent(level + depth) + comment)
                }
                if buffer.isEmpty { spaces = false; breaks = 0 }
                index = end
            } else if byte == 0x22 || byte == 0x27 {
                var end = index + 1
                while end < bytes.count, bytes[end] != byte { end += bytes[end] == 0x5C ? 2 : 1 }
                end = min(end + 1, bytes.count)
                put(string(index, end))
                index = end
            } else if byte == 0x7B {
                if buffer.isEmpty { beginStatement() }
                flush(" {")
                depth += 1
                brackets = 0
                index += 1
            } else if byte == 0x7D {
                flush("")
                depth = max(0, depth - 1)
                brackets = 0
                lines.append(indent(level + depth) + "}")
                index += 1
            } else if byte == 0x3B, brackets == 0 {
                flush(";")
                index += 1
            } else {
                if byte == 0x28 { brackets += 1 }
                if byte == 0x29 { brackets = max(0, brackets - 1) }
                var end = index + 1
                while end < bytes.count, !isSpace(bytes[end]), ![0x22, 0x27, 0x7B, 0x7D, 0x3B, 0x2F, 0x28, 0x29].contains(bytes[end]) { end += 1 }
                put(string(index, end))
                index = end
            }
        }
        flush("")
        return lines
    }
}
