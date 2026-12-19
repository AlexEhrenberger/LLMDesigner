import Foundation

/// Where an account gets its mails. Gmail, Outlook and iCloud speak IMAP (receive) and SMTP (send); only the way of
/// signing in differs: iCloud and Gmail take an app password, Microsoft takes nothing but OAuth2 since September 2024.
/// `appleMail` goes through the program Apple Mail, which is signed in already: the way to a university's or a
/// company's Exchange mailbox, whose administrators rarely admit other programs.
enum EmailProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case gmail, appleMail = "applemail", outlook, icloud

    var id: String { rawValue }

    var label: String {
        switch self {
        case .icloud: "iCloud-Mail"
        case .gmail: "Gmail"
        case .outlook: "Outlook / Exchange"
        case .appleMail: "Apple Mail"
        }
    }

    var symbol: String {
        switch self {
        case .icloud: "icloud"
        case .gmail: "envelope"
        case .outlook: "envelope.badge"
        case .appleMail: "envelope.open"
        }
    }

    /// Goes through the program Apple Mail instead of speaking to a server.
    var usesAppleMail: Bool { self == .appleMail }

    /// The name of the other side in error messages of Apple Mail's accounts.
    static let appleMailHost = "Apple Mail"

    var imap: MailEndpoint {
        switch self {
        case .appleMail: MailEndpoint(host: Self.appleMailHost, port: 0, security: .tls)
        case .icloud: MailEndpoint(host: "imap.mail.me.com", port: 993, security: .tls)
        case .gmail: MailEndpoint(host: "imap.gmail.com", port: 993, security: .tls)
        case .outlook: MailEndpoint(host: "outlook.office365.com", port: 993, security: .tls)
        }
    }

    /// iCloud and Outlook only offer port 587 with STARTTLS; Gmail also speaks TLS from the first byte on 465.
    var smtp: MailEndpoint {
        switch self {
        case .appleMail: MailEndpoint(host: Self.appleMailHost, port: 0, security: .tls)
        case .icloud: MailEndpoint(host: "smtp.mail.me.com", port: 587, security: .startTLS)
        case .gmail: MailEndpoint(host: "smtp.gmail.com", port: 465, security: .tls)
        case .outlook: MailEndpoint(host: "smtp-mail.outlook.com", port: 587, security: .startTLS)
        }
    }

    var usesOAuth: Bool { self == .outlook }

    /// Gmail and Outlook put what goes out over SMTP in the sent folder themselves; iCloud leaves that to the client,
    /// so the module files a copy there with IMAP APPEND.
    var filesSentCopy: Bool { self != .icloud }

    /// Where the person makes an app password (iCloud, Gmail), registers the app (Outlook) or adds a mailbox to Apple
    /// Mail (the Internet Accounts in the System Settings).
    var setupURL: URL {
        switch self {
        case .appleMail: URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!
        case .icloud: URL(string: "https://account.apple.com/account/manage")!
        case .gmail: URL(string: "https://myaccount.google.com/apppasswords")!
        case .outlook: URL(string: "https://entra.microsoft.com/#view/Microsoft_AAD_RegisteredApps/ApplicationsListBlade")!
        }
    }

    var setupHint: String {
        switch self {
        case .appleMail:
            "Nimmt ein Postfach, das im Programm Apple Mail schon eingerichtet ist – der einfachste Weg zu einem Exchange-Postfach einer Hochschule oder Firma. Ein Passwort braucht LLM Designer nicht; macOS fragt einmal, ob es Apple Mail steuern darf."
        case .icloud:
            "iCloud nimmt für andere Programme nur ein App-Passwort: account.apple.com → Anmelden und Sicherheit → App-spezifische Passwörter. Dafür muss die Zwei-Faktor-Authentifizierung an sein."
        case .gmail:
            "Gmail nimmt für andere Programme nur ein App-Passwort: myaccount.google.com/apppasswords. Dafür muss die Bestätigung in zwei Schritten an sein."
        case .outlook:
            "Microsoft nimmt keine Passwörter mehr an, nur eine Anmeldung im Browser. Hochschulen und Firmen lassen dabei meist nur freigegebene Programme zu; für solche Postfächer ist „Apple Mail“ der einfachere Weg. Für die direkte Anmeldung braucht die App eine eigene Client-ID aus Microsoft Entra (App-Registrierung, Plattform „iOS/macOS“ mit der Bundle-ID \(MicrosoftOAuth.bundleID))."
        }
    }

    /// The provider an address most likely belongs to, for a new account.
    static func guess(for address: String) -> EmailProvider? {
        let domain = address.split(separator: "@").last.map { $0.lowercased() } ?? ""
        switch domain {
        case "icloud.com", "me.com", "mac.com": return .icloud
        case "gmail.com", "googlemail.com": return .gmail
        case "outlook.com", "outlook.de", "hotmail.com", "hotmail.de", "live.com", "live.de", "msn.com": return .outlook
        default: return nil
        }
    }
}

/// Where a mail server listens and how the connection is secured. There is no plain connection: every byte of a login
/// travels encrypted.
struct MailEndpoint: Hashable, Sendable {
    enum Security: Hashable, Sendable {
        /// TLS from the first byte (IMAP 993, SMTP 465).
        case tls
        /// Plain greeting, then `STARTTLS` before anything else is said (SMTP 587).
        case startTLS
    }

    var host: String
    var port: Int
    var security: Security
}

// MARK: - Addresses

/// One mailbox: "Mara Beispiel <mara@beispiel.de>". Stored and shown as that one line.
struct EmailAddress: Hashable, Sendable, Codable {
    var name: String
    var address: String

    init(name: String = "", address: String) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "Mara Beispiel <mara@beispiel.de>", or the bare address without a name. A name with characters that mean
    /// something in a header is quoted.
    var display: String {
        guard !name.isEmpty else { return address }
        let special = CharacterSet(charactersIn: "()<>[]:;@\\,.\"")
        let shown = name.unicodeScalars.contains(where: special.contains)
            ? "\"" + name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
            : name
        return "\(shown) <\(address)>"
    }

    var domain: String { address.split(separator: "@").last.map(String.init) ?? "" }

    /// Good enough to hand to a mail server: one "@", something on both sides, a dot in the domain, and nothing that
    /// could end a header line or the SMTP command it goes into.
    var isValid: Bool {
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasPrefix("."), !parts[1].hasSuffix(".") else { return false }
        let forbidden = CharacterSet.whitespacesAndNewlines.union(.controlCharacters).union(CharacterSet(charactersIn: "<>()[],;:\"\\"))
        return address.unicodeScalars.allSatisfy { !forbidden.contains($0) }
    }

    func sameMailbox(as other: EmailAddress) -> Bool {
        address.caseInsensitiveCompare(other.address) == .orderedSame
    }

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = EmailAddress.parseList(text).first ?? EmailAddress(address: text)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(display)
    }

    /// A list as it stands in a header or as a person types it: "Mara <mara@x.de>, "Beispiel, Tom" <tom@y.de>,
    /// eva@z.de". Groups ("Team: a@x.de, b@x.de;") give their members; an empty group ("undisclosed-recipients:;")
    /// gives nothing. Encoded words in names are decoded.
    static func parseList(_ text: String) -> [EmailAddress] {
        var result: [EmailAddress] = []
        var current = ""
        var quoted = false, escaped = false
        var angle = 0, comment = 0
        func flush() {
            if let address = single(current) { result.append(address) }
            current = ""
        }
        for character in text {
            if escaped { current.append(character); escaped = false; continue }
            switch character {
            case "\\" where quoted: escaped = true; current.append(character)
            case "\"" where comment == 0: quoted.toggle(); current.append(character)
            case "(" where !quoted: comment += 1; current.append(character)
            case ")" where !quoted && comment > 0: comment -= 1; current.append(character)
            case "<" where !quoted && comment == 0: angle += 1; current.append(character)
            case ">" where !quoted && comment == 0 && angle > 0: angle -= 1; current.append(character)
            // The name of a group ends at its colon; its members follow.
            case ":" where !quoted && comment == 0 && angle == 0: current = ""
            case ",", ";":
                if quoted || comment > 0 || angle > 0 { current.append(character) } else { flush() }
            default: current.append(character)
            }
        }
        flush()
        return result
    }

    /// One address: "Name <a@b>", "a@b (Name)" or "a@b".
    private static func single(_ raw: String) -> EmailAddress? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let open = text.lastIndex(of: "<"), let close = text[open...].firstIndex(of: ">") {
            let address = String(text[text.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            guard address.contains("@") else { return nil }
            return EmailAddress(name: unquote(String(text[..<open])), address: address)
        }
        var address = text
        var name = ""
        if let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close {
            name = String(text[text.index(after: open)..<close])
            address = String(text[..<open]) + String(text[text.index(after: close)...])
        }
        address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@"), !address.contains(" ") else { return nil }
        return EmailAddress(name: MIME.decodeEncodedWords(name), address: address)
    }

    private static func unquote(_ name: String) -> String {
        var text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") {
            text = String(text.dropFirst().dropLast())
            text = text.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
        }
        return MIME.decodeEncodedWords(text)
    }
}

// MARK: - Account

/// What the server last told about one of its folders. A new `uidValidity` means the server numbered the folder anew:
/// the numbers seen so far no longer mean anything.
struct EmailFolderSync: Codable, Hashable, Sendable {
    var uidValidity: UInt32
    var lastUID: UInt32

    private enum CodingKeys: String, CodingKey { case uidValidity, letzteUID }

    init(uidValidity: UInt32, lastUID: UInt32) {
        self.uidValidity = uidValidity
        self.lastUID = lastUID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uidValidity = c.soft(.uidValidity, 0)
        lastUID = c.soft(.letzteUID, 0)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(uidValidity, forKey: .uidValidity)
        try c.encode(lastUID, forKey: .letzteUID)
    }
}

/// One mailbox at a provider. It holds no secret: the app password or the Microsoft refresh token lies in the
/// keychain under the account's id (`EmailCredentialStore`).
struct EmailAccount: StoredRecord {
    var id = UUID()
    /// What the person calls it ("Privat"); empty shows the address.
    var name = ""
    var provider: EmailProvider
    var address: String
    /// The name in the From line of mails sent from here.
    var senderName = ""
    /// The login, when it isn't the address.
    var userName = ""
    /// Outlook: the application (client) ID of the person's own registration in Microsoft Entra.
    var clientID = ""
    /// Outlook: which accounts the registration takes; "common" takes personal and work accounts.
    var tenant = ""
    /// Apple Mail: the id of the account inside that program.
    var mailAccountID = ""
    /// Put under every mail sent from here, after "-- ".
    var signature = ""
    /// Per server folder (`INBOX`).
    var sync: [String: EmailFolderSync] = [:]
    var lastFetch: Date?
    var createdAt = Date()
    var updatedAt = Date()

    static let inbox = "INBOX"
    static let defaultTenant = "common"

    init(provider: EmailProvider, address: String) {
        self.provider = provider
        self.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var displayName: String { name.isEmpty ? address : name }
    var loginName: String { userName.isEmpty ? address : userName }
    /// Personal Microsoft mailboxes and those of a company or university send over different servers.
    var smtp: MailEndpoint {
        guard provider == .outlook, EmailProvider.guess(for: address) != .outlook else { return provider.smtp }
        return MailEndpoint(host: "smtp.office365.com", port: 587, security: .startTLS)
    }
    var tenantOrDefault: String { tenant.isEmpty ? Self.defaultTenant : tenant }
    var sender: EmailAddress { EmailAddress(name: senderName, address: address) }

    private enum CodingKeys: String, CodingKey {
        case id, name, anbieter, adresse, absender, benutzer, clientID, mandant, mailKonto, signatur, abgleich, abgeholt, erstellt, geaendert
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = c.soft(.name, "")
        provider = c.soft(.anbieter, .icloud)
        address = c.soft(.adresse, "")
        senderName = c.soft(.absender, "")
        userName = c.soft(.benutzer, "")
        clientID = c.soft(.clientID, "")
        tenant = c.soft(.mandant, "")
        mailAccountID = c.soft(.mailKonto, "")
        signature = c.soft(.signatur, "")
        sync = c.soft(.abgleich, [:])
        lastFetch = c.soft(.abgeholt, nil)
        createdAt = c.soft(.erstellt, Date())
        updatedAt = c.soft(.geaendert, createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        if !name.isEmpty { try c.encode(name, forKey: .name) }
        try c.encode(provider, forKey: .anbieter)
        try c.encode(address, forKey: .adresse)
        if !senderName.isEmpty { try c.encode(senderName, forKey: .absender) }
        if !userName.isEmpty { try c.encode(userName, forKey: .benutzer) }
        if !clientID.isEmpty { try c.encode(clientID, forKey: .clientID) }
        if !tenant.isEmpty { try c.encode(tenant, forKey: .mandant) }
        if !mailAccountID.isEmpty { try c.encode(mailAccountID, forKey: .mailKonto) }
        if !signature.isEmpty { try c.encode(signature, forKey: .signatur) }
        if !sync.isEmpty { try c.encode(sync, forKey: .abgleich) }
        try c.encodeIfPresent(lastFetch, forKey: .abgeholt)
        try c.encode(createdAt, forKey: .erstellt)
        try c.encode(updatedAt, forKey: .geaendert)
    }
}

// MARK: - Message

struct EmailAttachmentInfo: Codable, Hashable, Sendable {
    var name: String
    var type: String
    var size: Int

    private enum CodingKeys: String, CodingKey { case name, typ, groesse }

    init(name: String, type: String, size: Int) {
        self.name = name
        self.type = type
        self.size = size
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.soft(.name, "")
        type = c.soft(.typ, "application/octet-stream")
        size = c.soft(.groesse, 0)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .typ)
        try c.encode(size, forKey: .groesse)
    }
}

/// One mail in the library: what the server delivered (`eingang`), what went out from here (`ausgang`) or what is still
/// being written (`entwurf`, also by an agent; it leaves only with the person's yes, see `EmailSendGate`). The
/// message as it came over the wire lies next to it as `<id>.eml`; this record holds what is needed to list, read
/// and answer it. Everything in an incoming mail was written by someone else.
struct EmailMessage: StoredRecord {
    enum Direction: String, Codable, Sendable, CaseIterable {
        case incoming = "eingang", outgoing = "ausgang", draft = "entwurf"
    }

    var id = UUID()
    var accountID: UUID
    var direction: Direction
    /// The server folder it came from (`INBOX`), or `Gesendet` for mails sent from here.
    var folder: String
    var uid: UInt32?
    var uidValidity: UInt32?
    var messageID = ""
    var inReplyTo = ""
    var references: [String] = []
    var from: EmailAddress?
    var to: [EmailAddress] = []
    var cc: [EmailAddress] = []
    /// Only on mails sent from here: who got a blind copy (it isn't in the message itself).
    var bcc: [EmailAddress] = []
    var replyTo: [EmailAddress] = []
    var subject = ""
    var date = Date()
    var receivedAt = Date()
    var text = ""
    /// The text was made from the HTML part; formatting and pictures are only in the `.eml`.
    var textFromHTML = false
    var attachments: [EmailAttachmentInfo] = []
    /// Bytes on the server.
    var size = 0
    /// Someone (the person, an agent) has dealt with it. Lives only here, not on the server.
    var isDone = false
    /// Opened in the app, or read at the provider before it was fetched. Opening it here leaves it unread there.
    var isRead = false
    /// The answer sent from here.
    var answeredBy: UUID?
    /// A draft that answers a mail: that mail.
    var answersID: UUID?
    /// A draft an agent wrote; the person sees that before sending it.
    var isFromAgent = false
    var createdAt = Date()
    var updatedAt = Date()

    static let sentFolder = "Gesendet"
    static let draftFolder = "Entwürfe"

    init(accountID: UUID, direction: Direction, folder: String) {
        self.accountID = accountID
        self.direction = direction
        self.folder = folder
    }

    var subjectOrPlaceholder: String { subject.isEmpty ? "(ohne Betreff)" : subject }

    /// Whether a search word occurs in sender, recipients, subject or text.
    func matches(_ query: String) -> Bool {
        let words = query.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return true }
        let haystack = ([from?.display ?? "", subject, text] + to.map(\.display) + cc.map(\.display)).joined(separator: "\n")
        return words.allSatisfy { haystack.localizedCaseInsensitiveContains($0) }
    }

    private enum CodingKeys: String, CodingKey {
        case id, konto, richtung, ordner, uid, uidValidity, messageID, antwortAuf, verweise, von, an, cc, bcc, antwortAn
        case betreff, datum, empfangen, text, ausHTML, anhaenge, groesse, erledigt, gelesen, beantwortet, beantwortetMail, vonAgent, erstellt, geaendert
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        accountID = try c.decode(UUID.self, forKey: .konto)
        direction = c.soft(.richtung, .incoming)
        folder = c.soft(.ordner, EmailAccount.inbox)
        uid = c.soft(.uid, nil)
        uidValidity = c.soft(.uidValidity, nil)
        messageID = c.soft(.messageID, "")
        inReplyTo = c.soft(.antwortAuf, "")
        references = c.soft(.verweise, [])
        from = c.soft(.von, nil)
        to = c.soft(.an, [])
        cc = c.soft(.cc, [])
        bcc = c.soft(.bcc, [])
        replyTo = c.soft(.antwortAn, [])
        subject = c.soft(.betreff, "")
        date = c.soft(.datum, Date())
        receivedAt = c.soft(.empfangen, date)
        text = c.soft(.text, "")
        textFromHTML = c.soft(.ausHTML, false)
        attachments = c.soft(.anhaenge, [])
        size = c.soft(.groesse, 0)
        isDone = c.soft(.erledigt, false)
        // Mails from before the inbox had a "read": what was dealt with or went out counts as read.
        isRead = c.soft(.gelesen, isDone || direction != .incoming)
        answeredBy = c.soft(.beantwortet, nil)
        answersID = c.soft(.beantwortetMail, nil)
        isFromAgent = c.soft(.vonAgent, false)
        createdAt = c.soft(.erstellt, receivedAt)
        updatedAt = c.soft(.geaendert, createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(accountID, forKey: .konto)
        try c.encode(direction, forKey: .richtung)
        try c.encode(folder, forKey: .ordner)
        try c.encodeIfPresent(uid, forKey: .uid)
        try c.encodeIfPresent(uidValidity, forKey: .uidValidity)
        if !messageID.isEmpty { try c.encode(messageID, forKey: .messageID) }
        if !inReplyTo.isEmpty { try c.encode(inReplyTo, forKey: .antwortAuf) }
        if !references.isEmpty { try c.encode(references, forKey: .verweise) }
        try c.encodeIfPresent(from, forKey: .von)
        if !to.isEmpty { try c.encode(to, forKey: .an) }
        if !cc.isEmpty { try c.encode(cc, forKey: .cc) }
        if !bcc.isEmpty { try c.encode(bcc, forKey: .bcc) }
        if !replyTo.isEmpty { try c.encode(replyTo, forKey: .antwortAn) }
        if !subject.isEmpty { try c.encode(subject, forKey: .betreff) }
        try c.encode(date, forKey: .datum)
        try c.encode(receivedAt, forKey: .empfangen)
        if !text.isEmpty { try c.encode(text, forKey: .text) }
        if textFromHTML { try c.encode(true, forKey: .ausHTML) }
        if !attachments.isEmpty { try c.encode(attachments, forKey: .anhaenge) }
        if size > 0 { try c.encode(size, forKey: .groesse) }
        if isDone { try c.encode(true, forKey: .erledigt) }
        try c.encode(isRead, forKey: .gelesen)
        try c.encodeIfPresent(answeredBy, forKey: .beantwortet)
        try c.encodeIfPresent(answersID, forKey: .beantwortetMail)
        if isFromAgent { try c.encode(true, forKey: .vonAgent) }
        try c.encode(createdAt, forKey: .erstellt)
        try c.encode(updatedAt, forKey: .geaendert)
    }
}

/// A file that goes along with a mail, or one taken out of a received mail.
struct EmailFile: Hashable, Sendable, Identifiable {
    var id = UUID()
    var name: String
    var type: String
    var data: Data

    var info: EmailAttachmentInfo { EmailAttachmentInfo(name: name, type: type, size: data.count) }
}

/// What goes out: a new mail or an answer.
struct EmailDraft: Sendable {
    var from: EmailAddress
    var to: [EmailAddress]
    var cc: [EmailAddress] = []
    var bcc: [EmailAddress] = []
    var subject: String
    var text: String
    var inReplyTo = ""
    var references: [String] = []
    /// Only the person adds files, in the app's own editor; no action takes any.
    var attachments: [EmailFile] = []

    var recipients: [EmailAddress] { to + cc + bcc }

    /// The whole mail as the person reads it before agreeing.
    var review: String {
        var lines = ["Von: \(from.display)", "An: \(to.map(\.display).joined(separator: ", "))"]
        if !cc.isEmpty { lines.append("Cc: \(cc.map(\.display).joined(separator: ", "))") }
        if !bcc.isEmpty { lines.append("Bcc: \(bcc.map(\.display).joined(separator: ", "))") }
        lines.append("Betreff: \(subject)")
        if !attachments.isEmpty {
            lines.append("Anhänge: " + attachments.map { "\($0.name) (\(ByteCountFormatter.string(fromByteCount: Int64($0.data.count), countStyle: .file)))" }.joined(separator: ", "))
        }
        return lines.joined(separator: "\n") + "\n\n" + text
    }
}
