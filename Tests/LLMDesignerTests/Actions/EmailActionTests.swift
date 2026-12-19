import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

/// What an approval dialog was asked, for tests that look at it.
@MainActor
private final class Questions {
    var asked: [ApprovalRequest] = []
}

/// What went to Microsoft's token endpoint.
private final class TokenRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [(url: String, body: String)] = []

    func add(_ request: URLRequest) {
        let entry = (request.url?.absoluteString ?? "", String(decoding: request.httpBody ?? Data(), as: UTF8.self))
        lock.withLock { _requests.append(entry) }
    }

    var all: [(url: String, body: String)] { lock.withLock { _requests } }
}

extension ActionSuites {
/// Every E-Mail action through the registry, against a scripted provider: no network, no keychain, no window. The
/// shared model keeps accounts of other tests, so each test makes accounts with addresses of its own and removes them.
@MainActor
@Suite("E-Mail: Actions", .serialized)
struct EmailActionTests {
    let h = ActionHarness()
    /// As Google shows it, in groups of four; the password itself has no blanks.
    static let appPassword = "abcdefghijklmnop"
    static let clientID = "1a2b3c4d-1111-2222-3333-444455556666"

    private func unique(_ domain: String) -> String {
        "test-\(UUID().uuidString.prefix(8).lowercased())@\(domain)"
    }

    /// The scripted provider for one test; afterwards the shared model is cut off from the network again.
    private func withProvider(_ user: String, password: String = appPassword, _ body: (FakeMailProvider) async throws -> Void) async throws {
        let center = h.app.email
        let provider = FakeMailProvider(user: user, password: password)
        let before = center.transport
        center.transport = provider.factory
        defer { center.transport = before }
        try await body(provider)
    }

    /// A new account over the registry, signed in with the code of the app's own dialog if asked.
    private func account(_ address: String, signIn: Bool = false, extra: [String: JSONValue] = [:]) async throws -> UUID {
        var args: [String: JSONValue] = ["address": .string(address), "senderName": "Mara Beispiel"]
        args.merge(extra) { _, new in new }
        let made = try await h.call("email.account.add", .object(args))
        let id = try #require(UUID(uuidString: made["id"]?.stringValue ?? ""))
        if signIn { try await h.app.email.signIn(id, appPassword: "abcd efgh ijkl mnop") }
        return id
    }

    private func mail(from: String = "Kai Muster <kai@example.org>", to: String, subject: String, text: String, messageID: String,
                      date: String, extra: String = "") -> String {
        "From: \(from)\nTo: \(to)\nSubject: \(subject)\nDate: \(date)\nMessage-ID: \(messageID)\n\(extra)MIME-Version: 1.0\nContent-Type: text/plain; charset=utf-8\n\n\(text)\n"
    }

    /// An HTML mail with a tracking picture and an attachment, without a Date line (the server's date counts).
    private func invoice(to: String) -> String {
        """
        From: =?utf-8?Q?J=C3=B6rg?= <joerg@example.org>
        To: \(to)
        Subject: =?utf-8?Q?Rechnung_f=C3=BCr_M=C3=A4rz?=
        Message-ID: <t2@example.org>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="b1"

        --b1
        Content-Type: text/html; charset=utf-8

        <p>Anbei die <b>Rechnung</b>.</p><img src="https://tracker.example.org/x.gif">
        --b1
        Content-Type: application/pdf; name="rechnung.pdf"
        Content-Disposition: attachment; filename="rechnung.pdf"
        Content-Transfer-Encoding: base64

        JVBERi0xLjQK
        --b1--
        """
    }

    /// A Gmail account with three fetched mails: "Termin Dienstag" from Kai, the invoice from Jörg, "Ausflug" from Eva
    /// to several people with a Reply-To.
    private func withMailbox(_ body: (UUID, String, FakeMailProvider) async throws -> Void) async throws {
        let address = unique("gmail.com")
        try await withProvider(address) { provider in
            provider.deliverToInbox(mail(to: address, subject: "Termin Dienstag", text: "Passt Dienstag um zehn?", messageID: "<t1@example.org>",
                                         date: "Thu, 3 Dec 2026 10:11:12 +0100"))
            provider.deliverToInbox(invoice(to: address))
            provider.deliverToInbox(mail(from: "Eva <eva@example.org>", to: "\(address), kai@example.org", subject: "Ausflug", text: "Wer kommt mit?",
                                         messageID: "<t3@example.org>", date: "Thu, 3 Dec 2026 11:00:00 +0100",
                                         extra: "Cc: tom@example.org\nReply-To: Eva Liste <liste@example.org>\nReferences: <t0@example.org>\n"))
            let id = try await account(address, signIn: true)
            defer { h.app.email.remove(id) }
            let fetched = try await h.call("email.fetch", ["account": .string(id.uuidString)])
            #expect(fetched["new"] == 3)
            try await body(id, address, provider)
        }
    }

    private func storedMail(_ id: String, account: UUID) throws -> [String: Any] {
        let url = AppLibrary.current.url.appendingPathComponent("E-Mail/\(account.uuidString)/Mails/\(id).json")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return object?["mail"] as? [String: Any] ?? [:]
    }

    // MARK: Accounts

    @Test func accountsAreSetUpForAllThreeProviders() async throws {
        let icloud = unique("icloud.com"), gmail = unique("gmail.com"), outlook = unique("outlook.de"), work = unique("firma.example")
        let a = try await h.call("email.account.add", ["address": .string(icloud), "name": "Privat", "senderName": "Mara Beispiel"])
        let b = try await h.call("email.account.add", ["address": .string(gmail)])
        let c = try await h.call("email.account.add", ["address": .string(outlook)])
        let d = try await h.call("email.account.add", ["address": .string(work), "provider": "outlook", "clientID": .string(Self.clientID), "tenant": "organizations"])
        let ids = [a, b, c, d].compactMap { $0["id"]?.stringValue.flatMap(UUID.init(uuidString:)) }
        defer { for id in ids { h.app.email.remove(id) } }
        #expect(ids.count == 4)
        #expect(a["account"]?["provider"] == "icloud")
        #expect(a["account"]?["name"] == "Privat")
        #expect(a["account"]?["signedIn"] == false)
        #expect(a["next"]?.stringValue?.contains("email.account.signIn") == true)
        #expect(b["account"]?["provider"] == "gmail")
        #expect(c["account"]?["provider"] == "outlook")
        #expect(c["next"]?.stringValue?.contains("Client-ID") == true)
        #expect(d["account"]?["provider"] == "outlook")

        let listed = try await h.call("email.accounts.list")
        let listedIDs = Set(listed["accounts"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? [])
        #expect(Set(ids.map(\.uuidString)).isSubset(of: listedIDs))

        // In the library as E-Mail/<id>/konto.json, with German keys and without any secret.
        h.app.email.saveAll()
        let url = AppLibrary.current.url.appendingPathComponent("E-Mail/\(ids[3].uuidString)/konto.json")
        let stored = (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["konto"] as? [String: Any]
        #expect(stored?["anbieter"] as? String == "outlook")
        #expect(stored?["adresse"] as? String == work)
        #expect(stored?["clientID"] as? String == Self.clientID)
        #expect(stored?["mandant"] as? String == "organizations")

        #expect(await h.errorCode("email.account.add", ["address": "keine-adresse"]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("email.account.add", ["address": "mara@firma.example"]) == RPCError.invalidParamsCode, "Anbieter nicht zu erkennen")
        #expect(await h.errorCode("email.account.add", ["address": "mara@firma.example", "provider": "yahoo"]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("email.account.add", ["address": .string(gmail.uppercased())]) == RPCError.invalidParamsCode, "gibt es schon")
        #expect(await h.errorCode("email.account.add", ["address": .string(unique("outlook.com")), "clientID": "meine-app"]) == RPCError.invalidParamsCode)

        // Adding is undone like any other change.
        let undoable = try await h.call("email.account.add", ["address": .string(unique("me.com"))])
        let undoableID = try #require(undoable["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
        try await h.call("writer.edit.undo")
        #expect(h.app.email.account(undoableID) == nil)
    }

    @Test func accountsChangeAndRefuseWhatDoesNotFit() async throws {
        let address = unique("gmail.com")
        let name = "Arbeit \(UUID().uuidString.prefix(6))"
        let id = try await account(address)
        defer { h.app.email.remove(id) }
        let changed = try await h.call("email.account.update", ["account": .string(address), "name": .string(name), "senderName": "Mara\nBeispiel",
                                                                "signature": "Viele Grüße\nMara"])
        #expect(changed["name"]?.stringValue == name)
        #expect(h.app.email.account(id)?.senderName == "Mara Beispiel", "ein Name ohne Zeilenende")
        #expect(h.app.email.account(id)?.signature == "Viele Grüße\nMara")
        // By name, by a piece of the address, by id.
        #expect(try await h.call("email.account.update", ["account": .string(name)])["id"]?.stringValue == id.uuidString)
        #expect(try await h.call("email.account.update", ["account": .string(String(address.prefix(13)))])["id"]?.stringValue == id.uuidString)
        try await h.call("writer.edit.undo")
        try await h.call("writer.edit.undo")
        try await h.call("writer.edit.undo")
        #expect(h.app.email.account(id)?.name == "")
        #expect(await h.errorCode("email.account.update", ["account": .string(address), "clientID": .string(Self.clientID)]) == RPCError.invalidParamsCode,
                "Gmail braucht keine Client-ID")
        #expect(await h.errorCode("email.account.update", ["account": "niemand@nirgends.example"]) == RPCError.notFoundCode)
        #expect(await h.errorCode("email.mails.list", ["account": "niemand@nirgends.example"]) == RPCError.notFoundCode)
    }

    @Test func signingInHappensOnlyInTheApp() async throws {
        let address = unique("icloud.com")
        let id = try await account(address)
        defer {
            h.app.email.remove(id)
            h.app.email.signInRequest = nil
        }
        let result = try await h.call("email.account.signIn", ["account": .string(address)])
        #expect(result["id"]?.stringValue == id.uuidString)
        #expect(h.app.email.signInRequest == id)
        #expect(!h.app.email.isSignedIn(id))
        // No action takes a password or a token, and none asks for one.
        let email = h.registry.descriptors.filter { $0.id.hasPrefix("email.") }
        #expect(email.count == 16)
        for descriptor in email {
            let schema = String(decoding: try JSONEncoder().encode(descriptor.input), as: UTF8.self).lowercased()
            for word in ["\"password\"", "\"passwort\"", "\"token\"", "\"secret\"", "\"apppassword\""] {
                #expect(!schema.contains(word), "\(descriptor.id): \(word)")
            }
        }
    }

    @Test func theAppPasswordIsCheckedAtTheServerAndKeptOnlyInTheKeychain() async throws {
        let address = unique("icloud.com")
        let local = String(address.split(separator: "@")[0])
        // iCloud often takes only the part before the "@" as login.
        try await withProvider(local) { provider in
            let id = try await account(address)
            defer { h.app.email.remove(id) }
            let center = h.app.email
            do {
                try await center.signIn(id, appPassword: "falsch-neutral")
                Issue.record("Ein falsches App-Passwort darf nicht gespeichert werden.")
            } catch {
                #expect(!error.localizedDescription.contains("falsch-neutral"))
                #expect(error.localizedDescription.contains("imap.mail.me.com"))
            }
            #expect(!center.isSignedIn(id))
            #expect(center.credentials.secret(for: id) == nil)

            try await center.signIn(id, appPassword: "abcd efgh ijkl mnop")
            #expect(center.isSignedIn(id))
            #expect(center.account(id)?.userName == local)
            #expect(center.credentials.secret(for: id) == .appPassword(Self.appPassword))
            #expect(provider.imapLines.contains { $0.contains("LOGIN \"\(address)\"") })
            #expect(provider.imapLines.contains { $0.contains("LOGIN \"\(local)\"") })

            // Nothing of it in the library, in a result or in the log.
            center.saveAll()
            let folder = AppLibrary.current.url.appendingPathComponent("E-Mail/\(id.uuidString)")
            let files = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
            #expect(!files.isEmpty)
            for file in files where !file.hasDirectoryPath {
                let content = try String(contentsOf: file, encoding: .utf8)
                #expect(!content.contains(Self.appPassword))
            }
            let listed = try await h.call("email.accounts.list")
            #expect(listed.jsonLine().contains(id.uuidString))
            #expect(!listed.jsonLine().contains(Self.appPassword))
            let log = h.registry.log.entries.map { "\($0.target ?? "") \($0.error ?? "")" }.joined(separator: " ")
            #expect(!log.contains(Self.appPassword))
        }
    }

    // MARK: Fetching and reading

    @Test func newMailsAreFetchedIntoTheLibrary() async throws {
        try await withMailbox { id, address, provider in
            let center = h.app.email
            center.mailbox(id).flush()
            let messages = center.mailbox(id).messages(loaded: true)
            #expect(messages.count == 3)
            // Only counts and ids come back from fetching; the mails are read with email.mails.list.
            let again = try await h.call("email.fetch", ["account": .string(address)])
            #expect(again["new"] == 0)
            #expect(!again.jsonLine().contains("Termin"))
            // The message as it came and what was read from it lie side by side.
            let folder = AppLibrary.current.url.appendingPathComponent("E-Mail/\(id.uuidString)/Mails")
            for message in messages {
                #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(message.id.uuidString).json").path))
                #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(message.id.uuidString).eml").path))
            }
            #expect(center.account(id)?.sync["INBOX"] == EmailFolderSync(uidValidity: 41, lastUID: 103))
            #expect(center.account(id)?.lastFetch != nil)
            // Left unread at the provider.
            #expect(!provider.imapLines.contains { $0.uppercased().contains("STORE") || $0.uppercased().contains("SELECT") })

            // Without an account: every signed-in one; one account's trouble doesn't stop the others.
            provider.deliverToInbox(mail(to: address, subject: "Nachtrag", text: "Noch etwas.", messageID: "<t4@example.org>", date: "Thu, 3 Dec 2026 12:00:00 +0100"))
            let all = try await h.call("email.fetch")
            let mine = all["accounts"]?.arrayValue?.first { $0["accountID"]?.stringValue == id.uuidString }
            #expect(mine?["new"] == 1)
            #expect(mine?["newIDs"]?.arrayValue?.count == 1)
            // The same mail twice (same Message-ID, new number after a server move) is kept once.
            provider.uidValidity = 99
            #expect(try await h.call("email.fetch", ["account": .string(address)])["new"] == 0)
        }
    }

    @Test func mailsAreListedReadAndMarked() async throws {
        try await withMailbox { id, address, _ in
            let account: JSONValue = .string(id.uuidString)
            let list = try await h.call("email.mails.list", ["account": account])
            #expect(list["count"] == 3)
            let mails = list["mails"]?.arrayValue ?? []
            #expect(mails.compactMap { $0["subject"]?.stringValue } == ["Ausflug", "Termin Dienstag", "Rechnung für März"])
            let termin = try #require(mails.first { $0["subject"] == "Termin Dienstag" })
            #expect(termin["from"] == "Kai Muster <kai@example.org>")
            #expect(termin["preview"] == "Passt Dienstag um zehn?")
            #expect(termin["done"] == false)
            let invoice = try #require(mails.first { $0["subject"] == "Rechnung für März" })
            #expect(invoice["attachments"] == 1)

            #expect(try await h.call("email.mails.list", ["account": account, "query": "kai dienstag"])["count"] == 1)
            #expect(try await h.call("email.mails.list", ["account": .string(address), "since": "2026-12-04"])["count"] == 0)
            #expect(try await h.call("email.mails.list", ["account": account, "direction": "ausgang"])["count"] == 0)
            #expect(try await h.call("email.mails.list", ["account": account, "limit": 1])["mails"]?.arrayValue?.count == 1)
            #expect(await h.errorCode("email.mails.list", ["since": "Dienstag"]) == RPCError.invalidParamsCode)
            #expect(await h.errorCode("email.mails.list", ["status": "gelesen"]) == RPCError.invalidParamsCode)

            let mailID = try #require(invoice["id"]?.stringValue)
            let read = try await h.call("email.mail.read", ["mail": .string(mailID)])
            #expect(read["text"]?.stringValue?.contains("Anbei die Rechnung.") == true)
            #expect(read["text"]?.stringValue?.contains("tracker") == false)
            #expect(read["textFromHTML"] == true)
            #expect(read["attachments"]?.arrayValue?.first?["name"] == "rechnung.pdf")
            #expect(read["attachments"]?.arrayValue?.first?["size"] == 9)
            #expect(read["from"] == "Jörg <joerg@example.org>")
            #expect(read["messageID"] == "<t2@example.org>")

            try await h.call("email.mail.mark", ["mail": .string(mailID), "done": true])
            #expect(try await h.call("email.mails.list", ["account": account])["count"] == 2)
            #expect(try await h.call("email.mails.list", ["account": account, "status": "erledigt"])["count"] == 1)
            try await h.call("writer.edit.undo")
            let markedID = try #require(UUID(uuidString: mailID))
            #expect(h.app.email.message(markedID)?.isDone == false)

            // Stored with the library's German keys.
            h.app.email.mailbox(id).flush()
            let stored = try storedMail(mailID, account: id)
            #expect(stored["betreff"] as? String == "Rechnung für März")
            #expect(stored["richtung"] as? String == "eingang")
            #expect(stored["ausHTML"] as? Bool == true)
            #expect((stored["anhaenge"] as? [Any])?.count == 1)

            // Mails are named by id only: a subject is written by whoever sent the mail.
            #expect(await h.errorCode("email.mail.read", ["mail": "Rechnung für März"]) == RPCError.invalidParamsCode)
            #expect(await h.errorCode("email.mail.read", ["mail": .string(UUID().uuidString)]) == RPCError.notFoundCode)
        }
    }

    @Test func mailStaysAwayFromMCPAndFromCometAPI() async throws {
        try await withMailbox { id, address, provider in
            let mailID = try #require(h.app.email.mailbox(id).messages(loaded: true).first?.id.uuidString)
            let closed: [(String, JSONValue)] = [("email.mails.list", [:]), ("email.mail.read", ["mail": .string(mailID)]),
                                                 ("email.reply", ["mail": .string(mailID), "text": "Ja"])]
            for (action, args) in closed {
                #expect(await h.errorCode(action, args, channel: .mcp) == RPCError.deniedCode, "\(action) über MCP")
            }
            // What has no contents stays open.
            _ = try await h.call("email.accounts.list", channel: .mcp)

            // A model outside this Mac reaches no part of the module, whatever the run allows.
            let run = h.registry.runState(id: "fern-\(UUID().uuidString)", channel: .chat)
            run.modelIsRemote = true
            run.approval = .allowAll
            let send: JSONValue = ["account": .string(address), "to": ["kai@example.org"], "subject": "x", "text": "y"]
            for (action, args) in [("email.accounts.list", [:]), ("email.fetch", [:]), ("email.mails.list", [:]), ("email.send", send)] as [(String, JSONValue)] {
                #expect(await h.errorCode(action, args, channel: .chat, run: run.id) == RPCError.deniedCode, "\(action) mit CometAPI")
            }
            let refusal = h.registry.log.entries.last { $0.action == "email.accounts.list" && $0.channel == .chat }
            #expect(refusal?.error == FinanceFirewall.emailReason)
            #expect(provider.deliveries.isEmpty)
        }
        #expect(FinanceFirewall.isLockedAction("email.fetch"))
        #expect(FinanceFirewall.isLockedTool("email_mails_list"))
        #expect(!FinanceFirewall.isLockedTool("emails_list"))
        let library = AppLibrary.current.url
        #expect(FinanceFirewall.pathReachesFinance(library.appendingPathComponent("E-Mail/x/Mails/y.eml").path, library: library))

        // Not even offered as tools, and a chat that read mail doesn't go out.
        var chat = Chat(title: "Mail \(UUID().uuidString)", modelId: "qwen3.5-27b")
        chat.actionGroups = ["email.core", "notes.core"]
        let all = try #require(ChatActionTools(registry: h.registry, chat: chat))
        #expect(all.actions.contains { $0.id == "email.send" })
        let shut = try #require(ChatActionTools(registry: h.registry, chat: chat, excludingFinance: true))
        #expect(!shut.actions.contains { FinanceFirewall.isEmailAction($0.id) })
        #expect(shut.actions.contains { $0.id == "notes.note.list" })
        var answer = ChatMessage(role: .assistant, content: "Du hast drei Mails.", model: "lokal")
        var step = ToolStep(kind: .action, argument: "email.mails.list")
        step.status = .done
        answer.toolSteps = [step]
        chat.messages = [ChatMessage(role: .user, content: "Was ist neu?"), answer]
        #expect(FinanceFirewall.touchesFinance(chat))
    }

    // MARK: Sending

    @Test func aMailGoesOutOnlyAfterAYes() async throws {
        let address = unique("gmail.com")
        try await withProvider(address) { provider in
            let id = try await account(address, signIn: true, extra: ["signature": "Mara Beispiel\nTel. 0000"])
            defer { h.app.email.remove(id) }
            let questions = Questions()
            h.registry.approval.presenter = { request in
                questions.asked.append(request)
                return false
            }
            let args: JSONValue = ["account": .string(address), "to": ["Kai Muster <kai@example.org>", "eva@example.org"], "bcc": ["chef@example.org"],
                                   "subject": "Grüße zum Termin", "text": "Hallo Kai,\n\npasst Dienstag.\n.\nMara"]
            // Outside the app's own controls every mail asks, and a no sends nothing.
            for channel in [ActionChannel.cli, .chat] {
                #expect(await h.errorCode("email.send", args, channel: channel) == RPCError.deniedCode)
            }
            // Even a chat that may do everything without asking.
            let run = h.registry.runState(id: "frei-\(UUID().uuidString)", channel: .chat)
            run.approval = .allowAll
            #expect(await h.errorCode("email.send", args, channel: .chat, run: run.id) == RPCError.deniedCode)
            #expect(questions.asked.count == 3)
            #expect(provider.deliveries.isEmpty)
            #expect(!provider.hosts.contains("smtp.gmail.com"))
            let question = try #require(questions.asked.first)
            // Where the setting would have let it through, the mail itself asks.
            #expect(questions.asked.last?.reason == EmailSendGate.reason)
            #expect(question.target == "Von \(address) an kai@example.org, eva@example.org, chef@example.org")
            #expect(question.fullText?.contains("Bcc: chef@example.org") == true)
            #expect(question.fullText?.contains("passt Dienstag.") == true)

            // Yes: it goes out, and a copy stays in the library.
            questions.asked = []
            h.registry.approval.presenter = { request in
                questions.asked.append(request)
                return true
            }
            let sent = try await h.call("email.send", args)
            #expect(questions.asked.count == 1)
            #expect(sent["subject"] == "Grüße zum Termin")
            #expect(sent["filedOnServer"] == nil, "Gmail legt die Kopie selbst ab")
            let delivery = try #require(provider.deliveries.first)
            #expect(delivery.from == address)
            #expect(delivery.recipients == ["kai@example.org", "eva@example.org", "chef@example.org"])
            let entity = MIME.parse(delivery.data)
            #expect(entity.headers.decoded("Subject") == "Grüße zum Termin")
            #expect(entity.headers["From"] == "Mara Beispiel <\(address)>")
            #expect(entity.headers["To"] == "Kai Muster <kai@example.org>, eva@example.org")
            #expect(entity.headers["Bcc"] == nil)
            #expect(MIME.read(entity).text == "Hallo Kai,\n\npasst Dienstag.\n.\nMara\n\n--\nMara Beispiel\nTel. 0000")
            #expect(provider.appended.isEmpty)
            #expect(!sent.jsonLine().contains(Self.appPassword))

            let copyID = try #require(UUID(uuidString: sent["id"]?.stringValue ?? ""))
            let copy = try #require(h.app.email.message(copyID))
            #expect(copy.direction == .outgoing)
            #expect(copy.isDone)
            #expect(copy.messageID == sent["messageID"]?.stringValue)
            #expect(copy.bcc.map(\.address) == ["chef@example.org"])
            #expect(try await h.call("email.mails.list", ["account": .string(address), "direction": "ausgang", "status": "alle"])["count"] == 1)
            #expect(try await h.call("email.mails.list", ["account": .string(address)])["count"] == 0, "Gesendetes ist nichts Offenes")

            // An action asks in the app's own controls as well: only the editor's "Senden" is a yes by itself.
            questions.asked = []
            _ = try await h.call("email.send", ["account": .string(address), "to": ["kai@example.org"], "subject": "Kurz", "text": "Ja.", "signature": false],
                                 channel: .ui)
            #expect(questions.asked.count == 1)
            #expect(provider.deliveries.count == 2)
            #expect(MIME.read(MIME.parse(provider.deliveries[1].data)).text == "Ja.")

            #expect(await h.errorCode("email.send", ["account": .string(address), "to": ["kein-empfaenger"], "subject": "x", "text": "y"]) == RPCError.invalidParamsCode)
            #expect(await h.errorCode("email.send", ["account": .string(address), "to": [], "subject": "x", "text": "y"]) == RPCError.invalidParamsCode)
            #expect(await h.errorCode("email.send", ["account": .string(address), "to": ["kai@example.org\r\nBcc: spion@example.org"], "subject": "x", "text": "y"])
                    == RPCError.invalidParamsCode)
            // A refusal of the server comes back as a readable error.
            provider.refusedRecipient = "niemand@example.org"
            do {
                try await h.call("email.send", ["account": .string(address), "to": ["niemand@example.org"], "subject": "x", "text": "y"])
                Issue.record("Ein abgelehnter Empfänger muss ein Fehler sein.")
            } catch let error as RPCError {
                #expect(error.code == RPCError.unavailableCode)
                #expect(error.message.contains("550"))
                #expect(!error.message.contains(Self.appPassword))
            }
            #expect(h.app.email.lastError(id)?.contains("550") == true)
            #expect(provider.deliveries.count == 2)
        }
    }

    @Test func anAnswerLandsInTheThread() async throws {
        try await withMailbox { id, address, provider in
            let messages = h.app.email.mailbox(id).messages(loaded: true)
            let trip = try #require(messages.first { $0.subject == "Ausflug" })
            let answer = try await h.call("email.reply", ["mail": .string(trip.id.uuidString), "text": "Ich komme mit!", "all": true])
            #expect(answer["subject"] == "Re: Ausflug")
            let delivery = try #require(provider.deliveries.last)
            // To the Reply-To, the others in copy, never to oneself.
            #expect(delivery.recipients == ["liste@example.org", "kai@example.org", "tom@example.org"])
            #expect(!delivery.recipients.contains(address))
            let entity = MIME.parse(delivery.data)
            #expect(entity.headers["In-Reply-To"] == "<t3@example.org>")
            #expect(EmailMessage.messageIDs(entity.headers["References"]) == ["<t0@example.org>", "<t3@example.org>"])
            #expect(entity.headers.decoded("Subject") == "Re: Ausflug")
            let text = MIME.read(entity).text
            #expect(text.hasPrefix("Ich komme mit!"))
            #expect(text.contains("schrieb Eva <eva@example.org>:\n> Wer kommt mit?"))
            // The original knows its answer.
            let answerID = try #require(answer["id"]?.stringValue)
            #expect(h.app.email.message(trip.id)?.answeredBy?.uuidString == answerID)
            #expect(try await h.call("email.mail.read", ["mail": .string(trip.id.uuidString)])["answeredBy"]?.stringValue == answerID)
            #expect(try await h.call("email.mails.list", ["account": .string(address), "query": "Ausflug"])["mails"]?.arrayValue?.first?["answered"] == true)

            // Without "all" only to the sender; without the quote when asked.
            let meeting = try #require(messages.first { $0.subject == "Termin Dienstag" })
            _ = try await h.call("email.reply", ["mail": .string(meeting.id.uuidString), "text": "Ja.", "quote": false])
            let second = try #require(provider.deliveries.last)
            #expect(second.recipients == ["kai@example.org"])
            #expect(MIME.read(MIME.parse(second.data)).text == "Ja.")
            #expect(MIME.parse(second.data).headers.decoded("Subject") == "Re: Termin Dienstag")
            // An answer to an answer of one's own goes to the same people again.
            let sentID = try #require(UUID(uuidString: answerID))
            let sentCopy = try #require(h.app.email.message(sentID))
            _ = try await h.call("email.reply", ["mail": .string(sentCopy.id.uuidString), "text": "Nachtrag", "quote": false])
            #expect(provider.deliveries.last?.recipients == ["liste@example.org"])
        }
    }

    @Test func iCloudGetsItsSentCopy() async throws {
        let address = unique("icloud.com")
        try await withProvider(address) { provider in
            let id = try await account(address, signIn: true)
            defer { h.app.email.remove(id) }
            let sent = try await h.call("email.send", ["account": .string(address), "to": ["kai@example.org"], "subject": "Kopie", "text": "Text"])
            #expect(sent["filedOnServer"] == true)
            #expect(provider.appended.map(\.folder) == ["Sent Messages"])
            #expect(provider.appended.first?.data == provider.deliveries.first?.data)
            #expect(provider.smtpLines.contains("STARTTLS"))
            #expect(provider.hosts == ["imap.mail.me.com", "smtp.mail.me.com", "imap.mail.me.com"])
        }
    }

    @Test func outlookRenewsItsTokenAndKeepsTheNewOne() async throws {
        let address = unique("outlook.de")
        try await withProvider(address, password: "") { provider in
            provider.accessToken = "zugang-neutral"
            provider.deliverToInbox(mail(to: address, subject: "Hallo Outlook", text: "Text", messageID: "<o1@example.org>", date: "Thu, 3 Dec 2026 10:00:00 +0100"))
            let id = try await account(address, extra: ["clientID": .string(Self.clientID)])
            defer { h.app.email.remove(id) }
            let center = h.app.email
            // What the sign-in at Microsoft would have left in the keychain.
            try center.credentials.store(.oauth(refreshToken: "erneuern-alt"), for: id, label: "Test")
            let requests = TokenRequests()
            let before = center.tokenFetcher
            center.tokenFetcher = { request in
                requests.add(request)
                return Data(#"{"access_token":"zugang-neutral","refresh_token":"erneuern-neu","expires_in":3600}"#.utf8)
            }
            defer { center.tokenFetcher = before }

            let fetched = try await h.call("email.fetch", ["account": .string(address)])
            #expect(fetched["new"] == 1)
            #expect(center.credentials.secret(for: id) == .oauth(refreshToken: "erneuern-neu"))
            #expect(requests.all.count == 1)
            #expect(requests.all.first?.url == "https://login.microsoftonline.com/common/oauth2/v2.0/token")
            #expect(requests.all.first?.body.contains("grant_type=refresh_token") == true)
            #expect(requests.all.first?.body.contains("refresh_token=erneuern-alt") == true)
            #expect(requests.all.first?.body.contains("client_id=\(Self.clientID)") == true)
            #expect(provider.imapLines.contains { $0.contains("AUTHENTICATE XOAUTH2 ") })

            // The access token is good for its hour: sending needs no new one.
            _ = try await h.call("email.send", ["account": .string(address), "to": ["kai@example.org"], "subject": "x", "text": "y"])
            #expect(requests.all.count == 1)
            #expect(provider.smtpLines.contains { $0.hasPrefix("AUTH XOAUTH2 ") })
            #expect(provider.deliveries.count == 1)

            // Neither token shows up in a result or the log.
            let log = h.registry.log.entries.map { "\($0.target ?? "") \($0.error ?? "")" }.joined(separator: " ")
            for secret in ["zugang-neutral", "erneuern-alt", "erneuern-neu"] {
                #expect(!log.contains(secret))
                #expect(!fetched.jsonLine().contains(secret))
            }
        }
    }

    @Test func aMicrosoftRefusalNamesNoToken() async throws {
        let address = unique("hotmail.de")
        try await withProvider(address, password: "") { _ in
            let id = try await account(address, extra: ["clientID": .string(Self.clientID)])
            defer { h.app.email.remove(id) }
            let center = h.app.email
            try center.credentials.store(.oauth(refreshToken: "erneuern-alt"), for: id, label: "Test")
            let before = center.tokenFetcher
            center.tokenFetcher = { _ in Data(#"{"error":"invalid_grant","error_description":"AADSTS700082: The refresh token has expired."}"#.utf8) }
            defer { center.tokenFetcher = before }
            do {
                try await h.call("email.fetch", ["account": .string(address)])
                Issue.record("Ein abgelaufenes Token muss ein Fehler sein.")
            } catch let error as RPCError {
                #expect(error.message.contains("invalid_grant"))
                #expect(error.message.contains("neu anmelden"))
                #expect(!error.message.contains("erneuern-alt"))
            }
            // Not signed in at all: a clear word instead of a server's.
            center.credentials.remove(for: id)
            do {
                try await h.call("email.fetch", ["account": .string(address)])
                Issue.record("Ohne Anmeldung darf nichts abgeholt werden.")
            } catch let error as RPCError {
                #expect(error.code == RPCError.unavailableCode)
                #expect(error.message.contains("noch nicht angemeldet"))
            }
        }
    }

    // MARK: Removing

    @Test func removingTakesAccountMailsAndSecret() async throws {
        try await withMailbox { id, address, _ in
            let questions = Questions()
            h.registry.approval.presenter = { request in
                questions.asked.append(request)
                return true
            }
            let folder = AppLibrary.current.url.appendingPathComponent("E-Mail/\(id.uuidString)")
            #expect(FileManager.default.fileExists(atPath: folder.path))
            try await h.call("email.account.remove", ["account": .string(address)])
            #expect(questions.asked.first?.target == address)
            #expect(questions.asked.first?.detail?.contains("3 Mails") == true)
            #expect(h.app.email.account(id) == nil)
            #expect(!h.app.email.isSignedIn(id))
            #expect(!FileManager.default.fileExists(atPath: folder.path))
            // The keychain entry goes in the background.
            for _ in 0..<100 where h.app.email.credentials.hasSecret(for: id) {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(!h.app.email.credentials.hasSecret(for: id))
            #expect(await h.errorCode("email.mails.list", ["account": .string(id.uuidString)]) == RPCError.notFoundCode)
        }
    }
}
}
