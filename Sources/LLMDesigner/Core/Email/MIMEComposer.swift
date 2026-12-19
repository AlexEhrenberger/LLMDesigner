import Foundation

/// Writes the mails that go out: plain text in UTF-8, quoted-printable, with the files the person added, and with the headers an answer needs to land in
/// the right thread. Nothing a caller passes can end a header line: names and subjects lose their line breaks, and
/// addresses must pass `EmailAddress.isValid` before they get here.
enum MIMEComposer {
    static func message(_ draft: EmailDraft, messageID: String, date: Date = Date()) -> Data {
        var headers: [String] = []
        headers.append(fold("From: " + address(draft.from)))
        headers.append(fold("To: " + draft.to.map(address).joined(separator: ", ")))
        if !draft.cc.isEmpty { headers.append(fold("Cc: " + draft.cc.map(address).joined(separator: ", "))) }
        headers.append(fold("Subject: " + encodedWords(singleLine(draft.subject))))
        headers.append("Date: " + dateHeader(date))
        headers.append("Message-ID: " + messageID)
        if !draft.inReplyTo.isEmpty { headers.append("In-Reply-To: " + draft.inReplyTo) }
        if !draft.references.isEmpty { headers.append(fold("References: " + draft.references.joined(separator: " "))) }
        headers.append("MIME-Version: 1.0")
        let textPart = "Content-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n" + quotedPrintable(draft.text) + "\r\n"
        guard !draft.attachments.isEmpty else {
            return Data((headers.joined(separator: "\r\n") + "\r\n" + textPart).utf8)
        }
        let boundary = "llmd-\(UUID().uuidString)"
        headers.append("Content-Type: multipart/mixed; boundary=\"\(boundary)\"")
        var data = Data((headers.joined(separator: "\r\n") + "\r\n\r\n--\(boundary)\r\n" + textPart).utf8)
        for file in draft.attachments {
            data.append(Data("--\(boundary)\r\n\(attachmentHeaders(file))\r\n\r\n".utf8))
            data.append(file.data.base64EncodedData(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed]))
            data.append(Data("\r\n".utf8))
        }
        data.append(Data("--\(boundary)--\r\n".utf8))
        return data
    }

    /// The file name as RFC 2231 wants it, with a plain version for older programs.
    private static func attachmentHeaders(_ file: EmailFile) -> String {
        let name = safeFileName(file.name)
        let plain = String(name.unicodeScalars.map { $0.isASCII ? Character($0) : "_" })
        var allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        allowed.insert(charactersIn: "-._~")
        let encoded = name.addingPercentEncoding(withAllowedCharacters: allowed) ?? plain
        let typePattern = #"^[A-Za-z0-9!#$&^_.+-]+/[A-Za-z0-9!#$&^_.+-]+$"#
        let type = file.type.range(of: typePattern, options: .regularExpression) != nil ? file.type : "application/octet-stream"
        let parameter = name == plain ? "filename=\"\(plain)\"" : "filename=\"\(plain)\";\r\n filename*=utf-8''\(encoded)"
        return "Content-Type: \(type)\r\nContent-Disposition: attachment;\r\n \(parameter)\r\nContent-Transfer-Encoding: base64"
    }

    /// A file name without anything that could end a header, leave its folder or hide the file: line ends, control
    /// characters, quotes, slashes, leading dots. Also for names that others wrote into a mail.
    static func safeFileName(_ name: String) -> String {
        let forbidden = CharacterSet.controlCharacters.union(.newlines).union(CharacterSet(charactersIn: "/\\:\"\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}"))
        var clean = String(String.UnicodeScalarView(name.unicodeScalars.map { forbidden.contains($0) ? "_" : $0 })).trimmingCharacters(in: .whitespaces)
        while clean.hasPrefix(".") { clean.removeFirst() }
        if clean.count > 180 {
            let suffix = (clean as NSString).pathExtension
            clean = String(clean.prefix(160)) + (suffix.isEmpty || suffix.count > 12 ? "" : "." + suffix)
        }
        return clean.isEmpty ? "Anhang" : clean
    }

    /// "<UUID@domain>", with the sender's domain as RFC 5322 suggests.
    static func newMessageID(domain: String) -> String {
        let host = domain.isEmpty ? "llmdesigner.local" : domain
        return "<\(UUID().uuidString.lowercased())@\(host)>"
    }

    static func address(_ address: EmailAddress) -> String {
        let name = singleLine(address.name)
        guard !name.isEmpty else { return address.address }
        if name.unicodeScalars.contains(where: { !$0.isASCII }) {
            return "\(encodedWords(name)) <\(address.address)>"
        }
        return EmailAddress(name: name, address: address.address).display
    }

    static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// Non-ASCII text as "=?utf-8?B?…?=" words of at most 75 characters each, never splitting a character.
    static func encodedWords(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { !$0.isASCII || $0.value < 0x20 }) else { return text }
        var words: [String] = []
        var chunk = ""
        // 39 bytes of UTF-8 become 52 characters of base64, 64 with "=?utf-8?B?" and "?=": with "Subject: " in front
        // the first word still fits the 76 characters of a line (RFC 2047).
        for character in text {
            if (chunk + String(character)).utf8.count > 39 {
                words.append(chunk)
                chunk = ""
            }
            chunk.append(character)
        }
        if !chunk.isEmpty { words.append(chunk) }
        return words.map { "=?utf-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: " ")
    }

    /// Long header lines break at blanks, continued with a leading space (RFC 5322 folding).
    static func fold(_ line: String, width: Int = 76) -> String {
        guard line.count > width else { return line }
        var lines: [String] = []
        var current = ""
        for word in line.split(separator: " ", omittingEmptySubsequences: false) {
            // Never right after the field name: "Subject:" alone on a line would leave the value empty.
            let onlyName = lines.isEmpty && !current.contains(" ")
            if !current.isEmpty, !onlyName, current.count + word.count + 1 > width {
                lines.append(current)
                current = " " + word
            } else {
                current += current.isEmpty ? String(word) : " " + word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.joined(separator: "\r\n")
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    static func dateHeader(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    /// Quoted-printable (RFC 2045): lines of at most 76 characters, line ends as CR LF, blanks at a line end and every
    /// byte outside printable ASCII as "=XX".
    static func quotedPrintable(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return normalized.components(separatedBy: "\n").map(quotedPrintableLine).joined(separator: "\r\n")
    }

    private static func quotedPrintableLine(_ line: String) -> String {
        let bytes = Array(line.utf8)
        var tokens: [String] = []
        for (index, byte) in bytes.enumerated() {
            let last = index == bytes.count - 1
            switch byte {
            case 0x20 where !last, 0x09 where !last: tokens.append(String(UnicodeScalar(byte)))
            case 0x21...0x3C, 0x3E...0x7E: tokens.append(String(UnicodeScalar(byte)))
            default: tokens.append(String(format: "=%02X", byte))
            }
        }
        // Soft breaks ("=" at the end) keep every line at 76 characters; "=XX" is never split.
        var lines: [String] = []
        var current = ""
        for token in tokens {
            if current.count + token.count > 75 {
                lines.append(current + "=")
                current = ""
            }
            current += token
        }
        lines.append(current)
        return lines.joined(separator: "\r\n")
    }

    // MARK: Answers

    /// "Re: " once, also when the original says "AW:" or "Antw:".
    static func replySubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespaces)
        if trimmed.range(of: #"^(re|aw|antw)\s*:"#, options: [.regularExpression, .caseInsensitive]) != nil { return trimmed }
        return "Re: " + trimmed
    }

    /// "Fwd: " once, also when the original says "WG:".
    static func forwardSubject(_ subject: String) -> String {
        let trimmed = subject.trimmingCharacters(in: .whitespaces)
        if trimmed.range(of: #"^(fwd?|wg)\s*:"#, options: [.regularExpression, .caseInsensitive]) != nil { return trimmed }
        return "Fwd: " + trimmed
    }

    /// The original under a forwarded mail, whole, with its head.
    static func forwarded(_ original: EmailMessage) -> String {
        var lines = ["---------- Weitergeleitete Nachricht ----------"]
        if let from = original.from { lines.append("Von: \(from.display)") }
        lines.append("Datum: \(quoteDateFormatter.string(from: original.date))")
        lines.append("Betreff: \(original.subject)")
        if !original.to.isEmpty { lines.append("An: \(original.to.map(\.display).joined(separator: ", "))") }
        if !original.cc.isEmpty { lines.append("Cc: \(original.cc.map(\.display).joined(separator: ", "))") }
        return lines.joined(separator: "\n") + "\n\n" + original.text
    }

    private static let quoteDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "d. MMMM yyyy 'um' HH:mm"
        return formatter
    }()

    /// The original under the answer, each line behind "> ".
    static func quote(_ original: EmailMessage) -> String {
        let who = original.from?.display ?? "jemand"
        let head = "Am \(quoteDateFormatter.string(from: original.date)) schrieb \(who):"
        let body = original.text.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")
        return head + "\n" + body
    }

    static func withSignature(_ text: String, signature: String) -> String {
        let sign = signature.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sign.isEmpty else { return text }
        return text + "\n\n-- \n" + sign
    }
}
