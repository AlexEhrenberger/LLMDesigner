import AppKit
import Foundation
import LLMDProtocol

extension AppModel {
    /// An account by id, name or address. Without one: the only account there is.
    func actionEmailAccount(_ reference: String?) throws -> EmailAccount {
        let list = email.accountList
        guard let reference = reference?.trimmingCharacters(in: .whitespacesAndNewlines), !reference.isEmpty else {
            if list.count == 1 { return list[0] }
            if list.isEmpty { throw RPCError.notFound("Es gibt noch kein E-Mail-Konto. Lege eines mit email.account.add an.") }
            throw RPCError.ambiguous("Es gibt mehrere E-Mail-Konten; bitte account angeben.", candidates: list.map(\.id.uuidString))
        }
        if let id = UUID(uuidString: reference) {
            guard let account = email.account(id) else { throw RPCError.notFound("E-Mail-Konto \(reference) gibt es nicht.") }
            return account
        }
        let exact = list.filter {
            $0.address.caseInsensitiveCompare(reference) == .orderedSame || $0.name.caseInsensitiveCompare(reference) == .orderedSame
        }
        if exact.count == 1 { return exact[0] }
        let partial = list.filter { $0.displayName.localizedCaseInsensitiveContains(reference) || $0.address.localizedCaseInsensitiveContains(reference) }
        if exact.isEmpty, partial.count == 1 { return partial[0] }
        if exact.count + partial.count > 1 {
            throw RPCError.ambiguous("„\(reference)“ passt auf mehrere E-Mail-Konten; bitte die ID angeben.", candidates: (exact.isEmpty ? partial : exact).map(\.id.uuidString))
        }
        throw RPCError.notFound("Kein E-Mail-Konto heißt „\(reference)“.")
    }

    /// A stored mail by its id (from email.mails.list). Mails are only ever named by id: a subject is written by
    /// whoever sent it.
    func actionEmailMessage(_ reference: String) throws -> EmailMessage {
        guard let id = UUID(uuidString: reference.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw RPCError.invalidParams("„\(reference)“ ist keine Mail-ID. Die IDs stehen in email.mails.list.")
        }
        guard let message = email.message(id) else { throw RPCError.notFound("Mail \(reference) gibt es nicht.") }
        return message
    }

    /// A mail that is still a draft.
    func actionEmailDraft(_ reference: String) throws -> EmailMessage {
        let message = try actionEmailMessage(reference)
        guard message.direction == .draft else { throw RPCError.invalidParams("Diese Mail ist kein Entwurf.") }
        return message
    }

    /// The person has this draft open in the editor: what they type there must not race with an agent.
    func refuseOpenEmailDraft(_ id: UUID) throws {
        guard emailStudio.composer?.draftID == id else { return }
        throw RPCError.unavailable("Dieser Entwurf ist gerade im Postfach zum Schreiben offen.")
    }

    /// Shows the sign-in of an account in the app; only the person types the app password or signs in at Microsoft.
    func requestEmailSignIn(_ id: UUID) {
        email.signInRequest = id
        NSApp.activate()
    }
}

// MARK: - The inbox

extension AppModel {
    /// Opens the inbox, on request with an account, a folder, a mail or a search. A mail opens in the folder it lies in.
    func openEmailStudio(account: UUID? = nil, folder: EmailFolder? = nil, mail: UUID? = nil, query: String? = nil) {
        let studio = emailStudio
        if !emailStudioOpen {
            closeDocument()
            showChats()
        }
        for account in email.accountList { email.mailbox(account.id).loadIfNeeded() }
        if let account { studio.accountID = email.account(account) == nil ? nil : account }
        if let current = studio.accountID, email.account(current) == nil { studio.accountID = nil }
        if let folder {
            studio.folder = folder
            studio.selection = nil
        }
        if let query { studio.query = query }
        if let mail, let message = email.message(mail) {
            if let current = studio.accountID, current != message.accountID { studio.accountID = message.accountID }
            studio.folder = .of(message)
            studio.query = query ?? ""
            selectEmail(message)
        }
        emailStudioOpen = true
    }

    func closeEmailStudio() {
        keepEmailComposer()
        emailStudio.message = nil
        email.accounts.saveAll()
        emailStudioOpen = false
    }

    /// Takes an account out of the library, and what the inbox shows of it.
    func removeEmailAccount(_ id: UUID) {
        let studio = emailStudio
        if studio.composer?.accountID == id { studio.composer = nil }
        if studio.accountID == id { studio.accountID = nil }
        if let selected = studio.selection.flatMap(email.message), selected.accountID == id { studio.selection = nil }
        email.remove(id)
    }

    /// Shows a mail: it counts as read here from now on (the provider isn't told). A draft opens in the editor.
    func selectEmail(_ message: EmailMessage) {
        if emailStudio.composer?.draftID != message.id { keepEmailComposer(close: true) }
        emailStudio.selection = message.id
        if message.direction == .draft {
            openEmailDraft(message)
        } else if !message.isRead {
            email.change(message) { $0.isRead = true }
        }
    }

    /// New mails of all signed-in accounts (or one). Trouble with one account doesn't keep the others from fetching.
    func fetchEmail(account: UUID? = nil) async {
        let ids = account.map { [$0] } ?? email.accountList.map(\.id)
        var problems: [String] = []
        for id in ids where email.isSignedIn(id) && !email.busy.contains(id) {
            do {
                // What one run leaves behind comes with the next, up to a few hundred mails at a time.
                for _ in 0..<5 {
                    if try await email.fetch(id).remaining == 0 { break }
                }
            } catch is CancellationError {
                return
            } catch {
                problems.append("\(email.account(id)?.displayName ?? "Konto"): \(error.localizedDescription)")
            }
        }
        if !problems.isEmpty { emailStudio.report(problems.joined(separator: " "), isError: true) } else if emailStudio.messageIsError { emailStudio.report(nil) }
    }

    /// Mails from before the oldest ones here.
    func fetchOlderEmail() async {
        let studio = emailStudio
        let ids = (studio.accountID.map { [$0] } ?? email.accountList.map(\.id)).filter { email.isSignedIn($0) && !studio.reachedOldest.contains($0) }
        var problems: [String] = []
        for id in ids {
            do {
                if try await email.fetchOlder(id).remaining == 0 { studio.reachedOldest.insert(id) }
            } catch {
                problems.append("\(email.account(id)?.displayName ?? "Konto"): \(error.localizedDescription)")
            }
        }
        if !problems.isEmpty { studio.report(problems.joined(separator: " "), isError: true) }
    }

    /// Another folder or account: the mail on show goes, one being written is kept as a draft.
    func showEmailFolder(_ folder: EmailFolder) {
        keepEmailComposer(close: true)
        emailStudio.folder = folder
        emailStudio.selection = nil
    }

    func showEmailAccount(_ id: UUID?) {
        keepEmailComposer(close: true)
        emailStudio.accountID = id
        emailStudio.selection = nil
    }

    /// Done takes a mail out of the inbox; the next one in the list comes on show.
    func markEmail(_ message: EmailMessage, done: Bool) {
        let studio = emailStudio
        let list = studio.messages(email)
        let index = studio.selection == message.id ? list.firstIndex { $0.id == message.id } : nil
        email.change(message) {
            $0.isDone = done
            if done { $0.isRead = true }
        }
        guard let index, studio.composer == nil else { return }
        if let next = list[(index + 1)...].first ?? list[..<index].last { selectEmail(next) } else { studio.selection = nil }
    }

    /// Unread again; it leaves the screen, or looking at it would make it read at once.
    func markEmailUnread(_ message: EmailMessage) {
        if emailStudio.selection == message.id { emailStudio.selection = nil }
        email.change(message) { $0.isRead = false }
    }

    func deleteEmailDraft(_ message: EmailMessage) {
        guard emailStudio.composer?.draftID != message.id || emailStudio.composer?.isSending != true else { return }
        if emailStudio.composer?.draftID == message.id { emailStudio.composer = nil }
        if emailStudio.selection == message.id { emailStudio.selection = nil }
        email.deleteDraft(message.id)
    }

    // MARK: Writing

    /// The account a new mail goes out from: the chosen one, else the first that is signed in.
    private var emailSenderAccount: EmailAccount? {
        if let id = emailStudio.accountID, let account = email.account(id) { return account }
        return email.accountList.first { email.isSignedIn($0.id) } ?? email.accountList.first
    }

    func composeEmail(to: String = "", subject: String = "") {
        guard let account = emailSenderAccount else { return }
        keepEmailComposer(close: true)
        let draft = EmailDraft(from: account.sender, to: [], subject: subject, text: MIMEComposer.withSignature("", signature: account.signature))
        let composer = EmailComposer(draft, accountID: account.id)
        composer.to = to
        composer.markKept()
        emailStudio.selection = nil
        emailStudio.composer = composer
    }

    func replyToEmail(_ message: EmailMessage, all: Bool) {
        guard let account = email.account(message.accountID) else { return }
        keepEmailComposer(close: true)
        let composer = EmailComposer(email.replyDraft(to: message, from: account, text: "", all: all, quote: true), accountID: account.id)
        composer.answersID = message.id
        emailStudio.composer = composer
    }

    /// Whether ⌘R, ⇧⌘R and ⇧⌘N in the menu mean mails: the mailbox is open, has an account, and the mini chat, which has
    /// answers of its own to regenerate, isn't in front.
    var emailHasShortcuts: Bool { emailStudioOpen && !email.accountList.isEmpty && !miniChat.isKey }

    /// The mail that is being read. Not while one is being written: ⌘R must not swap the editor for another mail.
    private var emailBeingRead: EmailMessage? {
        guard emailStudio.composer == nil, let id = emailStudio.selection, let message = email.message(id), message.direction != .draft else { return nil }
        return message
    }

    var canReplyInEmailStudio: Bool { emailBeingRead != nil }

    func emailStudioReply(all: Bool) {
        guard let message = emailBeingRead else { return }
        replyToEmail(message, all: all)
    }

    /// A mail passed on with its files. They are read from the `.eml`, which takes a moment for large ones.
    func forwardEmail(_ message: EmailMessage) async {
        guard let account = email.account(message.accountID) else { return }
        keepEmailComposer(close: true)
        var draft = email.forwardDraft(of: message, from: account)
        if !message.attachments.isEmpty { draft.attachments = await email.content(of: message).files }
        emailStudio.composer = EmailComposer(draft, accountID: account.id)
    }

    private func openEmailDraft(_ message: EmailMessage) {
        guard emailStudio.composer?.draftID != message.id else { return }
        Task {
            let draft = await email.draft(from: message)
            // Meanwhile something else may have been chosen.
            guard emailStudio.selection == message.id, email.message(message.id) != nil else { return }
            let composer = EmailComposer(draft, accountID: message.accountID)
            composer.draftID = message.id
            composer.answersID = message.answersID
            composer.isFromAgent = message.isFromAgent
            emailStudio.composer = composer
        }
    }

    /// Keeps what stands in the editor as a draft, if anything was written. Returns whether a draft was written.
    @discardableResult
    func keepEmailComposer(close: Bool = false) -> Bool {
        guard let composer = emailStudio.composer else { return false }
        // A mail on its way isn't a draft any more.
        guard !composer.isSending else { return false }
        var kept = false
        if composer.hasChanges, let account = email.account(composer.accountID) {
            let record = email.saveDraft(composer.lenientDraft(from: account.sender), account: account.id, id: composer.draftID,
                                         answering: composer.answersID, fromAgent: composer.isFromAgent)
            composer.draftID = record.id
            composer.markKept()
            kept = true
        }
        if close { emailStudio.composer = nil }
        return kept
    }

    /// Throws the mail in the editor away; a kept draft goes to the Trash.
    func discardEmailComposer() {
        guard let composer = emailStudio.composer, !composer.isSending else { return }
        if let id = composer.draftID { email.deleteDraft(id) }
        emailStudio.composer = nil
        if emailStudio.folder == .drafts { emailStudio.selection = nil }
    }

    /// Sends the mail in the editor: only called by its "Senden" button, whose click is the person's yes to what
    /// stands there.
    func sendEmailComposer(permit: EmailSendPermit, draft: EmailDraft) async {
        let studio = emailStudio
        guard let composer = studio.composer, !composer.isSending else { return }
        // Kept first: should sending fail or the app end meanwhile, nothing written is lost.
        keepEmailComposer()
        composer.isSending = true
        composer.problem = nil
        do {
            let original = composer.answersID.flatMap(email.message)
            let result = try await email.send(draft, from: composer.accountID, permit: permit, answering: original, replacing: composer.draftID)
            composer.isSending = false
            if studio.composer === composer { studio.composer = nil }
            if studio.folder == .drafts { studio.selection = nil }
            var text = "Gesendet an \(draft.recipients.map(\.address).joined(separator: ", "))."
            if result.filedOnServer == false { text += " Die Kopie ließ sich beim Anbieter nicht ablegen; in der Bibliothek liegt sie." }
            studio.report(text)
        } catch {
            composer.isSending = false
            composer.problem = error.localizedDescription
            // Something else may be on show by now; the mail lies among the drafts.
            if !emailStudioOpen || studio.composer !== composer {
                studio.report("Die Mail „\(draft.subject)“ wurde nicht gesendet und liegt bei den Entwürfen. \(error.localizedDescription)", isError: true)
            }
        }
    }
}

/// Addresses as a person or a model writes them: "mara@beispiel.de", "Mara <mara@beispiel.de>", several in one
/// string separated by commas.
enum EmailArgs {
    static func addresses(_ values: [String]?, _ name: String) throws -> [EmailAddress] {
        // A line end has no place in a recipient. Read as a list, "kai@x.de\nBcc: y@z.de" would turn into a group
        // and quietly send to someone else.
        if let broken = (values ?? []).first(where: { $0.unicodeScalars.contains { CharacterSet.newlines.union(.controlCharacters).contains($0) } }) {
            throw RPCError.invalidParams("\(name): „\(MIMEComposer.singleLine(broken))“ enthält einen Zeilenumbruch.")
        }
        let list = (values ?? []).flatMap { EmailAddress.parseList($0) }
        let given = (values ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if list.isEmpty, !given.isEmpty {
            throw RPCError.invalidParams("\(name): „\(given[0])“ ist keine E-Mail-Adresse.")
        }
        if let invalid = list.first(where: { !$0.isValid }) {
            throw RPCError.invalidParams("\(name): „\(invalid.address)“ ist keine gültige E-Mail-Adresse.")
        }
        return list
    }

    static func provider(_ text: String?, address: String) throws -> EmailProvider {
        guard let text = text?.trimmingCharacters(in: .whitespaces).lowercased(), !text.isEmpty else {
            guard let guess = EmailProvider.guess(for: address) else {
                throw RPCError.invalidParams("Bitte provider angeben: gmail, applemail, outlook oder icloud. Für ein Exchange-Postfach einer Hochschule oder Firma ist applemail (über das Programm Apple Mail) meist der einfachste Weg.")
            }
            return guess
        }
        guard let provider = EmailProvider(rawValue: text) else {
            throw RPCError.invalidParams("„\(text)“ ist kein Anbieter. Möglich: gmail, applemail, outlook, icloud.")
        }
        return provider
    }
}
