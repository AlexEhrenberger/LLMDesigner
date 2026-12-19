import Foundation
@testable import LLMDesigner

/// A mail provider in memory: one inbox, the folders APPEND wrote to, and what came in over SMTP. Every connection
/// gets a scripted IMAP or SMTP conversation of its own, so the module's real clients run end to end and no test
/// reaches the network.
final class FakeMailProvider: @unchecked Sendable {
    struct Mail {
        var uid: UInt32
        var data: Data
        var internalDate: String
        /// What the server says the size is; larger than the data to try a mail too large to fetch.
        var reportedSize: Int?
        var isSeen = false
    }

    struct Delivery {
        var from: String
        var recipients: [String]
        var data: Data
    }

    private let lock = NSLock()
    private var _inbox: [Mail] = []
    private var _appended: [(folder: String, data: Data)] = []
    private var _deliveries: [Delivery] = []
    private var _imapLines: [String] = []
    private var _smtpLines: [String] = []
    private var _hosts: [String] = []
    private var _nextUID: UInt32 = 100

    /// The login IMAP and SMTP accept.
    let user: String
    let password: String
    /// The XOAUTH2 token they accept instead, for Outlook.
    var accessToken: String?
    var uidValidity: UInt32 = 41
    var sentFolder = "Sent Messages"
    /// A recipient the SMTP server refuses (550).
    var refusedRecipient: String?

    init(user: String, password: String) {
        self.user = user
        self.password = password
    }

    @discardableResult
    func deliverToInbox(_ text: String, internalDate: String = "03-Dec-2026 09:15:00 +0100", reportedSize: Int? = nil, isSeen: Bool = false) -> UInt32 {
        let crlf = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        return lock.withLock {
            _nextUID += 1
            _inbox.append(Mail(uid: _nextUID, data: Data(crlf.utf8), internalDate: internalDate, reportedSize: reportedSize, isSeen: isSeen))
            return _nextUID
        }
    }

    var inbox: [Mail] { lock.withLock { _inbox } }
    var appended: [(folder: String, data: Data)] { lock.withLock { _appended } }
    var deliveries: [Delivery] { lock.withLock { _deliveries } }
    var imapLines: [String] { lock.withLock { _imapLines } }
    var smtpLines: [String] { lock.withLock { _smtpLines } }
    /// Every host a connection went to, in order.
    var hosts: [String] { lock.withLock { _hosts } }

    fileprivate func record(imap line: String) { lock.withLock { _imapLines.append(line) } }
    fileprivate func record(smtp line: String) { lock.withLock { _smtpLines.append(line) } }
    fileprivate func append(_ data: Data, to folder: String) { lock.withLock { _appended.append((folder, data)) } }
    fileprivate func deliver(_ delivery: Delivery) { lock.withLock { _deliveries.append(delivery) } }

    var factory: MailTransportFactory {
        { [self] endpoint in
            lock.withLock { _hosts.append(endpoint.host) }
            if endpoint.host.hasPrefix("smtp") {
                return FakeSMTPSession(provider: self, implicitTLS: endpoint.security == .tls)
            }
            return FakeIMAPSession(provider: self)
        }
    }
}

/// The byte stream both conversations share: the client's bytes go in as lines (or counted bytes, for an IMAP
/// literal), the answers wait until the client reads them. The client always writes before it reads, so an empty
/// queue means the server has nothing more to say, and the connection counts as closed.
class FakeMailSession: MailTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var outgoing: [UInt8] = []
    private var incoming: [UInt8] = []
    /// Bytes of an IMAP literal still to come.
    var pendingLiteral = 0
    private(set) var secured: Bool

    init(secured: Bool) {
        self.secured = secured
    }

    /// Called with the lock held: only from `line` and `literal`, or before the session is handed out.
    func write(_ text: String) {
        outgoing += Array(text.utf8)
    }

    func line(_ text: String) {}
    func literal(_ data: Data) {}

    func receive() async throws -> Data {
        let data: [UInt8]? = lock.withLock {
            guard !outgoing.isEmpty else { return nil }
            defer { outgoing.removeAll() }
            return outgoing
        }
        guard let data else { throw MailError.closed(host: "fake") }
        return Data(data)
    }

    func send(_ data: Data) async throws {
        lock.withLock {
            incoming += Array(data)
            process()
        }
    }

    private func process() {
        while true {
            if pendingLiteral > 0 {
                guard incoming.count >= pendingLiteral else { return }
                let chunk = Data(incoming.prefix(pendingLiteral))
                incoming.removeFirst(pendingLiteral)
                pendingLiteral = 0
                literal(chunk)
                continue
            }
            guard let newline = incoming.firstIndex(of: 0x0A) else { return }
            var end = newline
            if end > 0, incoming[end - 1] == 0x0D { end -= 1 }
            let text = String(decoding: incoming[0..<end], as: UTF8.self)
            incoming.removeFirst(newline + 1)
            line(text)
        }
    }

    func startTLS() async throws {
        lock.withLock { secured = true }
    }

    func close() {}
}

/// IMAP4rev1 as far as the module speaks it: LOGIN, AUTHENTICATE XOAUTH2, EXAMINE, FETCH and UID FETCH, UID SEARCH,
/// LIST, APPEND, LOGOUT. Anything that would change the mailbox (SELECT, STORE, EXPUNGE) is answered with BAD.
final class FakeIMAPSession: FakeMailSession, @unchecked Sendable {
    private let provider: FakeMailProvider
    private var signedIn = false
    private var appending: (tag: String, folder: String)?
    private var appendedData: Data?

    init(provider: FakeMailProvider) {
        self.provider = provider
        super.init(secured: true)
        write("* OK [CAPABILITY IMAP4rev1 AUTH=PLAIN AUTH=XOAUTH2] Fake IMAP ready\r\n")
    }

    override func line(_ text: String) {
        if let open = appending, text.isEmpty {
            // The empty line after the literal ends APPEND.
            if let data = appendedData { provider.append(data, to: open.folder) }
            appending = nil
            appendedData = nil
            write("\(open.tag) OK [APPENDUID \(provider.uidValidity) 9001] APPEND completed\r\n")
            return
        }
        provider.record(imap: text)
        guard let space = text.firstIndex(of: " ") else { return write("* BAD missing tag\r\n") }
        let tag = String(text[..<space])
        let command = String(text[text.index(after: space)...])
        let upper = command.uppercased()

        if upper.hasPrefix("LOGIN ") {
            let values = IMAPTokenizer.values(Array(command.utf8))
            if values.count == 3, values[1].text == provider.user, values[2].text == provider.password {
                signedIn = true
                write("\(tag) OK LOGIN completed\r\n")
            } else {
                write("\(tag) NO [AUTHENTICATIONFAILED] Invalid credentials (Failure)\r\n")
            }
        } else if upper.hasPrefix("AUTHENTICATE XOAUTH2 ") {
            let payload = String(command.dropFirst("AUTHENTICATE XOAUTH2 ".count))
            let decoded = Data(base64Encoded: payload).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if let token = provider.accessToken, decoded == "user=\(provider.user)\u{1}auth=Bearer \(token)\u{1}\u{1}" {
                signedIn = true
                write("\(tag) OK AUTHENTICATE completed\r\n")
            } else {
                write("\(tag) NO AUTHENTICATE failed.\r\n")
            }
        } else if upper == "LOGOUT" {
            write("* BYE Fake IMAP logging out\r\n\(tag) OK LOGOUT completed\r\n")
        } else if !signedIn {
            write("\(tag) BAD Not authenticated\r\n")
        } else if upper.hasPrefix("EXAMINE ") {
            let mails = provider.inbox
            write("* FLAGS (\\Answered \\Flagged \\Deleted \\Seen \\Draft)\r\n* \(mails.count) EXISTS\r\n* 0 RECENT\r\n"
                  + "* OK [UIDVALIDITY \(provider.uidValidity)] UIDs valid\r\n* OK [UIDNEXT \((mails.last?.uid ?? 100) + 1)] Predicted next UID\r\n"
                  + "\(tag) OK [READ-ONLY] EXAMINE completed\r\n")
        } else if upper.hasPrefix("FETCH ") || upper.hasPrefix("UID FETCH ") {
            fetch(tag: tag, command: command, byUID: upper.hasPrefix("UID "))
        } else if upper.hasPrefix("UID SEARCH UID 1:"), let last = UInt32(upper.dropFirst("UID SEARCH UID 1:".count)) {
            let found = provider.inbox.map(\.uid).filter { $0 <= last }.map(String.init)
            write("* SEARCH" + found.map { " " + $0 }.joined() + "\r\n\(tag) OK SEARCH completed\r\n")
        } else if upper.hasPrefix("LIST ") {
            write("* LIST (\\HasNoChildren) \"/\" \"INBOX\"\r\n* LIST (\\HasNoChildren \\Sent) \"/\" \"\(provider.sentFolder)\"\r\n\(tag) OK LIST completed\r\n")
        } else if upper.hasPrefix("APPEND "), let match = command.firstMatch(of: #/APPEND "([^"]*)" \([^)]*\) \{(\d+)\}/#), let count = Int(match.2) {
            appending = (tag, String(match.1))
            pendingLiteral = count
            write("+ Ready for literal data\r\n")
        } else {
            write("\(tag) BAD Command not allowed here\r\n")
        }
    }

    override func literal(_ data: Data) {
        appendedData = data
    }

    /// "FETCH 1:3 (UID RFC822.SIZE)", "UID FETCH 105:* (UID RFC822.SIZE)", "UID FETCH 105 (… BODY.PEEK[])".
    private func fetch(tag: String, command: String, byUID: Bool) {
        let parts = command.split(separator: " ", maxSplits: byUID ? 3 : 2).map(String.init)
        let set = parts[byUID ? 2 : 1]
        let items = parts.last?.uppercased() ?? ""
        let mails = provider.inbox
        let bounds = set.split(separator: ":").map(String.init)
        var chosen: [(sequence: Int, mail: FakeMailProvider.Mail)] = []
        for (index, mail) in mails.enumerated() {
            let key = byUID ? Int(mail.uid) : index + 1
            let low = Int(bounds[0]) ?? 0
            let high = bounds.count > 1 ? (bounds[1] == "*" ? Int.max : Int(bounds[1]) ?? 0) : low
            if key >= low, key <= high { chosen.append((index + 1, mail)) }
        }
        // RFC 3501: "n:*" names the last message also when n lies beyond it.
        if chosen.isEmpty, bounds.last == "*", let last = mails.last { chosen = [(mails.count, last)] }
        for (sequence, mail) in chosen {
            let size = mail.reportedSize ?? mail.data.count
            var head = "* \(sequence) FETCH (UID \(mail.uid) RFC822.SIZE \(size)"
            if items.contains("INTERNALDATE") { head += " INTERNALDATE \"\(mail.internalDate)\"" }
            if items.contains("FLAGS") { head += mail.isSeen ? " FLAGS (\\Seen)" : " FLAGS ()" }
            if items.contains("BODY.PEEK[HEADER]") {
                let text = String(decoding: mail.data, as: UTF8.self)
                let header = text.components(separatedBy: "\r\n\r\n").first.map { $0 + "\r\n\r\n" } ?? text
                write(head + " BODY[HEADER] {\(header.utf8.count)}\r\n" + header + ")\r\n")
            } else if items.contains("BODY.PEEK[]") {
                write(head + " BODY[] {\(mail.data.count)}\r\n" + String(decoding: mail.data, as: UTF8.self) + ")\r\n")
            } else {
                write(head + ")\r\n")
            }
        }
        write("\(tag) OK FETCH completed\r\n")
    }
}

/// SMTP as the providers speak it: greeting, EHLO, STARTTLS where the port needs it, AUTH PLAIN or XOAUTH2 (only once
/// the connection is secured), MAIL, RCPT, DATA, QUIT.
final class FakeSMTPSession: FakeMailSession, @unchecked Sendable {
    private let provider: FakeMailProvider
    private var signedIn = false
    private var failedXOAUTH = false
    private var sender: String?
    private var recipients: [String] = []
    private var dataLines: [String]?

    init(provider: FakeMailProvider, implicitTLS: Bool) {
        self.provider = provider
        super.init(secured: implicitTLS)
        write("220 fake.smtp ESMTP ready\r\n")
    }

    private func address(_ text: String) -> String {
        guard let open = text.firstIndex(of: "<"), let close = text.lastIndex(of: ">"), open < close else { return "" }
        return String(text[text.index(after: open)..<close])
    }

    override func line(_ text: String) {
        if var lines = dataLines {
            if text == "." {
                // Dot-stuffing undone, as a server does.
                let body = lines.map { $0.hasPrefix("..") ? String($0.dropFirst()) : $0 }.joined(separator: "\r\n") + "\r\n"
                provider.deliver(FakeMailProvider.Delivery(from: sender ?? "", recipients: recipients, data: Data(body.utf8)))
                dataLines = nil
                sender = nil
                recipients = []
                write("250 2.0.0 OK queued\r\n")
            } else {
                lines.append(text)
                dataLines = lines
            }
            return
        }
        provider.record(smtp: text)
        let upper = text.uppercased()
        if upper.hasPrefix("EHLO ") {
            write("250-fake.smtp at your service\r\n250-SIZE 35882577\r\n" + (secured ? "" : "250-STARTTLS\r\n") + "250 AUTH PLAIN XOAUTH2\r\n")
        } else if upper == "STARTTLS" {
            write("220 2.0.0 Ready to start TLS\r\n")
        } else if upper.hasPrefix("AUTH ") && !secured {
            write("530 5.7.0 Must issue a STARTTLS command first\r\n")
        } else if upper.hasPrefix("AUTH PLAIN ") {
            let decoded = Data(base64Encoded: String(text.dropFirst("AUTH PLAIN ".count))).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if decoded == "\0\(provider.user)\0\(provider.password)" {
                signedIn = true
                write("235 2.7.0 Accepted\r\n")
            } else {
                write("535 5.7.8 Username and Password not accepted\r\n")
            }
        } else if upper.hasPrefix("AUTH XOAUTH2 ") {
            let decoded = Data(base64Encoded: String(text.dropFirst("AUTH XOAUTH2 ".count))).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if let token = provider.accessToken, decoded == "user=\(provider.user)\u{1}auth=Bearer \(token)\u{1}\u{1}" {
                signedIn = true
                write("235 2.7.0 Authentication successful\r\n")
            } else {
                failedXOAUTH = true
                write("334 eyJzdGF0dXMiOiI0MDEifQ==\r\n")
            }
        } else if text.isEmpty, failedXOAUTH {
            failedXOAUTH = false
            write("535 5.7.3 Authentication unsuccessful\r\n")
        } else if upper.hasPrefix("MAIL FROM:") {
            guard signedIn else { return write("530 5.7.0 Authentication required\r\n") }
            sender = address(text)
            recipients = []
            write("250 2.1.0 OK\r\n")
        } else if upper.hasPrefix("RCPT TO:") {
            let recipient = address(text)
            if recipient == provider.refusedRecipient {
                write("550 5.1.1 The email account that you tried to reach does not exist\r\n")
            } else {
                recipients.append(recipient)
                write("250 2.1.5 OK\r\n")
            }
        } else if upper == "DATA" {
            guard !recipients.isEmpty else { return write("554 5.5.1 No valid recipients\r\n") }
            dataLines = []
            write("354 Go ahead\r\n")
        } else if upper == "QUIT" {
            write("221 2.0.0 closing connection\r\n")
        } else {
            write("502 5.5.1 Unrecognized command\r\n")
        }
    }
}
