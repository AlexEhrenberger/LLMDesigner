import Foundation

/// Lays out JavaScript: statements on lines of their own, two spaces per level, spaces around operators. It changes
/// white space only. JavaScript ends statements at line breaks, so a break that was written stays (but for the one
/// before `else`, `catch` and `finally`), and new ones come only where they can't end a statement. Code that can't be
/// read to its end (a string without its quote, a bracket too many) comes back untouched, and so does a result whose
/// tokens aren't exactly those of the source.
enum JavaScriptFormatter {
    static func format(_ code: String) -> String {
        guard let lines = lines(code) else { return code }
        let result = lines.map(\.text).joined(separator: "\n")
        return code.hasSuffix("\n") && !result.isEmpty ? result + "\n" : result
    }

    struct Line: Equatable {
        var text: String
        /// The line goes on inside a template string: its spaces are part of the text.
        var isText = false
    }

    static func lines(_ code: String) -> [Line]? {
        guard let tokens = Tokenizer.tokens(code), var printer = Printer(tokens: tokens) else { return nil }
        let lines = printer.lines()
        return isSame(tokens, as: lines) ? lines : nil
    }

    /// Whether the laid out code reads as the source did: the same tokens, and a break wherever one was.
    private static func isSame(_ tokens: [Token], as lines: [Line]) -> Bool {
        guard let after = Tokenizer.tokens(lines.map(\.text).joined(separator: "\n")), after.count == tokens.count else { return false }
        return zip(tokens, after).enumerated().allSatisfy { index, pair in
            let (before, after) = pair
            guard before.kind == after.kind else { return false }
            if before.kind == .comment {
                guard CodeFormatter.withoutSpace(before.text) == CodeFormatter.withoutSpace(after.text) else { return false }
            } else if before.text != after.text {
                return false
            }
            return index == 0 || before.breaks == 0 || after.breaks > 0 || ["else", "catch", "finally"].contains(before.text)
        }
    }

    // MARK: Reading

    struct Token: Equatable {
        enum Kind { case word, number, string, template, expression, comment, punctuation }
        var kind: Kind
        var text: String
        /// Line breaks and other spaces before it.
        var breaks = 0
        var hasSpace = false

        var isLineComment: Bool { kind == .comment && !text.hasPrefix("/*") }
    }

    /// Words behind which a value begins, not an operator: a `/` there starts a regular expression.
    private static let beforeValue: Set<String> = [
        "return", "typeof", "case", "in", "of", "delete", "void", "throw", "new", "instanceof", "do", "else", "yield", "await", "extends", "default",
    ]

    private enum Tokenizer {
        /// Longest first.
        private static let operators: [[UInt8]] = [
            ">>>=", "...", "===", "!==", "**=", "<<=", ">>=", ">>>", "&&=", "||=", "??=",
            "=>", "==", "!=", "<=", ">=", "&&", "||", "??", "?.", "++", "--", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<", ">>", "**",
        ].map { Array($0.utf8) }

        static func tokens(_ code: String) -> [Token]? {
            let bytes = Array(code.utf8)
            var tokens: [Token] = []
            var index = 0
            var breaks = 0
            var hasSpace = false
            /// For each open `(`: whether it belongs to `if`, `while`, `for` or `with`, behind which a statement begins.
            var controls: [Bool] = []
            var closedControl = false
            /// The last token that is no comment.
            var previous: Token?

            func isWord(_ byte: UInt8) -> Bool {
                (0x61...0x7A).contains(byte | 0x20) || (0x30...0x39).contains(byte) || byte == 0x5F || byte == 0x24 || byte == 0x23 || byte == 0x40 || byte > 0x7F
            }
            func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }
            func endOfString(_ start: Int) -> Int? {
                var scan = start + 1
                while scan < bytes.count {
                    if bytes[scan] == 0x5C { scan += 2; continue }
                    if bytes[scan] == bytes[start] { return scan + 1 }
                    if bytes[scan] == 0x0A { return nil }
                    scan += 1
                }
                return nil
            }
            func endOfTemplate(_ start: Int) -> Int? {
                var scan = start + 1
                while scan < bytes.count {
                    if bytes[scan] == 0x5C { scan += 2; continue }
                    if bytes[scan] == 0x60 { return scan + 1 }
                    if bytes[scan] == 0x24, scan + 1 < bytes.count, bytes[scan + 1] == 0x7B {
                        scan += 2
                        var depth = 1
                        while scan < bytes.count, depth > 0 {
                            switch bytes[scan] {
                            case 0x60:
                                guard let end = endOfTemplate(scan) else { return nil }
                                scan = end
                            case 0x22, 0x27:
                                guard let end = endOfString(scan) else { return nil }
                                scan = end
                            case 0x2F where bytes[scan - 1] == 0x28 || bytes[scan - 1] == 0x2C:     // replace(/'/g, …)
                                scan = endOfExpression(scan) ?? scan + 1
                            case 0x7B: depth += 1; scan += 1
                            case 0x7D: depth -= 1; scan += 1
                            default: scan += 1
                            }
                        }
                        continue
                    }
                    scan += 1
                }
                return nil
            }
            func endOfExpression(_ start: Int) -> Int? {
                var scan = start + 1
                var inClass = false
                while scan < bytes.count, bytes[scan] != 0x0A {
                    if bytes[scan] == 0x5C { scan += 2; continue }
                    if bytes[scan] == 0x5B { inClass = true }
                    if bytes[scan] == 0x5D { inClass = false }
                    if bytes[scan] == 0x2F, !inClass {
                        scan += 1
                        while scan < bytes.count, isWord(bytes[scan]) { scan += 1 }
                        return scan
                    }
                    scan += 1
                }
                return nil
            }
            func startsExpression() -> Bool {
                guard let previous else { return true }
                switch previous.kind {
                case .word: return JavaScriptFormatter.beforeValue.contains(previous.text)
                case .number, .string, .template, .expression: return false
                case .comment: return false
                case .punctuation:
                    if previous.text == ")" { return closedControl }
                    return !["]", "}", "++", "--"].contains(previous.text)
                }
            }
            func matches(_ word: [UInt8]) -> Bool {
                guard index + word.count <= bytes.count else { return false }
                for offset in word.indices where bytes[index + offset] != word[offset] { return false }
                return true
            }

            while index < bytes.count {
                let byte = bytes[index]
                if byte == 0x20 || (0x09...0x0D).contains(byte) {
                    hasSpace = true
                    if byte == 0x0A { breaks += 1 }
                    index += 1
                    continue
                }
                // The old comment marks around a script in HTML, and placeholders of a template engine.
                if matches([0x3C, 0x21, 0x2D, 0x2D]) || matches([0x7B, 0x25]) || (matches([0x2D, 0x2D, 0x3E]) && (breaks > 0 || previous == nil)) { return nil }
                let start = index
                let next = index + 1 < bytes.count ? bytes[index + 1] : 0
                var kind = Token.Kind.punctuation
                if (byte == 0x2F && next == 0x2F) || (start == 0 && byte == 0x23 && next == 0x21) {      // also `#!/usr/bin/env node`
                    kind = .comment
                    while index < bytes.count, bytes[index] != 0x0A { index += 1 }
                } else if byte == 0x2F, next == 0x2A {
                    kind = .comment
                    index += 2
                    while index + 1 < bytes.count, !(bytes[index] == 0x2A && bytes[index + 1] == 0x2F) { index += 1 }
                    guard index + 1 < bytes.count else { return nil }
                    index += 2
                } else if byte == 0x22 || byte == 0x27 {
                    guard let end = endOfString(index) else { return nil }
                    kind = .string
                    index = end
                } else if byte == 0x60 {
                    guard let end = endOfTemplate(index) else { return nil }
                    kind = .template
                    index = end
                } else if isDigit(byte) || (byte == 0x2E && isDigit(next)) {
                    kind = .number
                    while index < bytes.count {
                        let isExponent = bytes[index] == 0x2B || bytes[index] == 0x2D
                        if isExponent {
                            // 1e-9, but not 0xE-1
                            guard index > start, bytes[index - 1] | 0x20 == 0x65, !(bytes[start] == 0x30 && index > start + 1 && bytes[start + 1] | 0x20 == 0x78) else { break }
                        } else if !isWord(bytes[index]), bytes[index] != 0x2E {
                            break
                        }
                        index += 1
                    }
                } else if isWord(byte) {
                    kind = .word
                    while index < bytes.count, isWord(bytes[index]) { index += 1 }
                } else if byte == 0x2F, startsExpression() {
                    guard let end = endOfExpression(index) else { return nil }
                    kind = .expression
                    index = end
                } else if matches([0x3F, 0x2E]), index + 2 < bytes.count, isDigit(bytes[index + 2]) {
                    index += 1                                                  // a ?.5 : 1
                } else if let found = operators.first(where: matches) {
                    index += found.count
                } else if byte == 0x5C {
                    return nil
                } else {
                    index += 1
                }
                var text = String(decoding: bytes[start..<min(index, bytes.count)], as: UTF8.self)
                if kind == .comment { while let last = text.last, last.isWhitespace { text.removeLast() } }
                let token = Token(kind: kind, text: text, breaks: breaks, hasSpace: hasSpace)
                if text == "(", kind == .punctuation {
                    controls.append(previous?.kind == .word && ["if", "while", "for", "with"].contains(previous?.text ?? ""))
                } else if text == ")", kind == .punctuation {
                    closedControl = controls.popLast() ?? false
                }
                tokens.append(token)
                if kind != .comment { previous = token }
                breaks = 0
                hasSpace = false
            }
            return index == bytes.count ? tokens : nil
        }
    }

    // MARK: Writing

    private static let unit = "  "
    /// An object or a list that was written on one line and is longer than this gets a line per entry.
    private static let inlineLimit = 80

    private struct Printer {
        private enum Role { case block, object, list, round }
        private struct Pair {
            var open: Int
            var close: Int
            var role: Role
            var isSwitch = false
            /// The entries get lines of their own, though they were written on one.
            var isExpanded = false
            /// The round brackets behind `if`, `for`, `while`, `with`: a statement follows.
            var isControl = false
        }

        private let tokens: [Token]
        /// The pair of every opening and closing bracket.
        private var pairs: [Int: Pair] = [:]
        private var unary: Set<Int> = []
        /// `?` and `:` of `a ? b : c`.
        private var ternary: Set<Int> = []
        /// The colons of `case x:` and `default:`.
        private var caseColons: Set<Int> = []

        private static let keywords: Set<String> = [
            "if", "for", "while", "switch", "catch", "with", "return", "typeof", "in", "of", "await", "yield", "case", "delete", "void", "throw", "instanceof",
            "else", "do", "async", "function", "const", "let", "var", "extends", "default", "import", "export", "from", "try", "finally", "as",
        ]
        private static let binary: Set<String> = [
            "=", "==", "===", "!=", "!==", "<", ">", "<=", ">=", "=>", "&&", "||", "??", "+", "-", "*", "/", "%", "**", "&", "|", "^", "<<", ">>", ">>>",
            "+=", "-=", "*=", "/=", "%=", "**=", "&=", "|=", "^=", "<<=", ">>=", ">>>=", "&&=", "||=", "??=", "?", ":",
        ]

        /// nil when the brackets don't match.
        init?(tokens: [Token]) {
            self.tokens = tokens
            guard classify() else { return nil }
        }

        private func isPunctuation(_ index: Int?, _ text: String) -> Bool {
            guard let index, tokens.indices.contains(index) else { return false }
            return tokens[index].kind == .punctuation && tokens[index].text == text
        }

        private func isWord(_ index: Int?, _ words: Set<String>) -> Bool {
            guard let index, tokens.indices.contains(index), tokens[index].kind == .word, words.contains(tokens[index].text) else { return false }
            // `.catch(`, `promise.finally`: the name of a property.
            let before = previous(index)
            return !isPunctuation(before, ".") && !isPunctuation(before, "?.")
        }

        private func previous(_ index: Int) -> Int? {
            var scan = index - 1
            while scan >= 0, tokens[scan].kind == .comment { scan -= 1 }
            return scan >= 0 ? scan : nil
        }

        private func next(_ index: Int) -> Int? {
            var scan = index + 1
            while scan < tokens.count, tokens[scan].kind == .comment { scan += 1 }
            return scan < tokens.count ? scan : nil
        }

        /// Whether a value ends with the token, so that an operator behind it has two sides.
        private func isOperand(_ index: Int?) -> Bool {
            guard let index else { return false }
            let token = tokens[index]
            switch token.kind {
            case .word: return !isWord(index, JavaScriptFormatter.beforeValue)
            case .number, .string, .template, .expression: return true
            case .comment: return false
            case .punctuation:
                if token.text == "++" || token.text == "--" { return !unary.contains(index) }
                return [")", "]", "}"].contains(token.text)
            }
        }

        private mutating func classify() -> Bool {
            struct Open { var index: Int; var role: Role; var isSwitch = false; var isControl = false; var questions: [Int] = []; var inCase = false }
            var stack = [Open(index: -1, role: .block)]
            var classHead = false
            for (index, token) in tokens.enumerated() where token.kind != .comment {
                let before = previous(index)
                let top = stack.count - 1
                if token.kind == .word {
                    if token.text == "class", isWord(index, ["class"]), !isPunctuation(next(index), ":"), !isPunctuation(next(index), "(") { classHead = true }
                    if stack[top].role == .block, stack[top].isSwitch, isWord(index, ["case", "default"]) { stack[top].inCase = true }
                    continue
                }
                guard token.kind == .punctuation else { continue }
                switch token.text {
                case "(":
                    stack.append(Open(index: index, role: .round, isSwitch: isWord(before, ["switch"]), isControl: isWord(before, ["if", "for", "while", "with"])))
                case "[":
                    stack.append(Open(index: index, role: .list))
                case "{":
                    let role: Role
                    var isSwitch = false
                    if classHead {
                        role = .block
                        classHead = false
                    } else if let before {
                        if isPunctuation(before, ")") {
                            role = .block
                            isSwitch = pairs[before]?.isSwitch ?? false
                        } else if isPunctuation(before, ";") || isPunctuation(before, "{") || isPunctuation(before, "=>") || caseColons.contains(before) {
                            role = .block
                        } else if isPunctuation(before, "}") {
                            role = pairs[before]?.role == .block ? .block : .object
                        } else {
                            role = isWord(before, ["else", "do", "try", "finally", "catch", "static"]) ? .block : .object
                        }
                    } else {
                        role = .block
                    }
                    stack.append(Open(index: index, role: role, isSwitch: isSwitch))
                case ")", "]", "}":
                    guard stack.count > 1, let open = stack.popLast() else { return false }
                    guard tokens[open.index].text == (token.text == ")" ? "(" : token.text == "]" ? "[" : "{") else { return false }
                    var pair = Pair(open: open.index, close: index, role: open.role, isSwitch: open.isSwitch, isControl: open.isControl)
                    pair.isExpanded = wantsLines(pair)
                    pairs[open.index] = pair
                    pairs[index] = pair
                case "?":
                    stack[top].questions.append(index)
                    ternary.insert(index)
                case ":":
                    if stack[top].questions.popLast() != nil { ternary.insert(index) }
                    else if stack[top].inCase { stack[top].inCase = false; caseColons.insert(index) }
                case "+", "-", "!", "~", "...", "++", "--":
                    if !isOperand(before) || ((token.text == "++" || token.text == "--") && token.breaks > 0) { unary.insert(index) }
                    if ["!", "~", "..."].contains(token.text) { unary.insert(index) }
                default:
                    break
                }
            }
            return stack.count == 1
        }

        /// An object or list on one line that is too long for it, or that holds functions.
        private func wantsLines(_ pair: Pair) -> Bool {
            guard pair.role == .object || pair.role == .list, pair.close > pair.open + 1 else { return false }
            var length = 0
            var holdsBlock = false
            var holdsPair = false
            for index in pair.open + 1...pair.close {
                if tokens[index].breaks > 0 { return false }
                length += tokens[index].text.count + 1
                if tokens[index].text == "{", tokens[index].kind == .punctuation {
                    holdsPair = true
                    if pairs[index]?.role == .block, pairs[index].map({ $0.close > $0.open + 1 }) == true { holdsBlock = true }
                }
            }
            if pair.role == .list { return holdsPair && (holdsBlock || length > inlineLimit) }
            return holdsBlock || length > inlineLimit
        }

        // MARK: Lines

        private struct Open {
            let pair: Pair
            /// The level of the line the bracket stands on.
            let level: Int
        }

        mutating func lines() -> [Line] {
            var lines: [Line] = []
            var current = ""
            /// The level of the current line.
            var level = 0
            /// The current line began inside a template string: its spaces stay.
            var isText = false
            var stack: [Open] = []

            func finish() {
                while !isText, let last = current.last, last == " " { current.removeLast() }
                lines.append(Line(text: current, isText: isText))
                current = ""
                isText = false
            }

            for (index, token) in tokens.enumerated() {
                let breaks = breaksBefore(index, in: stack.last?.pair)
                let closes = token.kind == .punctuation && [")", "]", "}"].contains(token.text)
                if breaks > 0 || index == 0 {
                    if index > 0 {
                        finish()
                        let opened = previousIsOpen(index)
                        if breaks > 1, !opened, !closes { lines.append(Line(text: "")) }
                    }
                    if closes, let open = stack.last {
                        level = open.level
                    } else {
                        level = self.level(of: index, in: stack.last.map { ($0.pair, $0.level) })
                    }
                    current = String(repeating: unit, count: level)
                } else if needsSpace(index) {
                    current += " "
                }

                let parts = token.text.components(separatedBy: "\n")
                current += token.kind == .comment ? parts[0].trimmingTrailingSpace : parts[0]
                for part in parts.dropFirst() {
                    if token.kind == .comment {
                        finish()
                        let text = part.trimmingCharacters(in: .whitespaces)
                        // ` * ` lines stand below the first star; any other text keeps its place.
                        current = text.hasPrefix("*") ? String(repeating: unit, count: level) + " " + text : part.trimmingTrailingSpace
                    } else {
                        // Inside a template string every space counts, at the end of its lines too.
                        lines.append(Line(text: current, isText: isText))
                        current = part
                        isText = true
                    }
                }

                if token.kind == .punctuation, let pair = pairs[index] {
                    if pair.open == index { stack.append(Open(pair: pair, level: level)) } else { stack.removeLast() }
                }
            }
            if !current.isEmpty { finish() }
            return lines
        }

        private func previousIsOpen(_ index: Int) -> Bool {
            guard index > 0, let pair = pairs[index - 1] else { return false }
            return pair.open == index - 1
        }

        /// The line breaks before a token: those written, and those the layout adds.
        private func breaksBefore(_ index: Int, in pair: Pair?) -> Int {
            guard index > 0 else { return 0 }
            let token = tokens[index]
            let last = tokens[index - 1]
            if last.isLineComment { return max(1, token.breaks) }
            // `} else`, `} catch`
            if isWord(index, ["else", "catch", "finally"]), isPunctuation(index - 1, "}"), pairs[index - 1]?.role == .block { return 0 }
            if token.breaks > 0 { return token.breaks }
            // A comment stays behind what it stands behind.
            if token.kind == .comment { return 0 }
            guard let before = previous(index) else { return 0 }

            if let own = pairs[index], own.close == index {
                return (own.role == .block && own.close > own.open + 1) || own.isExpanded ? 1 : 0
            }
            if let opened = pairs[before], opened.open == before {
                return opened.role == .block || opened.isExpanded ? 1 : 0
            }
            if isPunctuation(before, ";") { return pair?.role == .round ? 0 : 1 }
            if isPunctuation(before, ","), pair?.isExpanded == true { return 1 }
            if caseColons.contains(before) { return isPunctuation(index, "{") ? 0 : 1 }
            if let closed = pairs[before], closed.close == before, closed.role == .block {
                guard [.word, .string, .number].contains(token.kind) || (token.kind == .punctuation && token.text == "{") else { return 0 }
                return isWord(index, ["while", "of", "in", "instanceof", "as", "from"]) ? 0 : 1
            }
            return 0
        }

        private func level(of index: Int, in open: (pair: Pair, level: Int)?) -> Int {
            var base = open.map { $0.level + 1 } ?? 0
            guard let first = tokens[index].kind == .comment ? next(index) : index else { return base }
            if let open, open.pair.role == .block, open.pair.isSwitch, first != open.pair.close, !isWord(first, ["case", "default"]) { base += 1 }
            guard tokens[index].kind != .comment, let before = previous(index) else { return base }
            // A statement that goes on from the line above.
            let token = tokens[index]
            let last = tokens[before]
            if token.kind == .punctuation {
                if token.text == "." || token.text == "?." { return base + 1 }
                if Self.binary.contains(token.text), !unary.contains(index), !caseColons.contains(index), !isGenerator(index) { return base + 1 }
            }
            if last.kind == .punctuation {
                if last.text == "." { return base + 1 }
                if last.text == ",", open == nil || open?.pair.role == .block { return base + 1 }
                if Self.binary.contains(last.text), !unary.contains(before), !caseColons.contains(before), !isLabel(before, in: open?.pair) { return base + 1 }
                if last.text == ")", pairs[before]?.isControl == true, !isPunctuation(index, "{"), !isDoWhile(before) { return base + 1 }
            }
            if isWord(before, ["else"]), !isPunctuation(index, "{"), !isWord(index, ["if"]) { return base + 1 }
            return base
        }

        /// The colon of `start: for (…)`.
        private func isLabel(_ index: Int, in pair: Pair?) -> Bool {
            isPunctuation(index, ":") && !ternary.contains(index) && (pair == nil || pair?.role == .block)
        }

        /// `*gen() {…}` in a class or an object.
        private func isGenerator(_ index: Int) -> Bool {
            guard isPunctuation(index, "*") else { return false }
            guard let before = previous(index) else { return true }
            return !isOperand(before) || isWord(before, ["function", "yield", "async", "static"])
                || (isPunctuation(before, "}") && pairs[before]?.role == .block)
        }

        /// The `while (…)` behind `do {…}` ends a statement.
        private func isDoWhile(_ close: Int) -> Bool {
            guard let open = pairs[close]?.open, let word = previous(open), isWord(word, ["while"]), let brace = previous(word),
                  isPunctuation(brace, "}"), let start = pairs[brace]?.open, let head = previous(start) else { return false }
            return isWord(head, ["do"])
        }

        // MARK: Spaces

        /// Whether a space stands between a token and the one before it on the same line.
        private func needsSpace(_ index: Int) -> Bool {
            let token = tokens[index]
            let before = index - 1
            let last = tokens[before]
            if token.kind == .comment || last.kind == .comment { return true }

            if token.kind == .punctuation {
                switch token.text {
                case ",", ";", ")", "]": return false
                case ".", "?.": return last.kind == .number && token.hasSpace      // 1 .toFixed()
                case "}":
                    return pairs[index]?.role == .object && pairs[index]?.open != before
                case "++", "--":
                    if !unary.contains(index) { return false }
                case ":":
                    return ternary.contains(index)
                case "*":
                    if isGenerator(index) { return !isWord(before, ["function", "yield"]) && last.text != "{" && last.text != "(" }
                    return true
                default:
                    if Self.binary.contains(token.text), !unary.contains(index) { return true }
                }
            }
            if last.kind == .punctuation {
                switch last.text {
                case "(", "[", ".", "?.": return false
                case "{": return pairs[before]?.role == .object
                case ",", ";", ":": return true
                case "*":
                    // `function* name`, `*name() {}`
                    if isGenerator(before) { return isWord(previous(before), ["function", "yield"]) && token.text != "(" }
                    return true
                default:
                    break
                }
                if unary.contains(before) {
                    // `- -x` must not become `--x`.
                    return token.kind == .punctuation && ["+", "-", "++", "--"].contains(token.text) && token.text.first == last.text.first
                }
                if Self.binary.contains(last.text) { return true }
            }
            if token.kind == .punctuation {
                switch token.text {
                case "(":
                    if last.kind == .word { return isWord(before, Self.keywords) && !isMethodName(before) }
                    return false
                case "[":
                    if last.kind == .word { return isWord(before, Self.keywords) }
                    return false
                default:
                    return true                                                    // `{`, `!`, `...`, `++x`
                }
            }
            if token.kind == .template { return last.kind == .word ? isWord(before, Self.keywords) : last.kind != .punctuation }
            return true
        }

        /// `delete() {…}` in a class or an object: a name that is a keyword elsewhere.
        private func isMethodName(_ index: Int) -> Bool {
            guard !isWord(index, ["function", "async"]), let open = next(index), let close = pairs[open]?.close, isPunctuation(next(close), "{") else { return false }
            return !isWord(index, ["if", "for", "while", "switch", "catch", "with"]) || isPunctuation(previous(index), ",")
        }
    }
}

private extension String {
    var trimmingTrailingSpace: String {
        var text = self
        while let last = text.last, last.isWhitespace { text.removeLast() }
        return text
    }
}
