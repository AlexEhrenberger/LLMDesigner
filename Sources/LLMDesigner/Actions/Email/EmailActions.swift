import Foundation
import LLMDProtocol

// The E-Mail module's actions. A received mail was written by someone else (A) and is private (B): reading one is
// refused over MCP, and outside the app asks once a run has read something foreign. Sending reaches the world (C) and
// needs the person's yes to exactly that mail, on every channel and whatever is set (`EmailSendGate`): without the
// consent of the registry `EmailCenter.send` takes no mail. What agents may do alone is write drafts. No action takes or gives a password or token: those go only
// through the app's sign-in dialog into the keychain.

extension ActionRegistry {
    func registerEmailActions() {
        register(EmailAccountsListAction.self)
        register(EmailAccountAddAction.self)
        register(EmailAccountUpdateAction.self)
        register(EmailAccountSignInAction.self)
        register(EmailAccountRemoveAction.self)
        register(EmailFetchAction.self)
        register(EmailMailsListAction.self)
        register(EmailMailReadAction.self)
        register(EmailMailMarkAction.self)
        register(EmailSendAction.self)
        register(EmailReplyAction.self)
        register(EmailDraftCreateAction.self)
        register(EmailDraftUpdateAction.self)
        register(EmailDraftDeleteAction.self)
        register(EmailDraftSendAction.self)
        register(EmailStudioOpenAction.self)
    }
}

let emailAccountProperty: JSONSchema = .string("E-Mail-Konto (ID, Name oder Adresse); ohne Angabe das einzige Konto")
let emailMailProperty: JSONSchema = .string("Mail-ID aus email.mails.list")
let emailDraftProperty: JSONSchema = .string("ID des Entwurfs (aus email.draft.create oder email.mails.list mit direction entwurf)")

// MARK: - Output

struct EmailAccountOutput: Encodable, Sendable {
    var id: String
    var name: String
    var provider: String
    var address: String
    var senderName: String?
    var signedIn: Bool
    var lastFetch: String?
    var mails: Int
    var open: Int
    var unread: Int
    var error: String?

    @MainActor
    init(_ account: EmailAccount, center: EmailCenter) {
        id = account.id.uuidString
        name = account.displayName
        provider = account.provider.rawValue
        address = account.address
        senderName = account.senderName.isEmpty ? nil : account.senderName
        signedIn = center.isSignedIn(account.id)
        lastFetch = account.lastFetch.map { ISO8601DateFormatter().string(from: $0) }
        let messages = center.mailbox(account.id).messages(loaded: true)
        mails = messages.count
        open = messages.filter { $0.direction == .incoming && !$0.isDone }.count
        unread = messages.filter { $0.direction == .incoming && !$0.isDone && !$0.isRead }.count
        error = center.lastError(account.id)
    }
}

struct EmailSummaryOutput: Encodable, Sendable {
    var id: String
    var account: String
    var direction: String
    var from: String?
    var to: [String]
    var subject: String
    var date: String
    var read: Bool
    var done: Bool
    var answered: Bool
    var attachments: Int
    var preview: String

    init(_ message: EmailMessage, account: String) {
        id = message.id.uuidString
        self.account = account
        direction = message.direction.rawValue
        from = message.from?.display
        to = message.to.map(\.display)
        subject = message.subjectOrPlaceholder
        date = ISO8601DateFormatter().string(from: message.date)
        read = message.isRead
        done = message.isDone
        answered = message.answeredBy != nil
        attachments = message.attachments.count
        let flat = message.text.split(whereSeparator: \.isNewline).joined(separator: " ")
        preview = flat.count > 160 ? String(flat.prefix(160)) + " …" : flat
    }
}

struct EmailMessageOutput: Encodable, Sendable {
    var id: String
    var account: String
    var accountID: String
    var direction: String
    var from: String?
    var to: [String]
    var cc: [String]?
    var bcc: [String]?
    var replyTo: [String]?
    var subject: String
    var date: String
    var text: String
    var truncated: Bool?
    var textFromHTML: Bool?
    var attachments: [EmailAttachmentInfoOutput]?
    var done: Bool
    var answeredBy: String?
    var messageID: String?

    init(_ message: EmailMessage, account: EmailAccount?, maxChars: Int) {
        id = message.id.uuidString
        self.account = account?.displayName ?? "?"
        accountID = message.accountID.uuidString
        direction = message.direction.rawValue
        from = message.from?.display
        to = message.to.map(\.display)
        cc = message.cc.isEmpty ? nil : message.cc.map(\.display)
        bcc = message.bcc.isEmpty ? nil : message.bcc.map(\.display)
        replyTo = message.replyTo.isEmpty ? nil : message.replyTo.map(\.display)
        subject = message.subjectOrPlaceholder
        date = ISO8601DateFormatter().string(from: message.date)
        if message.text.count > maxChars {
            text = String(message.text.prefix(maxChars))
            truncated = true
        } else {
            text = message.text
        }
        textFromHTML = message.textFromHTML ? true : nil
        attachments = message.attachments.isEmpty ? nil : message.attachments.map(EmailAttachmentInfoOutput.init)
        done = message.isDone
        answeredBy = message.answeredBy?.uuidString
        messageID = message.messageID.isEmpty ? nil : message.messageID
    }
}

struct EmailAttachmentInfoOutput: Encodable, Sendable {
    var name: String
    var type: String
    var size: Int

    init(_ info: EmailAttachmentInfo) {
        name = info.name
        type = info.type
        size = info.size
    }
}

/// A server's refusal arrives as an RPC error the caller can read; everything else as it is.
private func mailCall<T>(_ work: () async throws -> T) async throws -> T {
    do {
        return try await work()
    } catch let error as RPCError {
        throw error
    } catch let error as MailError {
        throw RPCError.unavailable(error.localizedDescription)
    } catch is CancellationError {
        throw RPCError.unavailable("Abgebrochen.")
    }
}

// MARK: - Accounts

struct EmailAccountsListAction: LLMDAction {
    struct Output: Encodable, Sendable {
        var accounts: [EmailAccountOutput]
    }
    static let descriptor = ActionDescriptor(
        id: "email.accounts.list", summary: "Listet die E-Mail-Konten mit Anbieter, Adresse, Anmeldestand und Zahl der Mails (keine Inhalte)",
        kind: .read, security: .plainRead, output: .freeObject(), example: "llmd email accounts list", groups: ["email.core"]
    )
    static func run(_ args: NoArgs, context: ActionContext) async throws -> Output {
        let center = context.app.email
        return Output(accounts: center.accountList.map { EmailAccountOutput($0, center: center) })
    }
}

struct EmailAccountAddAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var address: String
        var provider: String?
        var name: String?
        var senderName: String?
        var clientID: String?
        var tenant: String?
        var signature: String?
    }
    struct Output: Encodable, Sendable {
        var id: String
        var account: EmailAccountOutput
        var next: String
    }
    static let descriptor = ActionDescriptor(
        id: "email.account.add",
        summary: "Richtet ein E-Mail-Konto ein (Gmail, Outlook/Exchange, iCloud-Mail oder ein Konto aus dem Programm Apple Mail). Anmelden oder das Konto in Apple Mail wählen kann danach nur die Person in der App (email.account.signIn)",
        kind: .write, security: .localWrite,
        input: .object([
            "address": .string("E-Mail-Adresse"),
            "provider": .choice(EmailProvider.allCases.map(\.rawValue), "Anbieter; ohne Angabe aus der Adresse erkannt (icloud.com, gmail.com, outlook.com …)"),
            "name": .string("Name des Kontos, z. B. Privat"),
            "senderName": .string("Absendername in gesendeten Mails, z. B. Mara Beispiel"),
            "clientID": .string("Nur Outlook: Anwendungs-ID (Client-ID) der eigenen App-Registrierung in Microsoft Entra"),
            "tenant": .string("Nur Outlook: Mandant, Vorgabe common (persönliche und Arbeitskonten)"),
            "signature": .string("Signatur unter gesendeten Mails"),
        ], required: ["address"]),
        output: .freeObject(), example: "llmd email account add --address mara@icloud.com --sender-name \"Mara Beispiel\"", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let address = EmailAddress(address: args.address)
        guard address.isValid else { throw RPCError.invalidParams("„\(args.address)“ ist keine gültige E-Mail-Adresse.") }
        let provider = try EmailArgs.provider(args.provider, address: address.address)
        if let clash = app.email.accountList.first(where: { EmailAddress(address: $0.address).sameMailbox(as: address) }) {
            throw RPCError.invalidParams("Für \(address.address) gibt es schon ein Konto („\(clash.displayName)“).")
        }
        var account = EmailAccount(provider: provider, address: address.address)
        account.name = args.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        account.senderName = MIMEComposer.singleLine(args.senderName ?? "")
        account.signature = args.signature ?? ""
        if provider == .outlook {
            let clientID = args.clientID?.trimmingCharacters(in: .whitespaces) ?? ""
            if !clientID.isEmpty, !MicrosoftOAuth.isClientID(clientID) {
                throw RPCError.invalidParams("„\(clientID)“ ist keine Client-ID; erwartet wird eine GUID aus Microsoft Entra.")
            }
            account.clientID = clientID
            account.tenant = args.tenant?.trimmingCharacters(in: .whitespaces) ?? ""
        }
        let center = app.email
        let made = center.add(account)
        let library = center.accounts
        context.undoGroup.add(UndoStep(label: "E-Mail-Konto anlegen", undo: { [weak library] in library?.remove(made.id) },
                                       redo: { [weak library] in library?.restore(made) }))
        let next = provider.usesAppleMail
            ? "Jetzt in der App das Konto aus Apple Mail wählen: email.account.signIn --account \(made.id.uuidString)"
            : provider == .outlook && made.clientID.isEmpty
            ? "Für Outlook fehlt noch die Client-ID (email.account.update --client-id …), danach die Anmeldung in der App (email.account.signIn)."
            : "Jetzt in der App anmelden: email.account.signIn --account \(made.id.uuidString)"
        return Output(id: made.id.uuidString, account: EmailAccountOutput(made, center: center), next: next)
    }
}

struct EmailAccountUpdateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String?
        var name: String?
        var senderName: String?
        var clientID: String?
        var tenant: String?
        var signature: String?
    }
    static let descriptor = ActionDescriptor(
        id: "email.account.update", summary: "Ändert Name, Absendername, Signatur oder (Outlook) Client-ID und Mandant eines Kontos",
        kind: .write, security: .localWrite,
        input: .object([
            "account": emailAccountProperty, "name": .string("Name des Kontos"), "senderName": .string("Absendername"),
            "clientID": .string("Nur Outlook: Client-ID aus Microsoft Entra"), "tenant": .string("Nur Outlook: Mandant"),
            "signature": .string("Signatur; leer entfernt sie"),
        ]),
        output: .freeObject(), example: "llmd email account update --account Privat --signature \"Viele Grüße, Mara\""
    )
    static func run(_ args: Args, context: ActionContext) async throws -> EmailAccountOutput {
        let center = context.app.email
        let account = try context.app.actionEmailAccount(args.account)
        if let clientID = args.clientID?.trimmingCharacters(in: .whitespaces), !clientID.isEmpty {
            guard account.provider == .outlook else { throw RPCError.invalidParams("Eine Client-ID braucht nur ein Outlook-Konto.") }
            guard MicrosoftOAuth.isClientID(clientID) else { throw RPCError.invalidParams("„\(clientID)“ ist keine Client-ID (GUID).") }
        }
        let before = account
        center.update(account.id) { record in
            if let name = args.name { record.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let sender = args.senderName { record.senderName = MIMEComposer.singleLine(sender) }
            if let signature = args.signature { record.signature = signature }
            if let clientID = args.clientID { record.clientID = clientID.trimmingCharacters(in: .whitespaces) }
            if let tenant = args.tenant { record.tenant = tenant.trimmingCharacters(in: .whitespaces) }
        }
        let library = center.accounts
        if let after = center.account(account.id) {
            context.undoGroup.add(UndoStep(label: "E-Mail-Konto ändern", undo: { [weak library] in library?.restore(before) },
                                           redo: { [weak library] in library?.restore(after) }))
        }
        return EmailAccountOutput(center.account(account.id) ?? account, center: center)
    }
}

struct EmailAccountSignInAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String?
    }
    static let descriptor = ActionDescriptor(
        id: "email.account.signIn",
        summary: "Öffnet in der App die Anmeldung eines Kontos: App-Passwort (iCloud, Gmail), Microsoft-Anmeldung (Outlook) oder Auswahl des Kontos in Apple Mail. Zugangsdaten gibt nur die Person dort ein",
        kind: .read, security: .plainRead,
        input: .object(["account": emailAccountProperty]),
        output: .freeObject(), example: "llmd email account sign-in --account Privat", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let account = try context.app.actionEmailAccount(args.account)
        context.app.requestEmailSignIn(account.id)
        return OKOutput(id: account.id.uuidString, message: "In der App ist die Anmeldung für \(account.address) offen.")
    }
}

struct EmailAccountRemoveAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String
    }
    static let descriptor = ActionDescriptor(
        id: "email.account.remove",
        summary: "Entfernt ein Konto: seine Zugangsdaten aus dem Schlüsselbund, seine Mails mit dem Ordner in den Papierkorb",
        kind: .destructive, security: .destructive,
        input: .object(["account": .string("E-Mail-Konto (ID, Name oder Adresse)")], required: ["account"]),
        output: .freeObject(), example: "llmd email account remove --account Privat"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        var check = ActionPreflight()
        let account = try context.app.actionEmailAccount(args.account)
        check.target = account.address
        check.detail = "\(context.app.email.mailbox(account.id).messages(loaded: true).count) Mails gehen in den Papierkorb; die Anmeldung muss danach neu gemacht werden."
        return check
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let account = try context.app.actionEmailAccount(args.account)
        context.app.removeEmailAccount(account.id)
        return OKOutput(id: account.id.uuidString, message: "\(account.address) entfernt")
    }
}

// MARK: - Fetching

struct EmailFetchAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String?
        var limit: Int?
        var older: Bool?
    }
    struct AccountResult: Encodable, Sendable {
        var account: String
        var accountID: String
        var new: Int
        var newIDs: [String]
        var remaining: Int?
        var error: String?
    }
    struct Output: Encodable, Sendable {
        var new: Int
        var accounts: [AccountResult]
    }
    static let descriptor = ActionDescriptor(
        id: "email.fetch",
        summary: "Holt neue Mails aus dem Posteingang und legt sie in der Bibliothek ab (beim ersten Mal die neuesten 50); liefert nur Anzahl und IDs, keine Inhalte",
        kind: .write, security: .localWrite,
        input: .object(["account": .string("E-Mail-Konto (ID, Name oder Adresse); ohne Angabe alle angemeldeten"),
                        "limit": .integer("Höchstens so viele Mails je Konto, Vorgabe 50", minimum: 1, maximum: 500),
                        "older": .boolean("true: statt neuer Mails ältere als die schon abgeholten; nur mit account")]),
        output: .freeObject(), example: "llmd email fetch", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let center = app.email
        let limit = args.limit ?? EmailFetcher.defaultLimit
        if let reference = args.account {
            let account = try app.actionEmailAccount(reference)
            let summary = try await mailCall {
                args.older == true ? try await center.fetchOlder(account.id, limit: limit) : try await center.fetch(account.id, limit: limit)
            }
            return Output(new: summary.newIDs.count, accounts: [result(summary)])
        }
        if args.older == true { throw RPCError.invalidParams("older geht nur mit account.") }
        let accounts = center.accountList.filter { center.isSignedIn($0.id) }
        guard !accounts.isEmpty else {
            throw RPCError.unavailable(center.accountList.isEmpty
                ? "Es gibt noch kein E-Mail-Konto. Lege eines mit email.account.add an."
                : "Kein Konto ist angemeldet. Anmelden geht in den Einstellungen unter E-Mail (oder mit email.account.signIn).")
        }
        // One account's trouble doesn't keep the others from fetching.
        var results: [AccountResult] = []
        for account in accounts {
            do {
                results.append(result(try await center.fetch(account.id, limit: limit)))
            } catch {
                results.append(AccountResult(account: account.displayName, accountID: account.id.uuidString, new: 0, newIDs: [], error: error.localizedDescription))
            }
        }
        if results.allSatisfy({ $0.error != nil }) { throw RPCError.unavailable(results.compactMap(\.error).joined(separator: " ")) }
        return Output(new: results.reduce(0) { $0 + $1.new }, accounts: results)
    }

    private static func result(_ summary: EmailFetchSummary) -> AccountResult {
        AccountResult(account: summary.account, accountID: summary.accountID.uuidString, new: summary.newIDs.count,
                      newIDs: summary.newIDs.map(\.uuidString), remaining: summary.remaining > 0 ? summary.remaining : nil)
    }
}

// MARK: - Reading

/// Reading mails reads what others wrote (A) and what is private (B).
private let mailRead = ActionSecurity(readsUntrusted: true, sensitive: true, effect: .none)

struct EmailMailsListAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String?
        var status: String?
        var direction: String?
        var query: String?
        var since: String?
        var limit: Int?
    }
    struct Output: Encodable, Sendable {
        var count: Int
        var mails: [EmailSummaryOutput]
    }
    static let descriptor = ActionDescriptor(
        id: "email.mails.list",
        summary: "Listet abgeholte und gesendete Mails und Entwürfe, neueste zuerst: Absender, Betreff, Datum, Anfang des Texts (fremde, private Inhalte)",
        kind: .read, security: mailRead,
        input: .object([
            "account": .string("E-Mail-Konto (ID, Name oder Adresse); ohne Angabe alle"),
            "status": .choice(["offen", "ungelesen", "erledigt", "alle"], "offen (Vorgabe bei eingang): eingegangen und noch nicht erledigt"),
            "direction": .choice(["eingang", "ausgang", "entwurf", "alle"], "Vorgabe eingang"),
            "query": .string("Suchwörter in Absender, Empfängern, Betreff und Text"),
            "since": .string("Nur Mails ab diesem Tag (2026-12-01)"),
            "limit": .integer("Höchstens so viele, Vorgabe 20", minimum: 1, maximum: 200),
        ]),
        output: .freeObject(), example: "llmd email mails list --status offen", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let center = app.email
        let account = try args.account.map { try app.actionEmailAccount($0) }
        let direction = args.direction ?? "eingang"
        let status = args.status ?? (direction == "entwurf" ? "alle" : "offen")
        guard ["offen", "ungelesen", "erledigt", "alle"].contains(status) else { throw RPCError.invalidParams("status: offen, ungelesen, erledigt oder alle.") }
        guard ["eingang", "ausgang", "entwurf", "alle"].contains(direction) else { throw RPCError.invalidParams("direction: eingang, ausgang, entwurf oder alle.") }
        var since: Date?
        if let text = args.since?.trimmingCharacters(in: .whitespaces), !text.isEmpty {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            guard let day = formatter.date(from: text) else { throw RPCError.invalidParams("since: ein Tag wie 2026-12-01.") }
            since = day
        }
        let names = Dictionary(uniqueKeysWithValues: center.accountList.map { ($0.id, $0.displayName) })
        let found = center.allMessages(account: account?.id).filter { message in
            (direction == "alle" || message.direction.rawValue == direction)
                && (status == "alle" || (status == "ungelesen" ? !message.isRead && !message.isDone : (status == "erledigt") == message.isDone))
                && (since.map { message.date >= $0 } ?? true)
                && (args.query.map(message.matches) ?? true)
        }
        let shown = found.prefix(args.limit ?? 20).map { EmailSummaryOutput($0, account: names[$0.accountID] ?? "?") }
        return Output(count: found.count, mails: Array(shown))
    }
}

struct EmailMailReadAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var mail: String
        var maxChars: Int?
    }
    static let descriptor = ActionDescriptor(
        id: "email.mail.read", summary: "Liest eine Mail ganz: Kopf, Text, Namen der Anhänge (fremde, private Inhalte)",
        kind: .read, security: mailRead,
        input: .object(["mail": emailMailProperty, "maxChars": .integer("Höchstens so viele Zeichen Text, Vorgabe 20000", minimum: 200, maximum: 200_000)],
                       required: ["mail"]),
        output: .freeObject(), example: "llmd email mail read --mail 1A2B…", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> EmailMessageOutput {
        let message = try context.app.actionEmailMessage(args.mail)
        return EmailMessageOutput(message, account: context.app.email.account(message.accountID), maxChars: args.maxChars ?? 20_000)
    }
}

struct EmailMailMarkAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var mail: String
        var done: Bool?
        var read: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "email.mail.mark", summary: "Markiert eine Mail als erledigt oder offen, gelesen oder ungelesen (nur in der Bibliothek, nicht beim Anbieter)",
        kind: .write, security: .localWrite,
        input: .object(["mail": emailMailProperty, "done": .boolean("true: erledigt, false: wieder offen"),
                        "read": .boolean("true: gelesen, false: ungelesen")], required: ["mail"]),
        output: .freeObject(), example: "llmd email mail mark --mail 1A2B… --done true", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        guard args.done != nil || args.read != nil else { throw RPCError.invalidParams("Bitte done oder read angeben.") }
        let message = try context.app.actionEmailMessage(args.mail)
        let center = context.app.email
        let before = (done: message.isDone, read: message.isRead)
        let after = (done: args.done ?? before.done, read: args.read ?? before.read)
        func mark(_ state: (done: Bool, read: Bool)) -> @MainActor () -> Void {
            { [weak center] in
                center?.change(message) {
                    $0.isDone = state.done
                    $0.isRead = state.read
                }
            }
        }
        mark(after)()
        context.undoGroup.add(UndoStep(label: "Mail markieren", undo: mark(before), redo: mark(after)))
        return OKOutput(id: message.id.uuidString, message: [args.done.map { $0 ? "erledigt" : "offen" }, args.read.map { $0 ? "gelesen" : "ungelesen" }]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

// MARK: - Sending

struct EmailSendOutput: Encodable, Sendable {
    var id: String
    var account: String
    var to: [String]
    var cc: [String]?
    var subject: String
    var messageID: String
    var filedOnServer: Bool?
}

struct EmailSendAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String?
        var to: [String]
        var cc: [String]?
        var bcc: [String]?
        var subject: String
        var text: String
        var signature: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "email.send", summary: "Sendet eine neue Mail (Text) von einem Konto. Geht nur nach Bestätigung durch die Person; die Rückfrage lässt sich nicht abschalten",
        kind: .destructive, security: .outbound,
        input: .object([
            "account": emailAccountProperty,
            "to": .array(of: .string(), "Empfänger: mara@beispiel.de oder „Mara <mara@beispiel.de>“"),
            "cc": .array(of: .string(), "Kopie an"),
            "bcc": .array(of: .string(), "Blindkopie an"),
            "subject": .string("Betreff"),
            "text": .string("Text der Mail"),
            "signature": .boolean("Signatur des Kontos anhängen, Vorgabe true"),
        ], required: ["to", "subject", "text"]),
        output: .freeObject(), example: "llmd email send --to mara@beispiel.de --subject Termin --text \"Passt Dienstag?\"", groups: ["email.core"]
    )
    static func draft(_ args: Args, context: ActionContext) throws -> (EmailAccount, EmailDraft) {
        let account = try context.app.actionEmailAccount(args.account)
        let to = try EmailArgs.addresses(args.to, "to")
        guard !to.isEmpty else { throw RPCError.invalidParams("to: mindestens ein Empfänger.") }
        let text = args.signature == false ? args.text : MIMEComposer.withSignature(args.text, signature: account.signature)
        let draft = EmailDraft(from: account.sender, to: to, cc: try EmailArgs.addresses(args.cc, "cc"), bcc: try EmailArgs.addresses(args.bcc, "bcc"),
                               subject: MIMEComposer.singleLine(args.subject), text: text)
        return (account, draft)
    }
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        EmailSendGate.preflight(try draft(args, context: context).1)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> EmailSendOutput {
        let (account, draft) = try draft(args, context: context)
        let permit = try EmailSendGate.agreed(to: draft, in: context)
        let result = try await mailCall { try await context.app.email.send(draft, from: account.id, permit: permit) }
        return EmailSendOutput(id: result.message.id.uuidString, account: account.displayName, to: draft.to.map(\.display),
                               cc: draft.cc.isEmpty ? nil : draft.cc.map(\.display), subject: draft.subject,
                               messageID: result.message.messageID, filedOnServer: result.filedOnServer)
    }
}

struct EmailReplyAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var mail: String
        var text: String
        var all: Bool?
        var quote: Bool?
        var account: String?
    }
    static let descriptor = ActionDescriptor(
        id: "email.reply",
        summary: "Antwortet auf eine Mail: an den Absender (mit all an alle), Betreff mit „Re:“, im selben Verlauf, Original zitiert. Geht nur nach Bestätigung durch die Person; die Rückfrage lässt sich nicht abschalten",
        kind: .destructive, security: ActionSecurity(readsUntrusted: true, sensitive: true, effect: .outbound),
        input: .object([
            "mail": emailMailProperty,
            "text": .string("Text der Antwort"),
            "all": .boolean("An alle, die die Mail bekommen haben (Vorgabe false)"),
            "quote": .boolean("Original darunter zitieren (Vorgabe true)"),
            "account": .string("Von diesem Konto antworten; Vorgabe: das Konto, in dem die Mail liegt"),
        ], required: ["mail", "text"]),
        output: .freeObject(), example: "llmd email reply --mail 1A2B… --text \"Danke, passt!\"", groups: ["email.core"]
    )
    static func draft(_ args: Args, context: ActionContext) throws -> (EmailMessage, EmailAccount, EmailDraft) {
        let app = context.app
        let original = try app.actionEmailMessage(args.mail)
        let account: EmailAccount
        if let reference = args.account {
            account = try app.actionEmailAccount(reference)
        } else if let own = app.email.account(original.accountID) {
            account = own
        } else {
            throw RPCError.notFound("Das Konto dieser Mail gibt es nicht mehr.")
        }
        let draft = app.email.replyDraft(to: original, from: account, text: args.text, all: args.all ?? false, quote: args.quote ?? true)
        guard !draft.to.isEmpty else { throw RPCError.invalidParams("Die Mail hat keinen Absender, an den eine Antwort gehen könnte.") }
        if let invalid = draft.recipients.first(where: { !$0.isValid }) {
            throw RPCError.invalidParams("„\(invalid.address)“ aus der Mail ist keine gültige Adresse.")
        }
        return (original, account, draft)
    }
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        EmailSendGate.preflight(try draft(args, context: context).2)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> EmailSendOutput {
        let (original, account, draft) = try draft(args, context: context)
        let permit = try EmailSendGate.agreed(to: draft, in: context)
        let result = try await mailCall { try await context.app.email.send(draft, from: account.id, permit: permit, answering: original) }
        return EmailSendOutput(id: result.message.id.uuidString, account: account.displayName, to: draft.to.map(\.display),
                               cc: draft.cc.isEmpty ? nil : draft.cc.map(\.display), subject: draft.subject,
                               messageID: result.message.messageID, filedOnServer: result.filedOnServer)
    }
}

// MARK: - Drafts

/// Writing a draft sends nothing: it waits in the app until the person sends it, or agrees to `email.draft.send`.
struct EmailDraftOutput: Encodable, Sendable {
    var id: String
    var account: String
    // Not the subject: in an answer it was written by someone else, and this run hasn't read anything foreign.
    var note = "Der Entwurf liegt im Postfach unter „Entwürfe“. Gesendet wird er nur von der Person oder nach ihrer Bestätigung."
}

struct EmailDraftCreateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String?
        var to: [String]?
        var cc: [String]?
        var bcc: [String]?
        var subject: String?
        var text: String
        var answers: String?
        var all: Bool?
        var signature: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "email.draft.create",
        summary: "Schreibt einen Mail-Entwurf ins Postfach, neu oder als Antwort auf eine Mail (answers). Sendet nichts: Die Person liest, ändert und sendet ihn",
        kind: .write, security: .localWrite,
        input: .object([
            "account": emailAccountProperty,
            "to": .array(of: .string(), "Empfänger; bei einer Antwort ohne Angabe der Absender der Mail"),
            "cc": .array(of: .string(), "Kopie an"), "bcc": .array(of: .string(), "Blindkopie an"),
            "subject": .string("Betreff; bei einer Antwort ohne Angabe „Re: …“"),
            "text": .string("Text des Entwurfs"),
            "answers": .string("Mail-ID, auf die der Entwurf antwortet (aus email.mails.list)"),
            "all": .boolean("Antwort an alle, Vorgabe false"),
            "signature": .boolean("Signatur des Kontos anhängen, Vorgabe true"),
        ], required: ["text"]),
        output: .freeObject(), example: "llmd email draft create --to mara@beispiel.de --subject Termin --text \"Passt Dienstag?\"", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> EmailDraftOutput {
        let app = context.app
        var draft: EmailDraft
        var account: EmailAccount
        var original: EmailMessage?
        if let reference = args.answers, !reference.isEmpty {
            let mail = try app.actionEmailMessage(reference)
            original = mail
            if let named = args.account { account = try app.actionEmailAccount(named) } else {
                guard let own = app.email.account(mail.accountID) else { throw RPCError.notFound("Das Konto dieser Mail gibt es nicht mehr.") }
                account = own
            }
            if args.signature == false { account.signature = "" }
            draft = app.email.replyDraft(to: mail, from: account, text: args.text, all: args.all ?? false, quote: true)
        } else {
            account = try app.actionEmailAccount(args.account)
            let text = args.signature == false ? args.text : MIMEComposer.withSignature(args.text, signature: account.signature)
            draft = EmailDraft(from: account.sender, to: [], subject: "", text: text)
        }
        if args.to != nil { draft.to = try EmailArgs.addresses(args.to, "to") }
        if args.cc != nil { draft.cc = try EmailArgs.addresses(args.cc, "cc") }
        if args.bcc != nil { draft.bcc = try EmailArgs.addresses(args.bcc, "bcc") }
        if let subject = args.subject { draft.subject = MIMEComposer.singleLine(subject) }
        let center = app.email
        let made = center.saveDraft(draft, account: account.id, answering: original?.id, fromAgent: context.channel != .ui)
        let kept = draft
        context.undoGroup.add(UndoStep(label: "Mail-Entwurf schreiben", undo: { [weak center] in center?.deleteDraft(made.id) },
                                       redo: { [weak center] in center?.saveDraft(kept, account: made.accountID, id: made.id, answering: made.answersID, fromAgent: made.isFromAgent) }))
        return EmailDraftOutput(id: made.id.uuidString, account: account.displayName)
    }
}

struct EmailDraftUpdateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var draft: String
        var to: [String]?
        var cc: [String]?
        var bcc: [String]?
        var subject: String?
        var text: String?
    }
    static let descriptor = ActionDescriptor(
        id: "email.draft.update", summary: "Ändert einen Mail-Entwurf: Empfänger, Betreff oder Text. Sendet nichts",
        kind: .write, security: .localWrite,
        input: .object([
            "draft": emailDraftProperty,
            "to": .array(of: .string(), "Empfänger (ersetzt alle)"), "cc": .array(of: .string(), "Kopie an (ersetzt alle)"),
            "bcc": .array(of: .string(), "Blindkopie an (ersetzt alle)"), "subject": .string("Betreff"), "text": .string("Der ganze neue Text"),
        ], required: ["draft"]),
        output: .freeObject(), example: "llmd email draft update --draft 1A2B… --subject \"Termin am Dienstag\"", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> EmailDraftOutput {
        let app = context.app
        let message = try app.actionEmailDraft(args.draft)
        try app.refuseOpenEmailDraft(message.id)
        let center = app.email
        let before = center.draftNow(from: message)
        var draft = before
        if args.to != nil { draft.to = try EmailArgs.addresses(args.to, "to") }
        if args.cc != nil { draft.cc = try EmailArgs.addresses(args.cc, "cc") }
        if args.bcc != nil { draft.bcc = try EmailArgs.addresses(args.bcc, "bcc") }
        if let subject = args.subject { draft.subject = MIMEComposer.singleLine(subject) }
        if let text = args.text { draft.text = text }
        let after = draft
        let fromAgent = message.isFromAgent || context.channel != .ui
        center.saveDraft(after, account: message.accountID, id: message.id, fromAgent: fromAgent)
        context.undoGroup.add(UndoStep(
            label: "Mail-Entwurf ändern",
            undo: { [weak center] in center?.saveDraft(before, account: message.accountID, id: message.id, fromAgent: message.isFromAgent) },
            redo: { [weak center] in center?.saveDraft(after, account: message.accountID, id: message.id, fromAgent: fromAgent) }
        ))
        return EmailDraftOutput(id: message.id.uuidString, account: center.account(message.accountID)?.displayName ?? "?")
    }
}

struct EmailDraftDeleteAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var draft: String
    }
    static let descriptor = ActionDescriptor(
        id: "email.draft.delete", summary: "Legt einen Mail-Entwurf in den Papierkorb", kind: .destructive, security: .destructive,
        input: .object(["draft": emailDraftProperty], required: ["draft"]),
        output: .freeObject(), example: "llmd email draft delete --draft 1A2B…"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let message = try context.app.actionEmailDraft(args.draft)
        return ActionPreflight(target: "Entwurf „\(message.subjectOrPlaceholder)“")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let message = try context.app.actionEmailDraft(args.draft)
        try context.app.refuseOpenEmailDraft(message.id)
        let center = context.app.email
        let draft = center.draftNow(from: message)
        center.deleteDraft(message.id)
        context.undoGroup.add(UndoStep(
            label: "Mail-Entwurf löschen",
            undo: { [weak center] in center?.saveDraft(draft, account: message.accountID, id: message.id, answering: message.answersID, fromAgent: message.isFromAgent) },
            redo: { [weak center] in center?.deleteDraft(message.id) }
        ))
        return OKOutput(id: message.id.uuidString, message: "Entwurf gelöscht")
    }
}

struct EmailDraftSendAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var draft: String
    }
    static let descriptor = ActionDescriptor(
        id: "email.draft.send",
        summary: "Sendet einen Mail-Entwurf. Geht nur nach Bestätigung durch die Person; die Rückfrage lässt sich nicht abschalten",
        kind: .destructive, security: ActionSecurity(readsUntrusted: true, sensitive: true, effect: .outbound),
        input: .object(["draft": emailDraftProperty], required: ["draft"]),
        output: .freeObject(), example: "llmd email draft send --draft 1A2B…", groups: ["email.core"]
    )
    static func draft(_ args: Args, context: ActionContext) throws -> (EmailMessage, EmailDraft) {
        let message = try context.app.actionEmailDraft(args.draft)
        try context.app.refuseOpenEmailDraft(message.id)
        let draft = context.app.email.draftNow(from: message)
        guard !draft.to.isEmpty else { throw RPCError.invalidParams("Der Entwurf hat noch keinen Empfänger.") }
        return (message, draft)
    }
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        EmailSendGate.preflight(try draft(args, context: context).1)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> EmailSendOutput {
        let (message, draft) = try draft(args, context: context)
        let center = context.app.email
        let permit = try EmailSendGate.agreed(to: draft, in: context)
        let original = message.answersID.flatMap(center.message)
        let result = try await mailCall {
            try await center.send(draft, from: message.accountID, permit: permit, answering: original, replacing: message.id)
        }
        return EmailSendOutput(id: result.message.id.uuidString, account: center.account(message.accountID)?.displayName ?? "?", to: draft.to.map(\.display),
                               cc: draft.cc.isEmpty ? nil : draft.cc.map(\.display), subject: draft.subject,
                               messageID: result.message.messageID, filedOnServer: result.filedOnServer)
    }
}

// MARK: - The inbox

struct EmailStudioOpenAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var account: String?
        var folder: String?
        var mail: String?
        var query: String?
    }
    static let descriptor = ActionDescriptor(
        id: "email.studio.open", summary: "Öffnet das Postfach in der App, auf Wunsch mit einem Konto, Ordner, einer Mail oder einer Suche", kind: .read, security: .plainRead,
        input: .object([
            "account": .string("E-Mail-Konto (ID, Name oder Adresse); ohne Angabe alle"),
            "folder": .choice(EmailFolder.allCases.map(\.rawValue), "Ordner, Vorgabe eingang"),
            "mail": .string("Mail-ID aus email.mails.list"), "query": .string("Suchwörter"),
        ]),
        output: .freeObject(), example: "llmd email studio open --folder entwuerfe", groups: ["email.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let account = try args.account.map { try app.actionEmailAccount($0) }
        let mail = try args.mail.map { try app.actionEmailMessage($0) }
        app.openEmailStudio(account: account?.id, folder: args.folder.flatMap(EmailFolder.init(rawValue:)), mail: mail?.id, query: args.query)
        return OKOutput(id: mail?.id.uuidString ?? account?.id.uuidString, message: "Postfach geöffnet")
    }
}
