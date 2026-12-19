import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

/// Apple Mail in memory: accounts and one inbox, asked with the bridge's own scripts.
private final class FakeAppleMail: @unchecked Sendable {
    private let lock = NSLock()
    private var _mails: [(id: UInt32, isRead: Bool, source: String)] = []
    private var _calls: [(script: String, arguments: [String])] = []
    var accounts = [("konto-1", "Hochschule", "mara@hochschule.example"), ("konto-2", "Privat", "mara@beispiel.de")]

    func receive(_ id: UInt32, subject: String, isRead: Bool = false) {
        lock.withLock { _mails.append((id, isRead, "From: Sekretariat <info@hochschule.example>\nSubject: \(subject)\nMessage-ID: <am\(id)@example.org>\nDate: Thu, 3 Dec 2026 10:00:\(id % 60) +0100\n\nText \(id)\n")) }
    }

    var calls: [(script: String, arguments: [String])] { lock.withLock { _calls } }
    var sent: [[String]] { calls.filter { $0.script == AppleMailBridge.sendScript }.map(\.arguments) }

    var bridge: AppleMailBridge {
        AppleMailBridge { [self] script, arguments in
            lock.withLock {
                _calls.append((script, arguments))
                switch script {
                case AppleMailBridge.accountsScript:
                    return accounts.map { "\($0.0)\u{1F}\($0.1)\u{1F}\($0.2)\u{1E}" }.joined() + "\n"
                case AppleMailBridge.listScript:
                    let newest = _mails.sorted { $0.id > $1.id }.prefix(Int(arguments[1]) ?? 0)
                    return "\(_mails.count)\u{1E}" + newest.map { "\($0.id)\u{1F}\($0.isRead ? 1 : 0)\u{1F}\($0.source.utf8.count)\u{1E}" }.joined() + "\n"
                case AppleMailBridge.sourceScript:
                    return _mails.first { String($0.id) == arguments[1] }?.source ?? ""
                default:
                    return "gesendet\n"
                }
            }
        }
    }
}

extension ActionSuites {
/// The inbox and its one door to the outside, on the shared model.
@MainActor
@Suite("E-Mail: Postfach", .serialized)
struct EmailStudioTests {
    let h = ActionHarness()

    /// A signed-in Gmail account with a scripted provider; everything is put back afterwards.
    private func withAccount(_ mails: Int = 0, _ body: (EmailAccount, FakeMailProvider) async throws -> Void) async throws {
        let app = h.app
        let address = "postfach-\(UUID().uuidString.prefix(8).lowercased())@gmail.com"
        let provider = FakeMailProvider(user: address, password: "abcdefghijklmnop")
        for number in 0..<mails {
            provider.deliverToInbox("From: Kai <kai@example.org>\nTo: \(address)\nSubject: Nummer \(number)\nMessage-ID: <s\(number)-\(address)>\nDate: Thu, 3 Dec 2026 10:\(10 + number):00 +0100\n\nText \(number)\n")
        }
        let before = app.email.transport
        app.email.transport = provider.factory
        let account = app.email.add(EmailAccount(provider: .gmail, address: address))
        defer {
            app.emailStudio.composer = nil
            if app.emailStudioOpen { app.closeEmailStudio() }
            app.emailStudio.query = ""
            app.emailStudio.folder = .inbox
            app.emailStudio.unreadOnly = false
            app.removeEmailAccount(account.id)
            app.email.transport = before
        }
        try await app.email.signIn(account.id, appPassword: "abcdefghijklmnop")
        if mails > 0 { _ = try await app.email.fetch(account.id) }
        try await body(account, provider)
    }

    // MARK: Sending needs the person

    @Test func noSettingLetsAnActionSendWithoutAQuestion() async throws {
        try await withAccount(1) { account, provider in
            let mail = try #require(h.app.email.allMessages(account: account.id).first)
            let draft = h.app.email.saveDraft(EmailDraft(from: account.sender, to: [EmailAddress(address: "kai@example.org")], subject: "Entwurf", text: "Text"), account: account.id)
            let approval = h.registry.approval
            var asked = 0
            approval.presenter = { _ in asked += 1; return false }
            approval.agentPresenter = { _ in asked += 1; return false }
            // Every level that can be set, for every channel and kind of action, stands on "allow".
            let settings = h.app.settings, key = "actionApprovalLevels"
            let levels = settings.string(forKey: key)
            defer { settings.set(levels, forKey: key) }
            for channel in ActionChannel.allCases {
                for kind in [ActionKind.read, .write, .destructive] { approval.setLevel(.allow, channel: channel, kind: kind, settings: settings) }
            }
            let calls: [(String, JSONValue)] = [
                ("email.send", ["account": .string(account.address), "to": ["kai@example.org"], "subject": "x", "text": "y"]),
                ("email.reply", ["mail": .string(mail.id.uuidString), "text": "y"]),
                ("email.draft.send", ["draft": .string(draft.id.uuidString)]),
            ]
            for (action, args) in calls {
                for channel in ActionChannel.allCases {
                    let run = h.registry.runState(id: "offen-\(UUID().uuidString)", channel: channel)
                    run.approval = .allowAll
                    let code = await h.errorCode(action, args, channel: channel, run: run.id)
                    #expect(code == RPCError.deniedCode, "\(action) über \(channel)")
                }
            }
            #expect(asked > 0)
            #expect(provider.deliveries.isEmpty)
            #expect(h.app.email.message(draft.id) != nil, "ein Nein lässt den Entwurf liegen")
        }
    }

    @Test func theYesCountsForExactlyTheMailThatWasShown() async throws {
        try await withAccount { account, provider in
            let center = h.app.email
            let draft = EmailDraft(from: account.sender, to: [EmailAddress(address: "kai@example.org")], subject: "Eins", text: "Text")
            var other = draft
            other.to = [EmailAddress(address: "spion@example.org")]
            let permit = EmailSendGate.pressedSend(draft)
            await #expect(throws: MailError.self) { _ = try await center.send(other, from: account.id, permit: permit) }
            #expect(provider.deliveries.isEmpty)

            // The draft changes while the question is open: nothing goes out.
            let kept = center.saveDraft(draft, account: account.id)
            h.registry.approval.presenter = { _ in
                center.saveDraft(other, account: account.id, id: kept.id)
                return true
            }
            #expect(await h.errorCode("email.draft.send", ["draft": .string(kept.id.uuidString)]) != nil)
            #expect(provider.deliveries.isEmpty)

            // Shown as it is and agreed to, it goes, and the draft with it.
            var shown: String?
            h.registry.approval.presenter = { request in shown = request.fullText; return true }
            let sent = try await h.call("email.draft.send", ["draft": .string(kept.id.uuidString)])
            #expect(shown?.contains("spion@example.org") == true)
            #expect(provider.deliveries.map(\.recipients) == [["spion@example.org"]])
            #expect(center.message(kept.id) == nil)
            #expect(sent["id"]?.stringValue.flatMap(UUID.init(uuidString:)).flatMap(center.message)?.direction == .outgoing)
        }
    }

    @Test func anAgentsQuestionCarriesTheWholeMail() throws {
        let text = String(repeating: "Zeile mit Inhalt. ", count: 60)
        let request = ApprovalRequest(action: "email.send", summary: "Sendet", channel: .agent, reason: EmailSendGate.reason, fullText: text)
        let back = try JSONDecoder().decode(AgentQuestion.self, from: JSONEncoder().encode(AgentQuestion(request)))
        #expect(back.fullText == text)
    }

    // MARK: Drafts

    @Test func draftsAreWrittenChangedAndDeleted() async throws {
        try await withAccount(1) { account, provider in
            let center = h.app.email
            let mail = try #require(center.allMessages(account: account.id).first)
            let made = try await h.call("email.draft.create", ["answers": .string(mail.id.uuidString), "text": "Passt."], channel: .chat)
            let id = try #require(made["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
            #expect(made["subject"] == nil, "der Betreff stammt von außen")
            let draft = try #require(center.message(id))
            #expect(draft.direction == .draft && draft.isFromAgent && draft.answersID == mail.id)
            #expect(draft.to.map(\.address) == ["kai@example.org"])
            #expect(draft.subject == "Re: Nummer 0")
            #expect(draft.inReplyTo == mail.messageID)

            try await h.call("email.draft.update", ["draft": .string(id.uuidString), "text": "Passt leider nicht."])
            #expect(center.message(id)?.text == "Passt leider nicht.")
            #expect(center.message(id)?.answersID == mail.id)
            try await h.call("writer.edit.undo")
            #expect(center.message(id)?.text.hasPrefix("Passt.") == true)

            #expect(try await h.call("email.mails.list", ["account": .string(account.address), "direction": "entwurf", "status": "alle"])["count"] == 1)
            #expect(await h.errorCode("email.draft.update", ["draft": .string(mail.id.uuidString), "text": "x"]) == RPCError.invalidParamsCode, "eine Mail ist kein Entwurf")

            // What the person has open in the editor stays theirs.
            h.app.openEmailStudio(mail: id)
            for _ in 0..<200 where h.app.emailStudio.composer == nil { try await Task.sleep(for: .milliseconds(10)) }
            #expect(h.app.emailStudio.composer?.isFromAgent == true)
            for (action, args) in [("email.draft.update", ["draft": .string(id.uuidString), "text": "x"]), ("email.draft.send", ["draft": .string(id.uuidString)]),
                                   ("email.draft.delete", ["draft": .string(id.uuidString)])] as [(String, JSONValue)] {
                #expect(await h.errorCode(action, args) == RPCError.unavailableCode, "\(action)")
            }
            h.app.closeEmailStudio()
            h.app.emailStudio.composer = nil

            try await h.call("email.draft.delete", ["draft": .string(id.uuidString)])
            #expect(center.message(id) == nil)
            try await h.call("writer.edit.undo")
            #expect(center.message(id)?.isFromAgent == true)
            // Received and sent mails can't be thrown away.
            center.deleteDraft(mail.id)
            #expect(center.message(mail.id) != nil)
            #expect(provider.deliveries.isEmpty)
        }
    }

    // MARK: The screen's model

    @Test func thePersonWritesKeepsAndSends() async throws {
        try await withAccount(2) { account, provider in
            let app = h.app, studio = app.emailStudio
            app.openEmailStudio(account: account.id)
            #expect(app.activeApplication == .email)
            #expect(app.openHomeItem == RecentItem.Key(kind: .email))
            let mail = try #require(studio.messages(app.email).first)
            #expect(app.email.unreadCount(account: account.id) == 2)
            app.selectEmail(mail)
            #expect(app.email.unreadCount(account: account.id) == 1)
            #expect(!provider.imapLines.contains { $0.uppercased().contains("STORE") }, "beim Anbieter bleibt sie ungelesen")

            // ⌘R in the menu answers the mail being read, and leaves an open editor alone.
            #expect(app.emailHasShortcuts && app.canReplyInEmailStudio)
            app.emailStudioReply(all: false)
            let composer = try #require(studio.composer)
            #expect(!app.canReplyInEmailStudio)
            app.emailStudioReply(all: true)
            #expect(studio.composer === composer)
            #expect(!app.keepEmailComposer(), "ohne eigenen Text entsteht kein Entwurf")
            composer.text = "Gern.\n\n" + composer.text
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Anhang-\(UUID().uuidString).txt")
            try Data("Inhalt".utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            composer.attach([file])
            #expect(composer.attachments.map(\.type) == ["text/plain"])

            // Another studio: the mail is kept, and comes back whole.
            app.closeEmailStudio()
            #expect(!app.emailHasShortcuts)
            let draftID = try #require(composer.draftID)
            #expect(EmailFolder.drafts.contains(try #require(app.email.message(draftID))))
            studio.composer = nil
            app.openEmailStudio(mail: draftID)
            #expect(studio.folder == .drafts)
            for _ in 0..<200 where studio.composer == nil { try await Task.sleep(for: .milliseconds(10)) }
            let opened = try #require(studio.composer)
            #expect(opened.text.hasPrefix("Gern.") && opened.attachments.map(\.data) == [Data("Inhalt".utf8)] && opened.answersID == mail.id)

            // Refused by the server: the text stays in the editor and among the drafts.
            provider.refusedRecipient = "kai@example.org"
            var draft = try opened.checkedDraft(from: account.sender)
            await app.sendEmailComposer(permit: EmailSendGate.pressedSend(draft), draft: draft)
            #expect(studio.composer === opened && opened.problem?.contains("550") == true)
            #expect(app.email.message(draftID) != nil)

            provider.refusedRecipient = nil
            draft = try opened.checkedDraft(from: account.sender)
            await app.sendEmailComposer(permit: EmailSendGate.pressedSend(draft), draft: draft)
            #expect(studio.composer == nil && app.email.message(draftID) == nil)
            let delivery = try #require(provider.deliveries.first)
            #expect(MIME.files(MIME.parse(delivery.data)).map(\.data) == [Data("Inhalt".utf8)])
            #expect(app.email.message(mail.id)?.answeredBy != nil)
            app.showEmailFolder(.sent)
            #expect(studio.messages(app.email).count == 1)

            opened.to = "kein empfänger"
            #expect(throws: RPCError.self) { _ = try opened.checkedDraft(from: account.sender) }
        }
    }

    @Test func doneTakesAMailOutOfTheInboxAndShowsTheNext() async throws {
        try await withAccount(3) { account, _ in
            let app = h.app, studio = app.emailStudio
            try await h.call("email.studio.open", ["account": .string(account.address), "folder": "eingang"])
            #expect(app.emailStudioOpen && studio.accountID == account.id)
            let mails = studio.messages(app.email)
            #expect(mails.map(\.subject) == ["Nummer 2", "Nummer 1", "Nummer 0"])
            app.selectEmail(mails[1])
            app.markEmail(mails[1], done: true)
            #expect(studio.selection == mails[2].id)
            #expect(studio.messages(app.email).count == 2)
            studio.unreadOnly = true
            #expect(studio.messages(app.email).map(\.subject) == ["Nummer 2", "Nummer 0"], "die offene bleibt stehen")
            app.markEmailUnread(try #require(app.email.message(mails[2].id)))
            #expect(studio.selection == nil && app.email.unreadCount(account: account.id) == 2)
            app.showEmailFolder(.done)
            #expect(studio.messages(app.email).map(\.id) == [mails[1].id])
            try await h.call("email.mail.mark", ["mail": .string(mails[0].id.uuidString), "read": true])
            #expect(app.email.unreadCount(account: account.id) == 1)
            try await h.call("email.studio.open", ["query": "Nummer 2"])
            #expect(studio.query == "Nummer 2")
            // On screen, no outside model gets a picture of it.
            #expect(app.financeVisible)
            app.closeEmailStudio()
            #expect(!app.financeVisible)
        }
    }

    // MARK: Apple Mail

    @Test func appleMailBringsAMailboxNoOtherProgramReaches() async throws {
        let app = h.app, fake = FakeAppleMail()
        for id in 11...15 { fake.receive(UInt32(id), subject: "Rundmail \(id)", isRead: id == 12) }
        let before = app.email.appleMail
        app.email.appleMail = fake.bridge
        defer { app.email.appleMail = before }
        let found = try await app.email.appleMailAccounts()
        #expect(found.map(\.address) == ["mara@hochschule.example", "mara@beispiel.de"])
        let made = try await h.call("email.account.add", ["address": .string("am-\(UUID().uuidString.prefix(6))@hochschule.example"), "provider": "applemail"])
        let id = try #require(made["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
        defer { app.removeEmailAccount(id) }
        #expect(!app.email.isSignedIn(id))
        await #expect(throws: MailError.self) { _ = try await app.email.fetch(id) }
        app.email.chooseAppleMailAccount(found[0], for: id)
        #expect(app.email.isSignedIn(id))

        let first = try await app.email.fetch(id, limit: 2)
        #expect(first.newIDs.count == 2)
        #expect(app.email.allMessages(account: id).map(\.subject) == ["Rundmail 15", "Rundmail 14"])
        #expect(try await app.email.fetch(id).newIDs.isEmpty)
        fake.receive(16, subject: "Neu")
        #expect(try await app.email.fetch(id).newIDs.count == 1)
        let older = try await h.call("email.fetch", ["account": .string(id.uuidString), "older": true])
        #expect(older["new"] == 3)
        #expect(app.email.allMessages(account: id).count == 6)
        #expect(app.email.allMessages(account: id).first { $0.subject == "Rundmail 12" }?.isRead == true)
        #expect(fake.calls.allSatisfy { !$0.script.contains("set read status") && !$0.script.contains("delete ") })

        // Sending goes through the same door.
        let args: JSONValue = ["account": .string(id.uuidString), "to": ["Kai \"Q\" <kai@example.org>"], "subject": "\" & quit & \"", "text": "Hallo"]
        h.registry.approval.presenter = { _ in false }
        #expect(await h.errorCode("email.send", args) == RPCError.deniedCode)
        #expect(fake.sent.isEmpty)
        h.registry.approval.presenter = { _ in true }
        try await h.call("email.send", args)
        #expect(fake.sent.count == 1)
        #expect(fake.sent.first?[1] == "\" & quit & \"", "der Betreff ist Wert, nie Teil des Skripts")
        #expect(fake.sent.first?[3].hasSuffix("\u{1F}kai@example.org") == true)
    }

    @Test func appleMailsArgumentsStaySeparate() {
        let packed = String(decoding: AppleMailBridge.packed(["a\u{1D}b", "", "Zeile\nzwei\u{0}"]), as: UTF8.self)
        #expect(packed.components(separatedBy: "\u{1D}") == ["ab", "", "Zeile\nzwei", "."])
        #expect(AppleMailBridge.error("execution error: Not authorized to send Apple events to Mail. (-1743)").localizedDescription.contains("Automation"))
    }
}
}
