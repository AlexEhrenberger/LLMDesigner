import Foundation

/// The mails of one account in the library: `E-Mail/<account>/Mails/<id>.json` with the message as it came over the
/// wire next to it (`<id>.eml`). Read on first use, written at once: a mail doesn't change while someone types.
@MainActor
final class EmailMailbox {
    let accountID: UUID
    let store: RecordStore<EmailMessage>
    private(set) var messages: [EmailMessage] = []
    private var isLoaded = false
    private let writer: DispatchQueue

    init(accountID: UUID, directory: URL) {
        self.accountID = accountID
        store = RecordStore(directory: directory, root: "mail")
        writer = DispatchQueue(label: "LLMDesigner.EmailMailbox.\(accountID.uuidString)", qos: .utility)
    }

    func loadIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        messages = store.loadAll().sorted { $0.date > $1.date }
    }

    func message(_ id: UUID) -> EmailMessage? {
        loadIfNeeded()
        return messages.first { $0.id == id }
    }

    /// Whether this mail is here already: by Message-ID, or by its number on the server.
    func contains(_ message: EmailMessage) -> Bool {
        loadIfNeeded()
        return messages.contains { known in
            if !message.messageID.isEmpty, known.messageID == message.messageID, known.direction == message.direction { return true }
            return message.uid != nil && known.uid == message.uid && known.uidValidity == message.uidValidity && known.folder == message.folder
        }
    }

    func emlURL(_ id: UUID) -> URL {
        store.directory.appendingPathComponent("\(id.uuidString).eml")
    }

    func add(_ message: EmailMessage, raw: Data) {
        loadIfNeeded()
        let index = messages.firstIndex { $0.date < message.date } ?? messages.count
        messages.insert(message, at: index)
        let store = store
        let eml = emlURL(message.id)
        writer.async {
            do {
                try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
                try raw.write(to: eml, options: .atomic)
                try store.save(message)
            } catch {
                print("LLMDesigner: Mail konnte nicht gespeichert werden: \(error)")
            }
        }
    }

    func update(_ id: UUID, _ change: (inout EmailMessage) -> Void) {
        loadIfNeeded()
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        var message = messages[index]
        change(&message)
        guard message != messages[index] else { return }
        message.updatedAt = Date()
        messages[index] = message
        let store = store
        writer.async { try? store.save(message) }
    }

    func flush() {
        writer.sync {}
    }
}

/// What one run of fetching brought.
struct EmailFetchSummary: Sendable {
    var accountID: UUID
    var account: String
    var newIDs: [UUID]
    var remaining: Int
}

/// What sending did.
struct EmailSendResult: Sendable {
    var message: EmailMessage
    /// iCloud only: whether the copy landed in the server's sent folder (nil where the provider does that itself).
    var filedOnServer: Bool?
}

/// The E-Mail module: accounts in the library (`E-Mail/<id>/konto.json`), their mails next to them, secrets in the
/// keychain, and the conversations with the servers. Not a mail client: it fetches, keeps, sends and answers, so
/// chats, agents and the terminal can work with mail.
@MainActor
@Observable
final class EmailCenter {
    let accounts: RecordLibrary<EmailAccount>
    @ObservationIgnored let folder: URL
    /// The keychain in the app; tests put a dictionary here.
    @ObservationIgnored var credentials: EmailCredentialStore = KeychainEmailCredentials()
    /// TLS connections in the app; tests put scripted servers here.
    @ObservationIgnored var transport: MailTransportFactory = StreamTaskTransport.open
    @ObservationIgnored var tokenFetcher: OAuthTokenFetcher = OAuthHTTP.fetch
    @ObservationIgnored private var mailboxes: [UUID: EmailMailbox] = [:]
    @ObservationIgnored private var accessTokens: [UUID: OAuthTokens] = [:]
    @ObservationIgnored private var signedInCache: [UUID: Bool] = [:]
    /// Accounts talking to their server right now.
    private(set) var busy: Set<UUID> = []
    /// The last error of an account, for the settings.
    private(set) var errors: [UUID: String] = [:]
    /// Counts new mails and sign-ins, for views.
    private(set) var revision = 0
    /// An account whose sign-in the app should show (`email.account.signIn`); only the person types the secret.
    var signInRequest: UUID?

    init(folder: URL) {
        self.folder = folder
        accounts = RecordLibrary(store: RecordStore(directory: folder, root: "konto", layout: .folder("konto")))
    }

    // MARK: Accounts

    var accountList: [EmailAccount] {
        accounts.loadIfNeeded()
        return accounts.records.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func account(_ id: UUID) -> EmailAccount? {
        accounts.loadIfNeeded()
        return accounts.record(id)
    }

    func mailbox(_ accountID: UUID) -> EmailMailbox {
        if let mailbox = mailboxes[accountID] { return mailbox }
        let mailbox = EmailMailbox(accountID: accountID, directory: accounts.store.folder(of: accountID).appendingPathComponent("Mails", isDirectory: true))
        mailboxes[accountID] = mailbox
        return mailbox
    }

    /// Every stored mail, newest first.
    func allMessages(account: UUID? = nil) -> [EmailMessage] {
        let ids = account.map { [$0] } ?? accountList.map(\.id)
        return ids.flatMap { mailbox($0).messages(loaded: true) }.sorted { $0.date > $1.date }
    }

    func message(_ id: UUID) -> EmailMessage? {
        for account in accountList {
            if let message = mailbox(account.id).message(id) { return message }
        }
        return nil
    }

    func isSignedIn(_ id: UUID) -> Bool {
        _ = revision
        if let known = signedInCache[id] { return known }
        let known = credentials.hasSecret(for: id)
        signedInCache[id] = known
        return known
    }

    func lastError(_ id: UUID) -> String? { errors[id] }

    @discardableResult
    func add(_ account: EmailAccount) -> EmailAccount {
        accounts.loadIfNeeded()
        return accounts.add(account)
    }

    func update(_ id: UUID, _ change: (inout EmailAccount) -> Void) {
        accounts.update(id, change)
    }

    /// The account, its mails (to the Trash, with the folder) and its secret go.
    func remove(_ id: UUID) {
        let store = credentials
        Task.detached { store.remove(for: id) }
        signedInCache[id] = false
        accessTokens[id] = nil
        mailboxes[id]?.flush()
        mailboxes[id] = nil
        errors[id] = nil
        accounts.remove(id)
        revision += 1
    }

    func saveAll() {
        accounts.saveAll()
        for mailbox in mailboxes.values { mailbox.flush() }
    }

    private func storeSecret(_ secret: EmailSecret, for account: EmailAccount) async throws {
        let store = credentials
        let id = account.id
        let label = "LLM Designer: \(account.address)"
        try await Task.detached { try store.store(secret, for: id, label: label) }.value
        signedInCache[id] = true
        errors[id] = nil
        revision += 1
    }

    // MARK: Signing in (the app's own dialogs only)

    /// Checks an app password at the server and keeps it if it works. iCloud sometimes wants only the part before
    /// the "@" as login; that is tried when the whole address is refused.
    func signIn(_ id: UUID, appPassword: String) async throws {
        guard let account = account(id) else { throw MailError.noCredential("Das Konto gibt es nicht mehr.") }
        let password = appPassword.replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !password.isEmpty else { throw MailError.unusableCredential("Bitte das App-Passwort eingeben.") }
        busy.insert(id)
        defer { busy.remove(id) }
        do {
            try await EmailFetcher.check(endpoint: account.provider.imap, auth: .password(user: account.loginName, password: password), transport: transport)
        } catch MailError.authentication(let host, let reply) where account.provider == .icloud && account.userName.isEmpty && account.address.contains("@") {
            let local = String(account.address.split(separator: "@")[0])
            do {
                try await EmailFetcher.check(endpoint: account.provider.imap, auth: .password(user: local, password: password), transport: transport)
                update(id) { $0.userName = local }
            } catch {
                throw MailError.authentication(host: host, reply: reply)
            }
        }
        guard let current = self.account(id) else { return }
        try await storeSecret(.appPassword(password), for: current)
    }

    /// The Microsoft sign-in in a browser sheet; the refresh token goes to the keychain once IMAP accepts the access.
    func signInWithMicrosoft(_ id: UUID) async throws {
        guard let account = account(id) else { throw MailError.noCredential("Das Konto gibt es nicht mehr.") }
        guard MicrosoftOAuth.isClientID(account.clientID) else {
            throw MailError.unusableCredential("Für Outlook fehlt die Client-ID aus Microsoft Entra (eine GUID wie 1a2b3c4d-…).")
        }
        busy.insert(id)
        defer { busy.remove(id) }
        let oauth = MicrosoftOAuth(clientID: account.clientID.trimmingCharacters(in: .whitespaces), tenant: account.tenantOrDefault)
        let pkce = MicrosoftOAuth.pkce()
        let state = UUID().uuidString
        let browser = OAuthBrowserSession()
        let callback = try await browser.run(oauth.authorizeURL(state: state, challenge: pkce.challenge, loginHint: account.address),
                                             scheme: MicrosoftOAuth.callbackScheme)
        let code = try MicrosoftOAuth.code(from: callback, state: state)
        let tokens = try MicrosoftOAuth.tokens(from: try await tokenFetcher(oauth.codeRequest(code: code, verifier: pkce.verifier)))
        guard let refresh = tokens.refreshToken else {
            throw MailError.unusableCredential("Microsoft hat kein dauerhaftes Token geschickt. Ist in der App-Registrierung „offline_access“ erlaubt?")
        }
        try await EmailFetcher.check(endpoint: account.provider.imap, auth: .xoauth2(user: account.loginName, accessToken: tokens.accessToken), transport: transport)
        accessTokens[id] = tokens
        try await storeSecret(.oauth(refreshToken: refresh), for: account)
    }

    /// How the account signs in now. A Microsoft access token is renewed shortly before it runs out; a new refresh
    /// token replaces the old one in the keychain.
    func authentication(for account: EmailAccount) async throws -> MailAuth {
        let store = credentials
        let id = account.id
        // Reading the keychain may make macOS ask; that waits off the main thread.
        let secret = await Task.detached { store.secret(for: id) }.value
        guard let secret else {
            signedInCache[id] = false
            throw MailError.noCredential("„\(account.displayName)“ ist noch nicht angemeldet. Anmelden geht in den Einstellungen unter E-Mail (oder mit email.account.signIn).")
        }
        switch secret {
        case .appPassword(let password):
            return .password(user: account.loginName, password: password)
        case .oauth(let refresh):
            if let tokens = accessTokens[id], tokens.expiresAt > Date().addingTimeInterval(120) {
                return .xoauth2(user: account.loginName, accessToken: tokens.accessToken)
            }
            guard MicrosoftOAuth.isClientID(account.clientID) else {
                throw MailError.unusableCredential("Für „\(account.displayName)“ fehlt die Client-ID aus Microsoft Entra.")
            }
            let oauth = MicrosoftOAuth(clientID: account.clientID.trimmingCharacters(in: .whitespaces), tenant: account.tenantOrDefault)
            let tokens = try MicrosoftOAuth.tokens(from: try await tokenFetcher(oauth.refreshRequest(refreshToken: refresh)))
            accessTokens[id] = tokens
            if let renewed = tokens.refreshToken, renewed != refresh {
                try? await storeSecret(.oauth(refreshToken: renewed), for: account)
            }
            return .xoauth2(user: account.loginName, accessToken: tokens.accessToken)
        }
    }

    // MARK: Fetching

    func fetch(_ id: UUID, limit: Int = EmailFetcher.defaultLimit) async throws -> EmailFetchSummary {
        guard let account = account(id) else { throw MailError.noCredential("Das Konto gibt es nicht mehr.") }
        guard !busy.contains(id) else {
            throw MailError.refused(host: account.provider.imap.host, reply: "„\(account.displayName)“ spricht gerade schon mit dem Server.")
        }
        busy.insert(id)
        defer { busy.remove(id) }
        do {
            let auth = try await authentication(for: account)
            let result = try await EmailFetcher.fetch(endpoint: account.provider.imap, auth: auth, folder: EmailAccount.inbox,
                                                      known: account.sync[EmailAccount.inbox], limit: max(1, limit), transport: transport)
            let uidValidity = result.sync.uidValidity
            let fetched = result.messages
            // Large mails take a while to take apart; that happens off the main thread.
            let parsed = await Task.detached {
                fetched.map { (EmailMessage.incoming($0, accountID: id, folder: EmailAccount.inbox, uidValidity: uidValidity), $0.body) }
            }.value
            let mailbox = mailbox(id)
            var newIDs: [UUID] = []
            for (message, raw) in parsed where !mailbox.contains(message) {
                mailbox.add(message, raw: raw)
                newIDs.append(message.id)
            }
            accounts.update(id) {
                $0.sync[EmailAccount.inbox] = result.sync
                $0.lastFetch = Date()
            }
            errors[id] = nil
            revision += 1
            return EmailFetchSummary(accountID: id, account: account.displayName, newIDs: newIDs, remaining: result.remaining)
        } catch {
            errors[id] = error.localizedDescription
            throw error
        }
    }

    // MARK: Sending

    /// Hands a mail to the provider and keeps a copy in the library. An answer is noted at the original.
    func send(_ draft: EmailDraft, from accountID: UUID, answering original: EmailMessage? = nil) async throws -> EmailSendResult {
        guard let account = account(accountID) else { throw MailError.noCredential("Das Konto gibt es nicht mehr.") }
        guard !draft.to.isEmpty else { throw MailError.refused(host: account.provider.smtp.host, reply: "Die Mail hat keinen Empfänger.") }
        if let invalid = (draft.recipients + [draft.from]).first(where: { !$0.isValid }) {
            throw MailError.refused(host: account.provider.smtp.host, reply: "„\(invalid.address)“ ist keine gültige E-Mail-Adresse.")
        }
        busy.insert(accountID)
        defer { busy.remove(accountID) }
        let messageID = MIMEComposer.newMessageID(domain: draft.from.domain)
        let data = MIMEComposer.message(draft, messageID: messageID)
        do {
            let auth = try await authentication(for: account)
            try await SMTPClient.deliver(data, from: account.address, to: draft.recipients.map(\.address), endpoint: account.provider.smtp,
                                         auth: auth, transport: transport)
            var sent = EmailMessage(accountID: accountID, direction: .outgoing, folder: EmailMessage.sentFolder)
            sent.messageID = messageID
            sent.inReplyTo = draft.inReplyTo
            sent.references = draft.references
            sent.from = draft.from
            sent.to = draft.to
            sent.cc = draft.cc
            sent.bcc = draft.bcc
            sent.subject = draft.subject
            sent.text = draft.text
            sent.size = data.count
            sent.isDone = true
            mailbox(accountID).add(sent, raw: data)
            if let original {
                mailbox(original.accountID).update(original.id) { $0.answeredBy = sent.id }
            }
            var filed: Bool?
            if !account.provider.filesSentCopy {
                filed = (try? await EmailFetcher.fileSent(data, endpoint: account.provider.imap, auth: auth, transport: transport)) != nil
            }
            errors[accountID] = nil
            revision += 1
            return EmailSendResult(message: sent, filedOnServer: filed)
        } catch {
            errors[accountID] = error.localizedDescription
            throw error
        }
    }

    /// The answer to a mail: to its sender (or Reply-To), with "all" also to the others who got it; the subject with
    /// "Re:", the thread headers, the text above the quoted original.
    func replyDraft(to original: EmailMessage, from account: EmailAccount, text: String, all: Bool, quote: Bool) -> EmailDraft {
        var to: [EmailAddress]
        var cc: [EmailAddress] = []
        if original.direction == .outgoing {
            to = original.to
            if all { cc = original.cc }
        } else {
            to = original.replyTo.isEmpty ? (original.from.map { [$0] } ?? []) : original.replyTo
            if all { cc = original.to + original.cc }
        }
        func unique(_ list: [EmailAddress], excluding: [EmailAddress]) -> [EmailAddress] {
            var result: [EmailAddress] = []
            for address in list where !address.sameMailbox(as: account.sender)
                && !excluding.contains(where: { $0.sameMailbox(as: address) }) && !result.contains(where: { $0.sameMailbox(as: address) }) {
                result.append(address)
            }
            return result
        }
        to = unique(to, excluding: [])
        cc = unique(cc, excluding: to)
        var body = MIMEComposer.withSignature(text.trimmingCharacters(in: .whitespacesAndNewlines), signature: account.signature)
        if quote, !original.text.isEmpty { body += "\n\n" + MIMEComposer.quote(original) }
        var references = original.references
        if !original.messageID.isEmpty, !references.contains(original.messageID) { references.append(original.messageID) }
        return EmailDraft(from: account.sender, to: to, cc: cc, subject: MIMEComposer.replySubject(original.subject), text: body,
                          inReplyTo: original.messageID, references: Array(references.suffix(20)))
    }
}

extension EmailMailbox {
    /// All mails of the account, loading them first if needed.
    func messages(loaded: Bool) -> [EmailMessage] {
        loadIfNeeded()
        return messages
    }
}

extension EmailMessage {
    private static let messageIDPattern = try! NSRegularExpression(pattern: #"<[^<>\s]+>"#)

    /// The "<…>" ids in a header such as References.
    static func messageIDs(_ header: String?) -> [String] {
        guard let header else { return [] }
        let ns = header as NSString
        return messageIDPattern.matches(in: header, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    /// A message from the server, taken apart.
    static func incoming(_ fetched: IMAPFetchedMessage, accountID: UUID, folder: String, uidValidity: UInt32) -> EmailMessage {
        let entity = MIME.parse(fetched.body)
        let headers = entity.headers
        var message = EmailMessage(accountID: accountID, direction: .incoming, folder: folder)
        message.uid = fetched.uid
        message.uidValidity = uidValidity
        message.messageID = messageIDs(headers["Message-ID"]).first ?? ""
        message.inReplyTo = messageIDs(headers["In-Reply-To"]).first ?? ""
        message.references = messageIDs(headers["References"])
        message.from = EmailAddress.parseList(headers["From"] ?? "").first
        message.to = EmailAddress.parseList(headers["To"] ?? "")
        message.cc = EmailAddress.parseList(headers["Cc"] ?? "")
        message.replyTo = EmailAddress.parseList(headers["Reply-To"] ?? "")
        message.subject = MIMEComposer.singleLine(headers.decoded("Subject"))
        let now = Date()
        message.receivedAt = fetched.internalDate ?? now
        message.date = MIME.date(headers["Date"]) ?? message.receivedAt
        message.createdAt = now
        message.updatedAt = now
        message.size = fetched.size
        if fetched.headerOnly {
            message.text = "(Diese Mail ist größer als \(EmailFetcher.maxMessageBytes / 1024 / 1024) MB. Abgeholt wurde nur der Kopf; die ganze Mail liegt weiter beim Anbieter.)"
        } else {
            let reading = MIME.read(entity)
            message.text = reading.text
            message.textFromHTML = reading.fromHTML
            message.attachments = reading.attachments
        }
        return message
    }
}
