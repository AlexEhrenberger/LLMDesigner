import Foundation

/// The header fields of a message or part, unfolded, in order. Names compare without case.
struct MIMEHeaders: Sendable {
    private(set) var fields: [(name: String, value: String)] = []

    init(lines: [String]) {
        for line in lines {
            if let first = line.first, first == " " || first == "\t", !fields.isEmpty {
                // A folded line continues the field above it; the fold itself counts as one space.
                let piece = line.trimmingCharacters(in: .whitespaces)
                let value = fields[fields.count - 1].value
                fields[fields.count - 1].value = value.isEmpty ? piece : value + " " + piece
            } else if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !name.contains(" ") else { continue }
                fields.append((name, line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)))
            }
        }
    }

    subscript(_ name: String) -> String? {
        fields.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// The field with encoded words ("=?utf-8?Q?…?=") decoded.
    func decoded(_ name: String) -> String {
        self[name].map(MIME.decodeEncodedWords) ?? ""
    }
}

/// "text/plain; charset=utf-8" or "attachment; filename=…": a value and its parameters (names lowercased).
struct MIMEHeaderValue: Sendable {
    var value: String
    var parameters: [String: String]

    init(_ header: String?, default fallback: String = "") {
        guard let header, !header.trimmingCharacters(in: .whitespaces).isEmpty else {
            value = fallback
            parameters = [:]
            return
        }
        let pieces = MIMEHeaderValue.split(header)
        value = pieces.first?.trimmingCharacters(in: .whitespaces).lowercased() ?? fallback
        var plain: [String: String] = [:]
        // RFC 2231: name*=utf-8''Gr%C3%BC%C3%9Fe.pdf, possibly split as name*0*=…; name*1*=…
        var extended: [String: [(index: Int, value: String, encoded: Bool)]] = [:]
        for piece in pieces.dropFirst() {
            guard let equals = piece.firstIndex(of: "=") else { continue }
            var key = piece[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            var raw = piece[piece.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") {
                raw = String(raw.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
            }
            if key.contains("*") {
                let encoded = key.hasSuffix("*")
                if encoded { key.removeLast() }
                let parts = key.split(separator: "*", maxSplits: 1)
                let name = String(parts[0])
                let index = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
                extended[name, default: []].append((index, raw, encoded))
            } else {
                plain[key] = raw
            }
        }
        for (name, pieces) in extended {
            let ordered = pieces.sorted { $0.index < $1.index }
            var charset = "utf-8"
            var bytes = Data()
            for (offset, piece) in ordered.enumerated() {
                var text = piece.value
                if piece.encoded {
                    if offset == 0 {
                        let sections = text.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
                        if sections.count == 3 {
                            if !sections[0].isEmpty { charset = String(sections[0]) }
                            text = String(sections[2])
                        }
                    }
                    bytes.append(MIME.percentDecoded(text))
                } else {
                    bytes.append(Data(text.utf8))
                }
            }
            plain[name] = MIME.string(bytes, charset: charset)
        }
        parameters = plain
    }

    /// Splits at semicolons outside quotes.
    private static func split(_ header: String) -> [String] {
        var pieces: [String] = []
        var current = ""
        var quoted = false, escaped = false
        for character in header {
            if escaped { current.append(character); escaped = false; continue }
            if character == "\\", quoted { escaped = true; current.append(character); continue }
            if character == "\"" { quoted.toggle() }
            if character == ";", !quoted {
                pieces.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        pieces.append(current)
        return pieces
    }
}

/// A message or one of its parts.
struct MIMEEntity: Sendable {
    var headers: MIMEHeaders
    var contentType: MIMEHeaderValue
    var disposition: MIMEHeaderValue
    /// The body as it stands in the message, lines joined with "\n" (leaves only).
    var rawBody: Data
    var parts: [MIMEEntity]

    var mimeType: String { contentType.value }
    var isMultipart: Bool { mimeType.hasPrefix("multipart/") }

    /// The body with its transfer encoding (base64, quoted-printable) undone.
    var decodedBody: Data {
        switch (headers["Content-Transfer-Encoding"] ?? "").trimmingCharacters(in: .whitespaces).lowercased() {
        case "base64": return MIME.decodeBase64(rawBody)
        case "quoted-printable": return MIME.decodeQuotedPrintable(rawBody)
        default: return rawBody
        }
    }

    /// The body as text, in its declared character set.
    var bodyText: String {
        var text = MIME.string(decodedBody, charset: contentType.parameters["charset"])
        if contentType.parameters["format"]?.lowercased() == "flowed" {
            text = MIME.unflow(text, deleteSpace: contentType.parameters["delsp"]?.lowercased() == "yes")
        }
        return text
    }

    var fileName: String? {
        let name = disposition.parameters["filename"] ?? contentType.parameters["name"]
        return name.map(MIME.decodeEncodedWords).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// An attachment rather than (a version of) the text: marked as one, or with a name and not marked inline, or a
    /// type that isn't text. Pictures inside an HTML mail (with a Content-ID, inline) belong to its look, not to the
    /// attachments.
    var isAttachment: Bool {
        if disposition.value == "attachment" { return true }
        if fileName != nil, disposition.value != "inline" { return true }
        if isMultipart || mimeType.hasPrefix("text/") { return false }
        return headers["Content-ID"] == nil
    }

    /// All leaves, depth first.
    var leaves: [MIMEEntity] {
        isMultipart ? parts.flatMap(\.leaves) : [self]
    }
}

/// What a message says, as the module keeps it.
struct MIMEReading: Sendable {
    var text: String
    var fromHTML: Bool
    var attachments: [EmailAttachmentInfo]
}

/// Reading and writing the pieces of Internet mail (RFC 5322, 2045–2049, 2047, 2231) without a library: enough to
/// read what iCloud, Gmail and Outlook deliver and to write plain text mails.
enum MIME {
    /// Deeper nesting than this is a malformed or hostile message; the rest stays in the `.eml`.
    static let maxDepth = 16

    static func parse(_ data: Data) -> MIMEEntity {
        let bytes = [UInt8](data)
        return entity(bytes, lines(bytes)[...], depth: 0)
    }

    /// Lines without their CR LF (or bare LF), as ranges into the bytes.
    private static func lines(_ bytes: [UInt8]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0
        for index in bytes.indices where bytes[index] == 0x0A {
            let end = index > start && bytes[index - 1] == 0x0D ? index - 1 : index
            result.append(start..<end)
            start = index + 1
        }
        if start < bytes.count { result.append(start..<bytes.count) }
        return result
    }

    private static func entity(_ bytes: [UInt8], _ lines: ArraySlice<Range<Int>>, depth: Int) -> MIMEEntity {
        var headerLines: [String] = []
        var index = lines.startIndex
        while index < lines.endIndex, !lines[index].isEmpty {
            headerLines.append(headerText(bytes[lines[index]]))
            index += 1
        }
        let body = lines[min(index + 1, lines.endIndex)...]
        let headers = MIMEHeaders(lines: headerLines)
        let type = MIMEHeaderValue(headers["Content-Type"], default: "text/plain")
        var entity = MIMEEntity(headers: headers, contentType: type, disposition: MIMEHeaderValue(headers["Content-Disposition"]), rawBody: Data(), parts: [])
        if type.value.hasPrefix("multipart/"), let boundary = type.parameters["boundary"], !boundary.isEmpty, depth < maxDepth {
            entity.parts = split(bytes, body, boundary: boundary).map { self.entity(bytes, $0, depth: depth + 1) }
            if !entity.parts.isEmpty { return entity }
        }
        // A multipart without parts is read as text, so nothing disappears.
        if entity.isMultipart { entity.contentType = MIMEHeaderValue("text/plain") }
        entity.rawBody = join(bytes, body)
        return entity
    }

    private static func split(_ bytes: [UInt8], _ lines: ArraySlice<Range<Int>>, boundary: String) -> [ArraySlice<Range<Int>>] {
        let delimiter = Array(("--" + boundary).utf8)
        var parts: [ArraySlice<Range<Int>>] = []
        var start: Int?
        for index in lines.indices {
            let line = lines[index]
            guard line.count >= delimiter.count, Array(bytes[line.lowerBound..<(line.lowerBound + delimiter.count)]) == delimiter else { continue }
            let rest = bytes[(line.lowerBound + delimiter.count)..<line.upperBound]
            let closing = rest.starts(with: [0x2D, 0x2D])
            // "--boundary" may carry trailing blanks; anything else means the line only starts like it.
            guard closing || rest.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) else { continue }
            if let first = start { parts.append(lines[first..<index]) }
            if closing { return parts }
            start = index + 1
        }
        // No closing delimiter: the last part runs to the end.
        if let first = start, first <= lines.endIndex { parts.append(lines[first..<lines.endIndex]) }
        return parts
    }

    private static func join(_ bytes: [UInt8], _ lines: ArraySlice<Range<Int>>) -> Data {
        var data = Data()
        data.reserveCapacity(lines.reduce(0) { $0 + $1.count + 1 })
        for (offset, line) in lines.enumerated() {
            if offset > 0 { data.append(0x0A) }
            data.append(contentsOf: bytes[line])
        }
        return data
    }

    /// Header bytes should be ASCII; some senders put raw UTF-8 or Latin-1 there.
    private static func headerText(_ bytes: ArraySlice<UInt8>) -> String {
        String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .windowsCP1252) ?? String(decoding: bytes, as: UTF8.self)
    }

    // MARK: Reading a message

    /// The text to read (plain text preferred, else HTML made plain) and the attachments.
    static func read(_ entity: MIMEEntity) -> MIMEReading {
        let body = bodyPart(entity)
        var text = ""
        var fromHTML = false
        if let body {
            if body.mimeType == "text/html" {
                text = HTMLText.mailText(body.bodyText)
                fromHTML = true
            } else {
                text = body.bodyText
            }
        }
        let attachments = entity.leaves.filter { $0.isAttachment }.map { leaf in
            EmailAttachmentInfo(name: leaf.fileName ?? (leaf.mimeType == "message/rfc822" ? "Weitergeleitete Mail.eml" : "Anhang"),
                                type: leaf.mimeType, size: leaf.decodedBody.count)
        }
        return MIMEReading(text: tidy(text), fromHTML: fromHTML, attachments: attachments)
    }

    /// The files of a message, as they would be saved.
    static func files(_ entity: MIMEEntity) -> [EmailFile] {
        entity.leaves.filter(\.isAttachment).map { leaf in
            EmailFile(name: MIMEComposer.safeFileName(leaf.fileName ?? (leaf.mimeType == "message/rfc822" ? "Weitergeleitete Mail.eml" : "Anhang")),
                      type: leaf.mimeType, data: leaf.decodedBody)
        }
    }

    /// The HTML version of a message, with the pictures that came along in it written into the page; nil when it has
    /// none. Shown only by `EmailHTMLView`, which loads nothing from outside.
    static func html(_ entity: MIMEEntity) -> String? {
        guard let part = entity.leaves.first(where: { $0.mimeType == "text/html" && !$0.isAttachment }) else { return nil }
        var html = part.bodyText
        for leaf in entity.leaves where leaf.mimeType.range(of: #"^image/[a-z0-9.+-]+$"#, options: .regularExpression) != nil {
            guard let id = leaf.headers["Content-ID"]?.trimmingCharacters(in: CharacterSet(charactersIn: "<> \t")), !id.isEmpty,
                  html.range(of: "cid:\(id)", options: .caseInsensitive) != nil else { continue }
            html = html.replacingOccurrences(of: "cid:\(id)", with: "data:\(leaf.mimeType);base64,\(leaf.decodedBody.base64EncodedString())", options: .caseInsensitive)
        }
        return html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : html
    }

    /// The part that carries the text: in an "alternative" the plain version if it says something, else the HTML;
    /// in other multiparts the first part that has text.
    private static func bodyPart(_ entity: MIMEEntity) -> MIMEEntity? {
        if entity.isMultipart {
            if entity.mimeType == "multipart/alternative" {
                let candidates = entity.parts.compactMap(bodyPart)
                if let plain = candidates.first(where: { $0.mimeType == "text/plain" && !$0.bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    return plain
                }
                return candidates.first { $0.mimeType == "text/html" } ?? candidates.first
            }
            return entity.parts.lazy.compactMap(bodyPart).first
        }
        guard !entity.isAttachment, entity.mimeType == "text/plain" || entity.mimeType == "text/html" else { return nil }
        return entity
    }

    /// Line ends as "\n", no blanks at line ends, at most one empty line in a row.
    static func tidy(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
        var result: [String] = []
        for line in lines {
            if line.isEmpty, result.last?.isEmpty == true { continue }
            result.append(line)
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// format=flowed (RFC 3676): a line ending in a space continues on the next one.
    static func unflow(_ text: String, deleteSpace: Bool) -> String {
        var result: [String] = []
        var pending: String?
        for var line in text.components(separatedBy: "\n") {
            if line.hasSuffix("\r") { line.removeLast() }
            // Space-stuffing: a leading space protects the line and isn't part of it.
            if line.hasPrefix(" ") { line.removeFirst() }
            let soft = line.hasSuffix(" ") && line != "-- "
            if soft, deleteSpace { line.removeLast() }
            let joined = (pending ?? "") + line
            if soft { pending = joined } else { result.append(joined); pending = nil }
        }
        if let pending { result.append(pending) }
        return result.joined(separator: "\n")
    }

    // MARK: Encodings

    static func decodeBase64(_ data: Data) -> Data {
        let clean = data.filter { byte in
            (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) || (0x30...0x39).contains(byte) || byte == 0x2B || byte == 0x2F
        }
        var padded = Data(clean)
        while padded.count % 4 != 0 { padded.append(0x3D) }
        return Data(base64Encoded: padded) ?? Data()
    }

    /// Quoted-printable; in headers ("Q" encoding) an underscore is a space.
    static func decodeQuotedPrintable(_ data: Data, header: Bool = false) -> Data {
        let bytes = [UInt8](data)
        var out = Data()
        out.reserveCapacity(bytes.count)
        var index = 0
        func hex(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 0x30...0x39: byte - 0x30
            case 0x41...0x46: byte - 0x41 + 10
            case 0x61...0x66: byte - 0x61 + 10
            default: nil
            }
        }
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x3D {
                // "=" at a line end is a soft break.
                var next = index + 1
                while next < bytes.count, bytes[next] == 0x20 || bytes[next] == 0x09 { next += 1 }
                if next < bytes.count, bytes[next] == 0x0A { index = next + 1; continue }
                if next + 1 < bytes.count, bytes[next] == 0x0D, bytes[next + 1] == 0x0A { index = next + 2; continue }
                if next >= bytes.count { break }
                if index + 2 < bytes.count, let high = hex(bytes[index + 1]), let low = hex(bytes[index + 2]) {
                    out.append(high << 4 | low)
                    index += 3
                    continue
                }
                out.append(byte)
            } else if header, byte == 0x5F {
                out.append(0x20)
            } else {
                out.append(byte)
            }
            index += 1
        }
        return out
    }

    static func percentDecoded(_ text: String) -> Data {
        var out = Data()
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            if bytes[index] == 0x25, index + 2 < bytes.count, let value = UInt8(String(bytes: bytes[(index + 1)...(index + 2)], encoding: .ascii) ?? "", radix: 16) {
                out.append(value)
                index += 3
            } else {
                out.append(bytes[index])
                index += 1
            }
        }
        return out
    }

    /// Text in a named character set. Latin-1 is read as Windows-1252, as browsers do: mails that say ISO-8859-1
    /// usually mean it (curly quotes, euro sign). Unknown or wrong names fall back to UTF-8, then Windows-1252.
    static func string(_ data: Data, charset: String?) -> String {
        if let name = charset?.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).lowercased(), !name.isEmpty {
            let latin = ["iso-8859-1", "latin1", "iso_8859-1", "us-ascii", "ascii", "windows-1252", "cp1252"]
            if latin.contains(name), let text = String(data: data, encoding: name.contains("ascii") ? .utf8 : .windowsCP1252) {
                return text
            }
            let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if cf != kCFStringEncodingInvalidId {
                let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
                if let text = String(data: data, encoding: encoding) { return text }
            }
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    private static let encodedWord = try! NSRegularExpression(pattern: #"=\?([^?\s]+)\?([bBqQ])\?([^?\s]*)\?="#)

    /// "=?utf-8?Q?Gr=C3=BC=C3=9Fe?=" → "Grüße". Blanks between two encoded words belong to neither (RFC 2047), and
    /// a character split across two words of the same character set comes out whole.
    static func decodeEncodedWords(_ text: String) -> String {
        guard text.contains("=?") else { return text }
        let ns = text as NSString
        let matches = encodedWord.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        var result = ""
        var cursor = 0
        var pending: (charset: String, bytes: Data)?
        func flush() {
            if let open = pending { result += string(open.bytes, charset: open.charset) }
            pending = nil
        }
        for match in matches {
            let between = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            if !(pending != nil && between.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                flush()
                result += between
            }
            // "utf-8*de": a language after the asterisk (RFC 2231) says nothing about the bytes.
            let charset = String(ns.substring(with: match.range(at: 1)).split(separator: "*").first ?? "utf-8")
            let payload = ns.substring(with: match.range(at: 3))
            let bytes = ns.substring(with: match.range(at: 2)).uppercased() == "B"
                ? decodeBase64(Data(payload.utf8))
                : decodeQuotedPrintable(Data(payload.utf8), header: true)
            if let open = pending, open.charset.caseInsensitiveCompare(charset) == .orderedSame {
                pending?.bytes.append(bytes)
            } else {
                flush()
                pending = (charset, bytes)
            }
            cursor = match.range.location + match.range.length
        }
        flush()
        result += ns.substring(from: cursor)
        return result
    }

    // MARK: Dates

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        return formatter
    }

    private static let dateFormats = ["d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm Z", "d MMM yy HH:mm:ss Z", "d MMM yyyy HH:mm:ss zzz",
                                      "d MMM yyyy HH:mm zzz", "d MMM yyyy HH:mm:ss"].map(formatter)

    /// "Thu, 3 Dec 2026 10:11:12 +0100 (CET)" and the variants servers write.
    static func date(_ header: String?) -> Date? {
        guard var text = header?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression)
        if let comma = text.firstIndex(of: ",") { text = String(text[text.index(after: comma)...]) }
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        text = text.replacingOccurrences(of: #" (UT|GMT|Z)$"#, with: " +0000", options: .regularExpression)
        for formatter in dateFormats {
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    private static let internalDateFormat = formatter("d-MMM-yyyy HH:mm:ss Z")

    /// IMAP's INTERNALDATE: "03-Dec-2026 10:11:12 +0100" (the day may be padded with a blank).
    static func internalDate(_ text: String?) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        return internalDateFormat.date(from: text)
    }
}

extension HTMLText {
    /// The text of an HTML mail, without a web view: a web view would load the mail's pictures and with them tell the
    /// sender that and when it was read. Unlike `readableText` (web pages) it keeps no Markdown markers: mails lay
    /// themselves out with tables, and cells are words of the same line here.
    static func mailText(_ html: String) -> String {
        var text = replacing("<!--.*?-->", in: html, with: " ")
        text = replacing(#"<(script|style|head|title|template|noscript)\b[^>]*>.*?</\1\s*>"#, in: text, with: " ")
        // In HTML, any run of blanks and line ends is one space; the lines come from the tags.
        text = replacing(#"[ \t\r\n\f]+"#, in: text, with: " ")
        text = replacing(#"<br\s*/?>"#, in: text, with: "\n")
        text = replacing(#"<li\b[^>]*>"#, in: text, with: "\n• ")
        text = replacing(#"</?(p|div|h[1-6]|tr|table|tbody|thead|ul|ol|blockquote|section|article|header|footer|pre|address|dl|dt|dd|hr|center)\b[^>]*>"#,
                         in: text, with: "\n")
        text = replacing(#"</t[dh]\s*>"#, in: text, with: " ")
        text = replacing("<[^>]*>", in: text, with: "")
        return MIME.tidy(tidyLines(decodeEntities(text)))
    }
}
