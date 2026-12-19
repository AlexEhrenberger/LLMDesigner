import Foundation

/// How the module signs in. The secret lives only as long as one conversation with the server.
enum MailAuth: Sendable {
    case password(user: String, password: String)
    case xoauth2(user: String, accessToken: String)

    /// SASL XOAUTH2 (Google, Microsoft): "user=…^Aauth=Bearer …^A^A", base64.
    static func xoauth2Payload(user: String, token: String) -> String {
        Data("user=\(user)\u{1}auth=Bearer \(token)\u{1}\u{1}".utf8).base64EncodedString()
    }
}

/// One value of an IMAP response: an atom (`FETCH`, `BODY[]`, `123`), a string (quoted or a literal with byte
/// count), a parenthesized list or NIL.
indirect enum IMAPValue: Equatable {
    case atom(String)
    case string(Data)
    case list([IMAPValue])
    case nilValue

    var text: String? {
        switch self {
        case .atom(let text): text
        case .string(let data): String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        default: nil
        }
    }

    var data: Data? {
        switch self {
        case .string(let data): data
        case .atom(let text): Data(text.utf8)
        default: nil
        }
    }

    var number: UInt32? { text.flatMap { UInt32($0) } }
    var items: [IMAPValue] { if case .list(let items) = self { items } else { [] } }
}

/// Splits one response (literals included) into values. Brackets in an atom (`BODY[HEADER.FIELDS (FROM)]`) keep
/// their blanks and parentheses.
struct IMAPTokenizer {
    private let bytes: [UInt8]
    private var index = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    static func values(_ bytes: [UInt8]) -> [IMAPValue] {
        var tokenizer = IMAPTokenizer(bytes)
        return tokenizer.parseList(until: nil)
    }

    private mutating func parseList(until close: UInt8?) -> [IMAPValue] {
        var values: [IMAPValue] = []
        while index < bytes.count {
            let byte = bytes[index]
            if byte == 0x20 || byte == 0x0D || byte == 0x0A { index += 1; continue }
            if let close, byte == close { index += 1; return values }
            if byte == 0x29 { index += 1; continue }
            values.append(parseValue())
        }
        return values
    }

    private mutating func parseValue() -> IMAPValue {
        let byte = bytes[index]
        switch byte {
        case 0x28: // (
            index += 1
            return .list(parseList(until: 0x29))
        case 0x22: // "
            index += 1
            var out: [UInt8] = []
            while index < bytes.count, bytes[index] != 0x22 {
                if bytes[index] == 0x5C, index + 1 < bytes.count { index += 1 }
                out.append(bytes[index])
                index += 1
            }
            index += 1
            return .string(Data(out))
        case 0x7B: // {n}CRLF<n bytes>
            var end = index + 1
            while end < bytes.count, bytes[end] != 0x7D { end += 1 }
            let digits = String(bytes: bytes[(index + 1)..<min(end, bytes.count)].filter { $0 != 0x2B }, encoding: .ascii) ?? ""
            let count = Int(digits) ?? 0
            var start = end + 1
            if start < bytes.count, bytes[start] == 0x0D { start += 1 }
            if start < bytes.count, bytes[start] == 0x0A { start += 1 }
            let stop = min(start + count, bytes.count)
            index = stop
            return .string(Data(bytes[min(start, stop)..<stop]))
        default:
            var out: [UInt8] = []
            var depth = 0
            while index < bytes.count {
                let current = bytes[index]
                if current == 0x5B { depth += 1 }
                if current == 0x5D { depth = max(0, depth - 1) }
                // Outside brackets a blank, a parenthesis or a line end ends the atom.
                if depth == 0, current == 0x20 || current == 0x28 || current == 0x29 || current == 0x0D || current == 0x0A { break }
                out.append(current)
                index += 1
            }
            let text = String(bytes: out, encoding: .utf8) ?? String(decoding: out, as: UTF8.self)
            return text.uppercased() == "NIL" ? .nilValue : .atom(text)
        }
    }
}

/// One message as the server gave it.
struct IMAPFetchedMessage: Sendable {
    var uid: UInt32
    var size: Int
    var internalDate: Date?
    var body: Data
    /// Only the header came, because the whole message is larger than allowed.
    var headerOnly: Bool
    /// Read already, here or on the phone (`\Seen`).
    var isSeen = false
}

/// The little of IMAP4rev1 (RFC 3501) the module needs: sign in, look at a folder without changing it (EXAMINE),
/// find new messages by UID, fetch them without marking them read (BODY.PEEK), put a copy into a folder (APPEND).
final class IMAPClient {
    struct Response {
        var untagged: [[UInt8]]
        var status: String
        var text: String
    }

    struct MailboxStatus: Equatable {
        var exists: Int
        var uidValidity: UInt32
        var uidNext: UInt32?
    }

    let connection: MailConnection
    private var counter = 0
    private var host: String { connection.host }

    init(_ connection: MailConnection) {
        self.connection = connection
    }

    // MARK: Conversation

    /// One whole response: a line, and for every literal it announces ("{123}") the counted bytes and the line after.
    private func readResponse() async throws -> [UInt8] {
        var response = try await connection.readLine()
        while let count = Self.trailingLiteral(response) {
            guard count <= EmailFetcher.maxMessageBytes + 1024 * 1024 else {
                throw MailError.unexpected(host: host, reply: "Nachricht größer als erlaubt")
            }
            response += [0x0D, 0x0A]
            response += try await connection.readBytes(count)
            response += try await connection.readLine()
        }
        return response
    }

    static func trailingLiteral(_ line: [UInt8]) -> Int? {
        guard line.last == 0x7D, let open = line.lastIndex(of: 0x7B) else { return nil }
        let digits = line[(open + 1)..<(line.count - 1)].filter { $0 != 0x2B }
        guard !digits.isEmpty, digits.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        return Int(String(bytes: digits, encoding: .ascii) ?? "")
    }

    private static func text(_ bytes: [UInt8]) -> String {
        String(bytes: bytes, encoding: .utf8) ?? String(decoding: bytes, as: UTF8.self)
    }

    /// Sends a command and collects everything up to its tagged answer. A continuation request ("+") gets `answer`,
    /// or an empty line, which ends a failed SASL exchange.
    @discardableResult
    private func command(_ text: String, answer: (() async throws -> Void)? = nil, expectOK: Bool = true, isLogin: Bool = false) async throws -> Response {
        counter += 1
        let tag = "A\(counter)"
        try await connection.write("\(tag) \(text)\r\n")
        var untagged: [[UInt8]] = []
        while true {
            let line = try await readResponse()
            if line.starts(with: Array("\(tag) ".utf8)) {
                let rest = Self.text(Array(line.dropFirst(tag.count + 1)))
                let status = String(rest.prefix { $0 != " " }).uppercased()
                let response = Response(untagged: untagged, status: status, text: rest)
                if expectOK, status != "OK" {
                    let reply = MailError.shortened(rest)
                    throw isLogin ? MailError.authentication(host: host, reply: reply) : MailError.refused(host: host, reply: reply)
                }
                return response
            }
            if line.first == 0x2B { // "+"
                if let answer { try await answer() } else { try await connection.write("\r\n") }
                continue
            }
            if line.starts(with: [0x2A, 0x20]) { // "* "
                let rest = Self.text(Array(line.dropFirst(2)))
                if rest.uppercased().hasPrefix("BYE") {
                    throw MailError.closed(host: host)
                }
                untagged.append(line)
            }
        }
    }

    func greeting() async throws {
        let line = Self.text(try await connection.readLine())
        guard line.hasPrefix("* OK") || line.hasPrefix("* PREAUTH") else {
            throw MailError.unexpected(host: host, reply: MailError.shortened(line))
        }
    }

    func authenticate(_ auth: MailAuth) async throws {
        switch auth {
        case .password(let user, let password):
            guard let user = Self.quoted(user), let password = Self.quoted(password) else {
                throw MailError.unusableCredential("Das Passwort enthält Zeichen, die IMAP nicht als Text übertragen kann. App-Passwörter von Apple und Google bestehen nur aus Buchstaben und Bindestrichen.")
            }
            try await command("LOGIN \(user) \(password)", isLogin: true)
        case .xoauth2(let user, let token):
            try await command("AUTHENTICATE XOAUTH2 \(MailAuth.xoauth2Payload(user: user, token: token))", isLogin: true)
        }
    }

    /// A string as IMAP's quoted form, or nil if it holds what that form can't (line ends, non-ASCII).
    static func quoted(_ text: String) -> String? {
        guard text.unicodeScalars.allSatisfy({ $0.isASCII && $0.value >= 0x20 && $0.value != 0x7F }) else { return nil }
        return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Opens a folder read-only.
    func examine(_ mailbox: String) async throws -> MailboxStatus {
        guard let name = Self.quoted(mailbox) else { throw MailError.unexpected(host: host, reply: "Ordnername") }
        let response = try await command("EXAMINE \(name)")
        var status = MailboxStatus(exists: 0, uidValidity: 0, uidNext: nil)
        for line in response.untagged.map({ Self.text(Array($0.dropFirst(2))) }) {
            if let number = Self.match(line, #"^(\d+) EXISTS"#).flatMap({ Int($0) }) { status.exists = number }
            if let number = Self.match(line, #"\[UIDVALIDITY (\d+)\]"#).flatMap({ UInt32($0) }) { status.uidValidity = number }
            if let number = Self.match(line, #"\[UIDNEXT (\d+)\]"#).flatMap({ UInt32($0) }) { status.uidNext = number }
        }
        return status
    }

    private static func match(_ text: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let found = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              found.numberOfRanges > 1 else { return nil }
        return (text as NSString).substring(with: found.range(at: 1))
    }

    /// UID and size of the messages a FETCH names: "UID 568:*" or a sequence range "951:1000".
    func sizes(_ set: String, byUID: Bool) async throws -> [(uid: UInt32, size: Int)] {
        let response = try await command("\(byUID ? "UID " : "")FETCH \(set) (UID RFC822.SIZE)")
        return response.untagged.compactMap { line in
            guard let items = Self.fetchItems(line) else { return nil }
            guard let uid = items["UID"]?.number else { return nil }
            return (uid, Int(items["RFC822.SIZE"]?.number ?? 0))
        }
    }

    /// The UIDs up to and including `uid`, ascending ("* SEARCH 4 7 9").
    func uids(through uid: UInt32) async throws -> [UInt32] {
        let response = try await command("UID SEARCH UID 1:\(uid)")
        var found: [UInt32] = []
        for line in response.untagged {
            let values = IMAPTokenizer.values(line)
            guard values.count >= 2, values[1].text?.uppercased() == "SEARCH" else { continue }
            found += values.dropFirst(2).compactMap(\.number)
        }
        // "1:n" may name the first message when all are newer than n.
        return found.filter { $0 <= uid }.sorted()
    }

    /// The items of "* 12 FETCH (UID 568 RFC822.SIZE 4567 …)", by name.
    static func fetchItems(_ line: [UInt8]) -> [String: IMAPValue]? {
        let values = IMAPTokenizer.values(line)
        guard values.count >= 4, values[2].text?.uppercased() == "FETCH" else { return nil }
        let list = values[3].items
        var items: [String: IMAPValue] = [:]
        var index = 0
        while index + 1 < list.count {
            if let key = list[index].text?.uppercased() { items[key] = list[index + 1] }
            index += 2
        }
        return items
    }

    /// One whole message, left unread on the server; for one larger than `maxBytes` only its header.
    func fetch(uid: UInt32, size: Int, maxBytes: Int) async throws -> IMAPFetchedMessage? {
        let headerOnly = size > maxBytes
        let part = headerOnly ? "BODY.PEEK[HEADER]" : "BODY.PEEK[]"
        let response = try await command("UID FETCH \(uid) (UID RFC822.SIZE INTERNALDATE FLAGS \(part))")
        for line in response.untagged {
            guard let items = Self.fetchItems(line), items["UID"]?.number == uid else { continue }
            let body = items.first { $0.key.hasPrefix("BODY[") }?.value.data
            guard let body else { continue }
            return IMAPFetchedMessage(uid: uid, size: Int(items["RFC822.SIZE"]?.number ?? UInt32(size)),
                                      internalDate: MIME.internalDate(items["INTERNALDATE"]?.text), body: body, headerOnly: headerOnly,
                                      isSeen: (items["FLAGS"]?.items ?? []).contains { $0.text?.lowercased() == "\\seen" })
        }
        return nil
    }

    /// The folder with the given special use (RFC 6154), e.g. `\Sent`.
    func folder(withUse use: String) async throws -> String? {
        let response = try await command("LIST \"\" \"*\"")
        for line in response.untagged {
            let values = IMAPTokenizer.values(line)
            // "* LIST (\HasNoChildren \Sent) "/" "Sent Messages"
            guard values.count >= 5, values[1].text?.uppercased() == "LIST" else { continue }
            let flags = values[2].items.compactMap(\.text).map { $0.lowercased() }
            if flags.contains(use.lowercased()) { return values[4].text }
        }
        return nil
    }

    /// Puts a message into a folder, marked as read.
    func append(_ message: Data, to mailbox: String) async throws {
        guard let name = Self.quoted(mailbox) else { throw MailError.unexpected(host: host, reply: "Ordnername") }
        let connection = connection
        try await command("APPEND \(name) (\\Seen) {\(message.count)}", answer: {
            try await connection.write(message)
            try await connection.write("\r\n")
        })
    }

    func logout() async {
        _ = try? await command("LOGOUT", expectOK: false)
    }
}

/// Fetching the new mails of one account's inbox: from the UID after the last one seen, at most `limit` messages and
/// about `maxBatchBytes` per run; what is left comes with the next run. The first run of an account (or a folder
/// the server numbered anew) takes only the newest `limit` messages, not years of mail.
enum EmailFetcher {
    static let maxMessageBytes = 25 * 1024 * 1024
    static let maxBatchBytes = 64 * 1024 * 1024
    static let defaultLimit = 50

    struct Result: Sendable {
        var messages: [IMAPFetchedMessage]
        var sync: EmailFolderSync
        /// New messages left on the server for the next run.
        var remaining: Int
    }

    static func fetch(endpoint: MailEndpoint, auth: MailAuth, folder: String, known: EmailFolderSync?, limit: Int,
                      transport factory: MailTransportFactory) async throws -> Result {
        let transport = try await factory(endpoint)
        let connection = MailConnection(transport, host: endpoint.host)
        defer { connection.close() }
        let imap = IMAPClient(connection)
        try await imap.greeting()
        try await imap.authenticate(auth)
        let status = try await imap.examine(folder)

        var candidates: [(uid: UInt32, size: Int)]
        if let known, known.uidValidity == status.uidValidity, known.uidValidity != 0 {
            // "n:*" also names the highest message when none is newer than n; those are filtered out.
            candidates = status.exists == 0 ? [] : try await imap.sizes("\(known.lastUID + 1):*", byUID: true).filter { $0.uid > known.lastUID }
            candidates.sort { $0.uid < $1.uid }
        } else {
            let first = max(1, status.exists - limit + 1)
            candidates = status.exists == 0 ? [] : try await imap.sizes("\(first):\(status.exists)", byUID: false)
            candidates.sort { $0.uid < $1.uid }
        }

        var messages: [IMAPFetchedMessage] = []
        var bytes = 0
        var lastUID = known?.uidValidity == status.uidValidity ? (known?.lastUID ?? 0) : 0
        for candidate in candidates.prefix(limit) {
            if bytes > maxBatchBytes { break }
            if let message = try await imap.fetch(uid: candidate.uid, size: candidate.size, maxBytes: maxMessageBytes) {
                messages.append(message)
                bytes += message.body.count
            }
            lastUID = max(lastUID, candidate.uid)
        }
        // On the first run everything older than the newest message counts as seen.
        if known?.uidValidity != status.uidValidity, candidates.isEmpty, let next = status.uidNext, next > 0 {
            lastUID = next - 1
        }
        await imap.logout()
        let remaining = candidates.filter { $0.uid > lastUID }.count
        return Result(messages: messages, sync: EmailFolderSync(uidValidity: status.uidValidity, lastUID: lastUID), remaining: remaining)
    }

    /// The `limit` mails before the oldest one here, for the inbox's "Ältere laden". The marks for new mails stay as
    /// they are.
    static func fetchOlder(endpoint: MailEndpoint, auth: MailAuth, folder: String, before uid: UInt32, uidValidity: UInt32, limit: Int,
                           transport factory: MailTransportFactory) async throws -> Result {
        let transport = try await factory(endpoint)
        let connection = MailConnection(transport, host: endpoint.host)
        defer { connection.close() }
        let imap = IMAPClient(connection)
        try await imap.greeting()
        try await imap.authenticate(auth)
        let status = try await imap.examine(folder)
        guard status.uidValidity == uidValidity else {
            throw MailError.refused(host: endpoint.host, reply: "Der Server hat den Ordner neu nummeriert. Bitte zuerst neue Mails abholen.")
        }
        let older = uid > 1 && status.exists > 0 ? try await imap.uids(through: uid - 1) : []
        var messages: [IMAPFetchedMessage] = []
        var bytes = 0
        var taken = 0
        for candidate in older.suffix(max(1, limit)).reversed() {
            if bytes > maxBatchBytes { break }
            taken += 1
            guard let size = try await imap.sizes("\(candidate)", byUID: true).first?.size,
                  let message = try await imap.fetch(uid: candidate, size: size, maxBytes: maxMessageBytes) else { continue }
            messages.append(message)
            bytes += message.body.count
        }
        await imap.logout()
        return Result(messages: messages, sync: EmailFolderSync(uidValidity: uidValidity, lastUID: 0), remaining: older.count - taken)
    }

    /// Signs in and leaves again: whether the credentials work.
    static func check(endpoint: MailEndpoint, auth: MailAuth, transport factory: MailTransportFactory) async throws {
        let transport = try await factory(endpoint)
        let connection = MailConnection(transport, host: endpoint.host)
        defer { connection.close() }
        let imap = IMAPClient(connection)
        try await imap.greeting()
        try await imap.authenticate(auth)
        await imap.logout()
    }

    /// Files a sent message in the folder the server marks as `\Sent`.
    static func fileSent(_ message: Data, endpoint: MailEndpoint, auth: MailAuth, transport factory: MailTransportFactory) async throws {
        let transport = try await factory(endpoint)
        let connection = MailConnection(transport, host: endpoint.host)
        defer { connection.close() }
        let imap = IMAPClient(connection)
        try await imap.greeting()
        try await imap.authenticate(auth)
        let folder = try await imap.folder(withUse: "\\Sent") ?? "Sent Messages"
        try await imap.append(message, to: folder)
        await imap.logout()
    }
}
