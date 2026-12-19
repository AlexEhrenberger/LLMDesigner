import Foundation

/// Tidies Markdown as Prettier and mdformat do, as far as the text stays the same: nested lists are indented to the text
/// of the item above, tables get even columns, headings and code stand between blank lines, and Python and HTML in code
/// blocks are formatted for their language. Markers, emphasis and line breaks stay as written.
enum MarkdownFormatter {
    static func format(_ code: String) -> String {
        var writer = Writer(lines: code.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n"))
        let result = writer.format()
        return essence(of: result) == essence(of: code) ? result : code
    }

    /// The text without white space; the dashes of a table's line count once, as many as there are.
    private static func essence(of text: String) -> [UInt8] {
        var result: [UInt8] = []
        for byte in CodeFormatter.withoutSpace(text) where byte != 0x2D || result.last != 0x2D { result.append(byte) }
        return result
    }

    private struct Writer {
        let lines: [String]
        private var index = 0
        private var output: [String] = []

        /// An open list item: where its marker and its text stood, and where they stand now.
        private struct Item {
            let marker: Int
            let text: Int
            let newMarker: Int
            let newText: Int
        }
        private var items: [Item] = []
        private var previous = Kind.blank

        private enum Kind { case blank, text, heading, code, item, table, other }

        init(lines: [String]) { self.lines = lines }

        mutating func format() -> String {
            frontMatter()
            while index < lines.count { block() }
            while output.last?.isEmpty == true { output.removeLast() }
            return output.joined(separator: "\n")
        }

        // MARK: Writing

        private mutating func put(_ line: String, _ kind: Kind) {
            output.append(line)
            previous = kind
        }

        private mutating func blank() {
            if let last = output.last, !last.isEmpty {
                // Two spaces before the end of a paragraph break nothing.
                if previous == .text || previous == .item, last.hasSuffix("  ") { output[output.count - 1] = last.trimmingCharacters(in: .whitespaces).isEmpty ? last : String(last.dropLast(2)) }
                output.append("")
            }
            previous = .blank
        }

        /// Without the spaces at the end, but two of them before another line are a line break.
        private func trimmedEnd(_ line: Substring, next: String?) -> String {
            let spaces = line.reversed().prefix { $0 == " " || $0 == "\t" }
            let text = String(line.dropLast(spaces.count))
            let breaks = spaces.count >= 2 && !spaces.contains("\t") && !text.isEmpty && next?.trimmingCharacters(in: .whitespaces).isEmpty == false
            return breaks ? text + "  " : text
        }

        // MARK: Reading

        /// The column the text begins in; a tab goes to the next multiple of four.
        private func width(_ line: String) -> Int {
            var width = 0
            for character in line {
                if character == " " { width += 1 } else if character == "\t" { width += 4 - width % 4 } else { break }
            }
            return width
        }

        private func text(_ line: String) -> Substring { line.drop { $0 == " " || $0 == "\t" } }

        /// The length of the marker in front of a list item (`-`, `*`, `+`, `1.`, `1)`), without the spaces behind it.
        private func marker(_ text: Substring) -> Int? {
            guard let first = text.first else { return nil }
            var length = 1
            if !"-*+".contains(first) {
                let digits = text.prefix { $0.isASCII && $0.isNumber }.count
                guard (1...9).contains(digits), let dot = text.dropFirst(digits).first, dot == "." || dot == ")" else { return nil }
                length = digits + 1
            }
            let rest = text.dropFirst(length)
            return rest.isEmpty || rest.first == " " || rest.first == "\t" ? length : nil
        }

        private func isRule(_ text: Substring) -> Bool {
            let marks = text.filter { $0 != " " }
            return marks.count >= 3 && "-*_".contains(marks.first ?? " ") && marks.allSatisfy { $0 == marks.first }
        }

        private func isHeading(_ text: Substring) -> Bool {
            let level = text.prefix { $0 == "#" }.count
            return (1...6).contains(level) && (text.count == level || text.dropFirst(level).first == " ")
        }

        /// The cells of a table's line, or nil when it is none.
        private func cells(_ line: String) -> [String]? {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.contains("|") else { return nil }
            var cells = [""]
            var escaped = false
            for character in text {
                if character == "|", !escaped { cells.append("") } else { cells[cells.count - 1].append(character) }
                escaped = character == "\\" && !escaped
            }
            if text.hasPrefix("|") { cells.removeFirst() }
            if cells.count > 1, cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true, text.hasSuffix("|") { cells.removeLast() }
            return cells.map { $0.trimmingCharacters(in: .whitespaces) }
        }

        private func isDelimiter(_ cells: [String]) -> Bool {
            cells.allSatisfy { cell in
                let dashes = cell.drop { $0 == ":" }.prefix { $0 == "-" }
                let rest = cell.drop { $0 == ":" }.dropFirst(dashes.count)
                return !dashes.isEmpty && cell.prefix { $0 == ":" }.count <= 1 && (rest.isEmpty || rest == ":")
            }
        }

        // MARK: Blocks

        /// The `---` block at the very beginning is YAML.
        private mutating func frontMatter() {
            guard lines.first == "---", let end = lines.dropFirst().firstIndex(where: { $0 == "---" || $0 == "..." }),
                  lines[1..<end].contains(where: { $0.contains(":") }) else { return }
            output = Array(lines[...end])
            index = end + 1
            previous = .other
        }

        private mutating func block() {
            let line = lines[index]
            let text = text(line)
            guard !text.isEmpty else {
                blank()
                index += 1
                return
            }
            let width = width(line)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let marker = isRule(text) ? nil : marker(text)

            // Which items the line still belongs to. A nested item may be indented less than the rules ask for, as many
            // people (and models) write it: two spaces under `1.` are enough.
            var tableHead: (header: [String], delimiter: [String])?
            if marker == nil, index + 1 < lines.count, let header = cells(line), let delimiter = cells(lines[index + 1]),
               header.count == delimiter.count, isDelimiter(delimiter) { tableHead = (header, delimiter) }
            let wasInList = !items.isEmpty
            let isPlain = marker == nil && tableHead == nil && !isRule(text) && !isHeading(text) && text.first != ">" && MarkdownParser.fenceOpening(trimmed) == nil
            let isLazy = isPlain && (previous == .item || previous == .text) && !items.isEmpty
            if !isLazy {
                while let item = items.last, marker != nil ? width <= item.marker + (width < item.text ? 1 : 0) : width < min(item.text, item.marker + 2) { items.removeLast() }
            }
            let shift = items.last.map { $0.newText - $0.text } ?? 0
            let base = items.last?.newText ?? 0

            if let fence = MarkdownParser.fenceOpening(trimmed) {
                fencedCode(fence, trimmed, width: width, margin: items.isEmpty ? min(width, 3) : max(base, width + shift))
            } else if items.isEmpty, width >= 4, previous == .blank || previous == .code {
                // Code by indentation: the spaces are part of it.
                put(line, .code)
                index += 1
            } else if trimmed.hasPrefix("$$") {
                verbatim(until: { $0.contains("$$") }, isDone: trimmed.dropFirst(2).contains("$$"))
            } else if trimmed.hasPrefix("<"), items.isEmpty, trimmed.dropFirst().first.map({ $0.isLetter || $0 == "/" || $0 == "!" }) == true, !trimmed.hasPrefix("<http") {
                html(trimmed)
            } else if isHeading(text) {
                if !output.isEmpty { blank() }
                let level = text.prefix { $0 == "#" }
                let title = text.dropFirst(level.count).trimmingCharacters(in: .whitespaces)
                put(String(repeating: " ", count: base) + level + (title.isEmpty ? "" : " " + title), .heading)
                index += 1
                if index < lines.count { blank() }
            } else if let marker {
                item(text, marker: marker, width: width, startsList: !wasInList)
            } else if items.isEmpty, let tableHead {
                table(tableHead.header, tableHead.delimiter)
            } else {
                let next = index + 1 < lines.count ? lines[index + 1] : nil
                let margin = items.isEmpty ? min(width, 3) == width ? 0 : width : isLazy && width < (items.last?.text ?? 0) ? base : max(base, width + shift)
                put(String(repeating: " ", count: margin) + trimmedEnd(text, next: next), .text)
                index += 1
            }
        }

        private mutating func item(_ text: Substring, marker: Int, width: Int, startsList: Bool) {
            let rest = text.dropFirst(marker)
            let gap = rest.prefix { $0 == " " }.count
            // More than four spaces behind the marker begin code by indentation; a tab is left alone.
            let keeps = gap > 4 || rest.first == "\t"
            let newMarker = items.last?.newText ?? 0
            let oldText = width + marker + (keeps || rest.isEmpty ? 1 : gap)
            // A list stands apart from the paragraph above; a number other than 1 would go on as its text.
            if startsList, previous == .text, "-*+".contains(text.first ?? " ") || text.hasPrefix("1") && marker == 2 { blank() }
            items.append(Item(marker: width, text: oldText, newMarker: newMarker, newText: newMarker + marker + 1))
            let next = index + 1 < lines.count ? lines[index + 1] : nil
            let content = keeps ? trimmedEnd(rest, next: next) : trimmedEnd(rest.dropFirst(gap), next: next)
            put(String(repeating: " ", count: newMarker) + text.prefix(marker) + (content.isEmpty || keeps ? "" : " ") + content, .item)
            index += 1
        }

        private mutating func fencedCode(_ fence: String, _ opening: String, width: Int, margin: Int) {
            if !output.isEmpty, items.isEmpty { blank() }
            let indent = String(repeating: " ", count: margin)
            put(indent + opening, .code)
            index += 1
            var code: [String] = []
            var closing: String?
            while index < lines.count {
                let line = lines[index]
                index += 1
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if MarkdownParser.closesFence(trimmed, fence) { closing = trimmed; break }
                // The fence's own indentation isn't part of the code.
                var rest = Substring(line)
                var left = width
                while left > 0, rest.first == " " { rest = rest.dropFirst(); left -= 1 }
                code.append(String(rest))
            }
            var text = code.joined(separator: "\n")
            if closing != nil, let language = CodeLanguage(fence: opening.dropFirst(fence.count).trimmingCharacters(in: .whitespaces)), language != .markdown {
                text = CodeFormatter.readable(text, language: language)
            }
            if !code.isEmpty { output += text.components(separatedBy: "\n").map { $0.isEmpty ? "" : indent + $0 } }
            if let closing {
                put(indent + closing, .code)
                if items.isEmpty, index < lines.count { blank() }
            }
        }

        /// Lines that are kept as they are, up to the one that ends the block.
        private mutating func verbatim(until isEnd: (String) -> Bool, isDone: Bool) {
            put(lines[index], .other)
            index += 1
            guard !isDone else { return }
            while index < lines.count {
                put(lines[index], .other)
                index += 1
                if isEnd(lines[index - 1]) { return }
            }
        }

        /// HTML goes on up to a blank line; a comment, `pre`, `script` and `style` up to their end.
        private mutating func html(_ first: String) {
            let ends = [("<!--", "-->"), ("<pre", "</pre>"), ("<script", "</script>"), ("<style", "</style>")]
            if let (open, end) = ends.first(where: { first.lowercased().hasPrefix($0.0) }) {
                return verbatim(until: { $0.lowercased().contains(end) }, isDone: first.dropFirst(open.count).lowercased().contains(end))
            }
            while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                put(lines[index], .other)
                index += 1
            }
        }

        private mutating func table(_ header: [String], _ delimiter: [String]) {
            if previous == .text || previous == .item { blank() }
            var rows = [header, delimiter]
            index += 2
            while index < lines.count, let row = cells(lines[index]) {
                rows.append(row)
                index += 1
            }
            // A pipe that was left out at the edge stays out: only the space between the cells changes.
            let source = lines[(index - rows.count)..<index].map { $0.trimmingCharacters(in: .whitespaces) }
            var widths = delimiter.map { _ in 3 }
            for (number, row) in rows.enumerated() where number != 1 {
                for (column, cell) in row.enumerated() where column < widths.count { widths[column] = max(widths[column], cell.count) }
            }
            // Even columns help only as long as a line fits on the screen.
            let isWide = widths.reduce(0, +) + 3 * widths.count > 120
            for (number, row) in rows.enumerated() {
                let cells = row.enumerated().map { column, cell -> String in
                    guard !isWide, column < widths.count else { return cell }
                    let missing = widths[column] - cell.count
                    guard missing > 0 else { return cell }
                    if number == 1 {
                        let dashes = cell.filter { $0 == "-" }.count
                        return cell.replacingOccurrences(of: String(repeating: "-", count: dashes), with: String(repeating: "-", count: dashes + missing))
                    }
                    if delimiter[column].hasSuffix(":") {
                        let left = delimiter[column].hasPrefix(":") ? missing / 2 : missing
                        return String(repeating: " ", count: left) + cell + String(repeating: " ", count: missing - left)
                    }
                    return cell + String(repeating: " ", count: missing)
                }
                var line = cells.joined(separator: " | ")
                if source[number].hasPrefix("|") { line = "| " + line }
                if source[number].hasSuffix("|") { line += " |" }
                while line.last == " " { line.removeLast() }
                put(line, .table)
            }
        }
    }
}
