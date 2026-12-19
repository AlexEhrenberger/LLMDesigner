import Foundation

/// Lays out CSS: one selector and one declaration per line, two spaces per level, rules apart from each other as they
/// were written. Line breaks inside a value stay. Only white space changes, otherwise the code comes back untouched.
enum CSSFormatter {
    static func format(_ code: String) -> String {
        guard !hasPlaceholders(code) else { return code }
        let result = lines(code, level: 0).joined(separator: "\n")
        guard CodeFormatter.withoutSpace(result) == CodeFormatter.withoutSpace(code) else { return code }
        // The line break at the end of a file belongs to the file.
        return code.hasSuffix("\n") && !result.isEmpty ? result + "\n" : result
    }

    /// Placeholders of a template engine look like rules.
    static func hasPlaceholders(_ code: String) -> Bool { code.contains("{{") || code.contains("{%") }

    private static func indent(_ level: Int) -> String { String(repeating: "  ", count: level) }
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

    static func lines(_ raw: String, level: Int) -> [String] {
        let bytes = Array(raw.utf8)
        var lines: [String] = []
        var depth = 0
        var buffer = ""
        // Where the commas between selectors end in `buffer`; commas inside `:is(a, b)` don't count.
        var commas: [Int] = []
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
            let ends = commas
            buffer = ""
            commas = []
            spaces = false
            breaks = 0
            let isRule = suffix.hasSuffix("{")
            if isRule, !text.hasPrefix("@"), !ends.isEmpty {
                // Every selector of a list gets its line.
                let bytes = Array(text.utf8)
                var start = 0
                var parts: [String] = []
                for end in ends + [bytes.count] where end > start {
                    parts.append(String(decoding: bytes[start..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
                    start = end
                }
                text = parts.filter { !$0.isEmpty }.joined(separator: "\n")
            }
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
                // A rule without anything in it stays on its line.
                if lines.last?.hasSuffix("{") == true, lines.last?.hasPrefix(indent(level + depth)) == true { lines[lines.count - 1] += "}" }
                else { lines.append(indent(level + depth) + "}") }
                index += 1
            } else if byte == 0x3B, brackets == 0 {
                flush(";")
                index += 1
            } else {
                if byte == 0x28 { brackets += 1 }
                if byte == 0x29 { brackets = max(0, brackets - 1) }
                var end = index + 1
                if byte != 0x2C {
                    while end < bytes.count, !isSpace(bytes[end]), ![0x22, 0x27, 0x7B, 0x7D, 0x3B, 0x2F, 0x28, 0x29, 0x2C].contains(bytes[end]) { end += 1 }
                }
                put(string(index, end))
                if byte == 0x2C, brackets == 0 { commas.append(buffer.utf8.count) }
                index = end
            }
        }
        flush("")
        return lines
    }
}
