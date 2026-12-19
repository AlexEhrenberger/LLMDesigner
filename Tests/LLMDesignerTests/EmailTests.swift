import CryptoKit
import Foundation
import Testing
@testable import LLMDesigner

/// The pieces of the E-Mail module without the app: addresses, reading and writing mails, IMAP and SMTP against the
/// scripted provider, the Microsoft sign-in. All test data is made up here.
@Suite("E-Mail: Mails lesen und schreiben, Protokolle")
struct EmailTests {
    // MARK: Addresses

    @Test func addressesAreReadAsPeopleAndServersWriteThem() {
        let list = EmailAddress.parseList("\"Beispiel, Mara\" <mara@beispiel.de>, kai@example.org (Kai Muster), =?utf-8?Q?J=C3=B6rg_Test?= <joerg@example.org>, Team: a@example.org, b@example.org;, undisclosed-recipients:;")
        #expect(list.map(\.address) == ["mara@beispiel.de", "kai@example.org", "joerg@example.org", "a@example.org", "b@example.org"])
        #expect(list.first?.name == "Beispiel, Mara")
        #expect(list.dropFirst().first?.name == "Kai Muster")
        #expect(list.dropFirst(2).first?.name == "Jörg Test")
        #expect(list.first?.display == "\"Beispiel, Mara\" <mara@beispiel.de>")
        #expect(EmailAddress(address: "Mara@Beispiel.de").sameMailbox(as: EmailAddress(name: "M", address: "mara@beispiel.de")))
    }

    @Test func onlyAddressesThatCantBreakAHeaderAreValid() throws {
        #expect(EmailAddress(address: "mara.beispiel+post@beispiel.de").isValid)
        for bad in ["mara", "mara@beispiel", "mara@.de", "@beispiel.de", "ma ra@beispiel.de", "<mara@beispiel.de>", "mara@beispiel.de,kai@example.org",
                    "kai@example.org\r\nBcc: spion@example.org", "kai@example.org>\nRCPT TO:<spion@example.org"] {
            #expect(!EmailAddress(address: bad).isValid, "\(bad)")
        }
        // Stored as one line, read back as the same mailbox.
        let address = EmailAddress(name: "Mara Müller", address: "mara@beispiel.de")
        let data = try JSONEncoder().encode([address])
        #expect(String(decoding: data, as: UTF8.self) == #"["Mara Müller <mara@beispiel.de>"]"#)
        #expect(try JSONDecoder().decode([EmailAddress].self, from: data) == [address])
    }

    @Test func theProviderFollowsFromTheAddress() {
        #expect(EmailProvider.guess(for: "mara@me.com") == .icloud)
        #expect(EmailProvider.guess(for: "mara@icloud.com") == .icloud)
        #expect(EmailProvider.guess(for: "mara@googlemail.com") == .gmail)
        #expect(EmailProvider.guess(for: "mara@hotmail.de") == .outlook)
        #expect(EmailProvider.guess(for: "mara@firma.example") == nil)
        // Every connection is encrypted; only iCloud leaves the sent copy to the client.
        for provider in EmailProvider.allCases where !provider.usesAppleMail {
            #expect(provider.imap.port == 993 && provider.imap.security == .tls)
            #expect(provider.smtp.security == (provider.smtp.port == 465 ? MailEndpoint.Security.tls : MailEndpoint.Security.startTLS))
        }
        #expect(EmailProvider.allCases.filter { !$0.filesSentCopy } == [.icloud])
        // Work and university mailboxes at Microsoft send over another server than personal ones.
        #expect(EmailAccount(provider: .outlook, address: "mara@outlook.de").smtp.host == "smtp-mail.outlook.com")
        #expect(EmailAccount(provider: .outlook, address: "mara@hochschule.example").smtp.host == "smtp.office365.com")
    }

    // MARK: Writing

    @Test func aWrittenMailReadsBackAsItWasMeant() {
        let text = "Hallo Kai,\n\nüber 100 € = viel. Eine sehr lange Zeile " + String(repeating: "Wort ", count: 40)
            + "\n.Punkt am Anfang\nFrom am Anfang\nLeerzeichen am Ende   \n\nViele Grüße\nMara"
        let draft = EmailDraft(from: EmailAddress(name: "Mara Müller", address: "mara@beispiel.de"),
                               to: [EmailAddress(name: "Kai", address: "kai@example.org")], cc: [EmailAddress(address: "eva@example.org")],
                               bcc: [EmailAddress(address: "geheim@example.org")],
                               subject: "Grüße aus dem Büro – Termin am Dienstag, der ziemlich lange Betreff geht noch weiter", text: text,
                               inReplyTo: "<a1@example.org>", references: ["<r0@example.org>", "<a1@example.org>"])
        let data = MIMEComposer.message(draft, messageID: "<m1@beispiel.de>")
        let raw = String(decoding: data, as: UTF8.self)
        // Seven bit, CR LF, short lines: what every server takes.
        #expect(data.allSatisfy { $0 < 0x80 })
        #expect(!raw.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
        for line in raw.components(separatedBy: "\r\n") { #expect(line.count <= 76, "\(line)") }
        // Blind copies go into the envelope only, never into the header.
        #expect(!raw.contains("geheim@example.org"))

        let entity = MIME.parse(data)
        #expect(entity.headers.decoded("Subject") == draft.subject)
        #expect(EmailAddress.parseList(entity.headers["From"] ?? "").first == draft.from)
        #expect(EmailAddress.parseList(entity.headers["To"] ?? "") == draft.to)
        #expect(EmailAddress.parseList(entity.headers["Cc"] ?? "") == draft.cc)
        #expect(entity.headers["Message-ID"] == "<m1@beispiel.de>")
        #expect(entity.headers["In-Reply-To"] == "<a1@example.org>")
        #expect(EmailMessage.messageIDs(entity.headers["References"]) == draft.references)
        #expect(MIME.date(entity.headers["Date"]) != nil)
        #expect(MIME.read(entity).text == MIME.tidy(text))
    }

    @Test func nothingACallerPassesCanAddAHeader() {
        let draft = EmailDraft(from: EmailAddress(name: "Mara\r\nBcc: spion@example.org", address: "mara@beispiel.de"),
                               to: [EmailAddress(address: "kai@example.org")],
                               subject: "Hallo\r\nBcc: spion@example.org\r\n\r\nGefälschter Text", text: "Der echte Text")
        let raw = String(decoding: MIMEComposer.message(draft, messageID: "<m2@beispiel.de>"), as: UTF8.self)
        let head = raw.components(separatedBy: "\r\n\r\n")[0]
        #expect(!head.components(separatedBy: "\r\n").contains { $0.lowercased().hasPrefix("bcc:") })
        let entity = MIME.parse(Data(raw.utf8))
        #expect(entity.headers["Bcc"] == nil)
        #expect(MIME.read(entity).text == "Der echte Text")
    }

    @Test func answersKeepTheThread() {
        #expect(MIMEComposer.replySubject("Termin") == "Re: Termin")
        #expect(MIMEComposer.replySubject("AW: Termin") == "AW: Termin")
        #expect(MIMEComposer.replySubject("re:Termin") == "re:Termin")
        var original = EmailMessage(accountID: UUID(), direction: .incoming, folder: "INBOX")
        original.from = EmailAddress(name: "Kai", address: "kai@example.org")
        original.text = "Passt Dienstag?\n\nKai"
        let quoted = MIMEComposer.quote(original)
        #expect(quoted.hasPrefix("Am "))
        #expect(quoted.hasSuffix("schrieb Kai <kai@example.org>:\n> Passt Dienstag?\n>\n> Kai"))
        #expect(MIMEComposer.withSignature("Ja.", signature: " Mara \n") == "Ja.\n\n-- \nMara")
        #expect(MIMEComposer.withSignature("Ja.", signature: "") == "Ja.")
    }

    @Test func linesThatStartWithADotAreDoubledForSMTP() {
        let stuffed = String(decoding: SMTPClient.dotStuffed(Data("Zeile\r\n.\r\n..zwei\nletzte".utf8)), as: UTF8.self)
        #expect(stuffed == "Zeile\r\n..\r\n...zwei\r\nletzte\r\n.\r\n")
    }

    // MARK: Reading

    @Test func aMultipartMailGivesItsTextAndAttachments() {
        let raw = """
        From: =?iso-8859-1?Q?J=F6rg?= <joerg@example.org>
        To: mara@beispiel.de
        Subject: =?utf-8?B?R3LDvMOfZQ==?= aus
         Berlin
        Date: Thu, 3 Dec 2026 10:11:12 +0100 (CET)
        Message-ID: <x1@example.org>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="aussen"

        Vorspann, den niemand liest.
        --aussen
        Content-Type: multipart/alternative; boundary="innen"

        --innen
        Content-Type: text/plain; charset=iso-8859-1
        Content-Transfer-Encoding: quoted-printable

        Sch=F6ne Gr=FC=DFe, das kostet 5 =80. Eine lange Zeile, die wei=
        tergeht.
        --innen
        Content-Type: text/html; charset=utf-8

        <p>HTML-Fassung</p>
        --innen--
        --aussen
        Content-Type: application/pdf
        Content-Disposition: attachment; filename*=utf-8''Rechnung%20M%C3%A4rz.pdf
        Content-Transfer-Encoding: base64

        JVBERi0x
        LjQK
        --aussen
        Content-Type: image/png; name="logo.png"
        Content-Disposition: inline
        Content-ID: <logo@example.org>
        Content-Transfer-Encoding: base64

        iVBORw0KGgo=
        --aussen--
        """
        let entity = MIME.parse(Data(raw.replacingOccurrences(of: "\n", with: "\r\n").utf8))
        #expect(entity.headers.decoded("Subject") == "Grüße aus Berlin")
        #expect(EmailAddress.parseList(entity.headers["From"] ?? "").first?.name == "Jörg")
        #expect(MIME.date(entity.headers["Date"]) == Date(timeIntervalSince1970: 1_796_289_072))
        let reading = MIME.read(entity)
        #expect(reading.text == "Schöne Grüße, das kostet 5 €. Eine lange Zeile, die weitergeht.")
        #expect(!reading.fromHTML)
        #expect(reading.attachments.map(\.name) == ["Rechnung März.pdf"])
        #expect(reading.attachments.first?.type == "application/pdf")
        #expect(reading.attachments.first?.size == 9)
    }

    @Test func anHTMLMailBecomesTextWithoutLoadingAnything() {
        let raw = """
        Content-Type: text/html; charset=utf-8
        Content-Transfer-Encoding: quoted-printable

        <html><head><style>p{color:red}</style><title>Titel</title></head><body><p>Hallo&nbsp;Mara,</p><p>Zeile eins<br>Zeile zwei</p>=
        <img src=3D"https://tracker.example.org/p.gif"><ul><li>Eins</li><li>Zwei</li></ul><script>alert(1)</script><!-- Kommentar --></body></html>
        """
        let reading = MIME.read(MIME.parse(Data(raw.utf8)))
        #expect(reading.fromHTML)
        #expect(reading.text.contains("Hallo Mara,"))
        #expect(reading.text.contains("Zeile eins\nZeile zwei"))
        #expect(reading.text.contains("• Eins"))
        for gone in ["tracker", "color", "alert", "Titel", "Kommentar", "<", "&nbsp;"] {
            #expect(!reading.text.contains(gone), "\(gone)")
        }
    }

    @Test func flowedTextIsJoinedAgain() {
        let raw = "Content-Type: text/plain; charset=utf-8; format=flowed\r\n\r\nDas ist ein langer \r\nSatz.\r\n>> nicht gestopft\r\n\r\n-- \r\nMara\r\n"
        #expect(MIME.read(MIME.parse(Data(raw.utf8))).text == "Das ist ein langer Satz.\n>> nicht gestopft\n\n--\nMara")
    }

    @Test func headersInOtherCharsetsAndBrokenOnesAreReadable() {
        #expect(MIME.decodeEncodedWords("=?ISO-8859-1?Q?Gr=FC=DFe?= =?ISO-8859-1?Q?_aus_K=F6ln?=") == "Grüße aus Köln")
        #expect(MIME.decodeEncodedWords("Re: =?utf-8?B?w6Q=?= und mehr") == "Re: ä und mehr")
        // A character split across two words comes out whole.
        #expect(MIME.decodeEncodedWords("=?utf-8?B?ww==?= =?utf-8?B?pA==?=") == "ä")
        #expect(MIME.decodeEncodedWords("Kein =?kaputt") == "Kein =?kaputt")
        #expect(MIME.date("3 Dec 2026 10:11 GMT") == Date(timeIntervalSince1970: 1_796_292_660))
        #expect(MIME.date("Kein Datum") == nil)
        #expect(MIME.internalDate("03-Dec-2026 10:11:12 +0100") == Date(timeIntervalSince1970: 1_796_289_072))
    }

    @Test func aHostileMessageDoesNotTakeTheParserDown() {
        // Nesting far beyond reason, and a part without an end.
        var raw = ""
        for depth in 0..<40 { raw += "Content-Type: multipart/mixed; boundary=\"b\(depth)\"\r\n\r\n--b\(depth)\r\n" }
        raw += "Content-Type: text/plain\r\n\r\nganz unten\r\n"
        let reading = MIME.read(MIME.parse(Data(raw.utf8)))
        #expect(reading.attachments.count < 40)
        _ = MIME.read(MIME.parse(Data([0xFF, 0xFE, 0x0A, 0x0D, 0x3A])))
    }

    // MARK: IMAP pieces

    @Test func imapResponsesAreTakenApart() {
        let line = Array("* 3 FETCH (UID 105 RFC822.SIZE 12 INTERNALDATE \"03-Dec-2026 09:15:00 +0100\" BODY[] {5}\r\nHallo FLAGS (\\Seen) X NIL)".utf8)
        let items = IMAPClient.fetchItems(line)
        #expect(items?["UID"]?.number == 105)
        #expect(items?["BODY[]"]?.data == Data("Hallo".utf8))
        #expect(items?["INTERNALDATE"]?.text == "03-Dec-2026 09:15:00 +0100")
        #expect(items?["FLAGS"]?.items == [.atom("\\Seen")])
        #expect(items?["X"] == .nilValue)
        let bracket = IMAPTokenizer.values(Array("BODY[HEADER.FIELDS (FROM TO)] {3}\r\nabc \"a \\\"b\\\" c\"".utf8))
        #expect(bracket == [.atom("BODY[HEADER.FIELDS (FROM TO)]"), .string(Data("abc".utf8)), .string(Data("a \"b\" c".utf8))])
        #expect(IMAPClient.trailingLiteral(Array("* 1 FETCH (BODY[] {123}".utf8)) == 123)
        #expect(IMAPClient.trailingLiteral(Array("A1 APPEND x {12+}".utf8)) == 12)
        #expect(IMAPClient.trailingLiteral(Array("* OK {nichts}".utf8)) == nil)
        #expect(IMAPClient.quoted("pa\"ss\\") == "\"pa\\\"ss\\\\\"")
        #expect(IMAPClient.quoted("Grüße") == nil)
        #expect(IMAPClient.quoted("a\r\nb") == nil)
    }

    @Test func linesAndBytesArriveWhateverTheChunks() async throws {
        let transport = TricklingTransport("* OK bereit\r\nzweite\nA1 OK {4}\r\nabcd\r\nRest")
        let connection = MailConnection(transport, host: "fake")
        #expect(try await connection.readLineText() == "* OK bereit")
        #expect(try await connection.readLineText() == "zweite")
        #expect(try await connection.readLineText() == "A1 OK {4}")
        #expect(try await connection.readBytes(4) == Array("abcd".utf8))
        #expect(try await connection.readLineText() == "")
        // Bytes that came before TLS can't be trusted after it.
        _ = try await connection.readBytes(1)
        await #expect(throws: MailError.self) { try await connection.startTLS() }
        await #expect(throws: MailError.self) { try await connection.readLine() }
    }

    @Test func fetchingTakesNewMailsAndLeavesThemUnread() async throws {
        let provider = FakeMailProvider(user: "mara@beispiel.de", password: "geheim-neutral")
        for number in 1...5 { provider.deliverToInbox("Subject: Nummer \(number)\nMessage-ID: <n\(number)@example.org>\n\nText \(number)\n") }
        let auth = MailAuth.password(user: "mara@beispiel.de", password: "geheim-neutral")
        let endpoint = EmailProvider.gmail.imap
        func fetch(_ known: EmailFolderSync?, limit: Int = 2) async throws -> EmailFetcher.Result {
            try await EmailFetcher.fetch(endpoint: endpoint, auth: auth, folder: "INBOX", known: known, limit: limit, transport: provider.factory)
        }
        // The first time only the newest, not years of mail.
        let first = try await fetch(nil)
        #expect(first.messages.map(\.uid) == [104, 105])
        #expect(first.sync == EmailFolderSync(uidValidity: 41, lastUID: 105))
        #expect(first.remaining == 0)
        #expect(first.messages.last?.internalDate != nil)
        let newest = String(decoding: first.messages.last?.body ?? Data(), as: UTF8.self)
        #expect(newest.contains("Text 5"))
        // Nothing new: "106:*" names the last mail, which doesn't count again.
        let again = try await fetch(first.sync)
        #expect(again.messages.isEmpty)
        #expect(again.sync.lastUID == 105)
        for number in 6...8 { provider.deliverToInbox("Subject: Nummer \(number)\n\nText \(number)\n") }
        let more = try await fetch(again.sync)
        #expect(more.messages.map(\.uid) == [106, 107])
        #expect(more.remaining == 1)
        let rest = try await fetch(more.sync)
        #expect(rest.messages.map(\.uid) == [108])
        #expect(rest.remaining == 0)
        // The server numbered the folder anew: the numbers seen so far mean nothing, the newest count again.
        provider.uidValidity = 42
        let renewed = try await fetch(rest.sync)
        #expect(renewed.messages.map(\.uid) == [107, 108])
        #expect(renewed.sync.uidValidity == 42)
        // Read-only: the folder is examined, not selected, and nothing is marked.
        let commands = provider.imapLines.map { $0.uppercased() }
        #expect(commands.contains { $0.contains("EXAMINE \"INBOX\"") })
        #expect(!commands.contains { $0.contains(" SELECT ") || $0.contains(" STORE ") || $0.contains("BODY[]") })
        #expect(commands.contains { $0.contains("BODY.PEEK[]") })
    }

    @Test func olderMailsFollowWithoutDisturbingTheNewOnes() async throws {
        let provider = FakeMailProvider(user: "mara@beispiel.de", password: "geheim-neutral")
        for number in 1...5 { provider.deliverToInbox("Subject: Nummer \(number)\n\nText \(number)\n", isSeen: number == 2) }
        let auth = MailAuth.password(user: "mara@beispiel.de", password: "geheim-neutral")
        func older(before uid: UInt32, uidValidity: UInt32 = 41) async throws -> EmailFetcher.Result {
            try await EmailFetcher.fetchOlder(endpoint: EmailProvider.gmail.imap, auth: auth, folder: "INBOX", before: uid, uidValidity: uidValidity,
                                              limit: 2, transport: provider.factory)
        }
        let first = try await older(before: 104)
        #expect(Set(first.messages.map(\.uid)) == [102, 103])
        #expect(first.remaining == 1)
        #expect(first.messages.first { $0.uid == 102 }?.isSeen == true, "beim Anbieter schon gelesen")
        #expect(first.messages.first { $0.uid == 103 }?.isSeen == false)
        let last = try await older(before: 102)
        #expect(last.messages.map(\.uid) == [101])
        #expect(last.remaining == 0)
        #expect(try await older(before: 101).messages.isEmpty)
        await #expect(throws: MailError.self) { _ = try await older(before: 104, uidValidity: 40) }
        #expect(!provider.imapLines.contains { $0.uppercased().contains("STORE") || $0.uppercased().contains("SELECT") })
    }

    // MARK: The inbox's pieces

    @Test func filesTravelWithAMail() throws {
        var draft = EmailDraft(from: EmailAddress(address: "mara@beispiel.de"), to: [EmailAddress(address: "kai@example.org")], subject: "Anhang", text: "Siehe Anhang.\nMara")
        let bytes = Data((0..<3000).map { UInt8($0 % 251) })
        draft.attachments = [EmailFile(name: "Übersicht März.pdf", type: "application/pdf", data: bytes),
                             EmailFile(name: "leer.txt", type: "text/plain", data: Data("kurz".utf8))]
        let entity = MIME.parse(MIMEComposer.message(draft, messageID: "<a@beispiel.de>"))
        #expect(MIME.read(entity).text == "Siehe Anhang.\nMara")
        let files = MIME.files(entity)
        #expect(files.map(\.name) == ["Übersicht März.pdf", "leer.txt"])
        #expect(files.first?.data == bytes)
        #expect(files.first?.type == "application/pdf")
        #expect(MIME.read(entity).attachments.map(\.size) == [3000, 4])
        // A name from outside can't lead out of the folder it is saved in, and nothing is replaced.
        #expect(!MIMEComposer.safeFileName("../../.ssh/config").contains("/"))
        #expect(!MIMEComposer.safeFileName(".zshrc").hasPrefix("."))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Anhaenge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = EmailFiles.freeURL(for: "leer.txt", in: folder)
        try EmailFiles.write(files[1], to: first)
        #expect(EmailFiles.freeURL(for: "leer.txt", in: folder).lastPathComponent == "leer 2.txt")
        #expect(try first.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil, "macOS weiß, dass die Datei von außen kam")
    }

    @Test func theHTMLOfAMailReachesNothingOutside() throws {
        let hostile = """
        <html><head><BASE href="https://spion.example/"><meta http-equiv="refresh" content="0;url=https://spion.example"><link rel="dns-prefetch" href="//spion.example"></head>
        <body><p>Hallo</p><img src="https://spion.example/x.gif"><LINK rel=stylesheet href=https://spion.example/a.css></body></html>
        """
        let page = EmailHTMLPage.wrap(hostile, pictures: false)
        let own = page.components(separatedBy: "</head><body>")[0]
        let theirs = page.dropFirst(own.count).lowercased()
        #expect(own.contains("default-src 'none'") && own.contains("img-src data:;") && own.contains("form-action 'none'"))
        for tag in ["<base", "<meta", "<link"] { #expect(!theirs.contains(tag), "\(tag)") }
        #expect(theirs.contains("<p>hallo</p>"))
        #expect(EmailHTMLPage.hasRemotePictures(hostile))
        #expect(!EmailHTMLPage.hasRemotePictures(#"<img src="data:image/png;base64,AAAA"><a href="https://example.org">x</a>"#))
        #expect(EmailHTMLPage.hasRemotePictures(#"<td style="background:url('http://spion.example/b.png')">"#))
        // Asked for, pictures come over https and nothing else does.
        #expect(EmailHTMLPage.wrap(hostile, pictures: true).contains("img-src data: https:;"))

        // Pictures that came along stand in the page itself.
        let mail = "Content-Type: multipart/related; boundary=b\r\n\r\n--b\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<img src=\"cid:bild1\">\r\n--b\r\n"
            + "Content-Type: image/png\r\nContent-ID: <bild1>\r\nContent-Transfer-Encoding: base64\r\n\r\nAAEC\r\n--b--\r\n"
        #expect(MIME.html(MIME.parse(Data(mail.utf8)))?.contains("data:image/png;base64,AAEC") == true)
        #expect(MIME.html(MIME.parse(Data("Content-Type: text/plain\r\n\r\nText".utf8))) == nil)

        for address in ["file:///etc/passwd", "javascript:alert(1)", "x-apple.systempreferences:com.apple.preference", "https:///"] {
            #expect(URL(string: address).map(EmailLink.canOpen) != true, "\(address)")
        }
        #expect(EmailLink.canOpen(URL(string: "https://example.org/a")!))
        let mailto = try #require(EmailLink.mailto(URL(string: "mailto:kai@example.org?subject=Hallo%20Kai%0ABcc:x&body=Geheim")!))
        #expect(mailto.to == "kai@example.org" && mailto.subject == "Hallo Kai Bcc:x")
    }

    @Test func theRulesForPicturesCompile() async {
        for reach in [OfflineWebContent.Reach.offline, .securePictures] {
            let compiled = await withCheckedContinuation { done in
                Task { @MainActor in OfflineWebContent.whenReady(reach) { done.resume(returning: $0 != nil) } }
            }
            #expect(compiled, "\(reach)")
        }
    }

    @Test func theLastRecipientIsTheOneBeingTyped() {
        #expect(EmailRecipients.split("Kai <kai@example.org>, ma") == ("Kai <kai@example.org>,", "ma"))
        #expect(EmailRecipients.split(#""Muster, Kai" <kai@example.org>"#).before == "")
        let mara = EmailAddress(name: "Mara Beispiel", address: "mara@beispiel.de")
        #expect(EmailRecipients.completing("kai@example.org, ma", with: mara) == "kai@example.org, Mara Beispiel <mara@beispiel.de>, ")
        #expect(EmailAddress.parseList(EmailRecipients.completing("ma", with: mara)) == [mara])
    }

    @Test func anySecondThoughtOfAMailIsAnotherMail() {
        let kai = EmailAddress(address: "kai@example.org"), eva = EmailAddress(address: "eva@example.org")
        let draft = EmailDraft(from: EmailAddress(address: "mara@beispiel.de"), to: [kai], subject: "Betreff", text: "Text")
        var others: [EmailDraft] = []
        func changed(_ change: (inout EmailDraft) -> Void) { var copy = draft; change(&copy); others.append(copy) }
        changed { $0.to = [kai, eva] }
        changed { $0.to = []; $0.cc = [kai] }
        changed { $0.bcc = [eva] }
        changed { $0.subject = "BetreffT"; $0.text = "ext" }
        changed { $0.text = "Text." }
        changed { $0.from = eva }
        changed { $0.attachments = [EmailFile(name: "a.txt", type: "text/plain", data: Data("a".utf8))] }
        let prints = ([draft] + others).map(EmailSendGate.fingerprint)
        #expect(Set(prints).count == prints.count)
        #expect(EmailSendGate.fingerprint(draft) == EmailSendGate.fingerprint(draft))
    }

    @Test func aMailTooLargeBringsOnlyItsHeader() async throws {
        let provider = FakeMailProvider(user: "mara@beispiel.de", password: "geheim-neutral")
        provider.deliverToInbox("From: kai@example.org\nSubject: Riesig\n\n" + String(repeating: "x", count: 2000), reportedSize: 30 * 1024 * 1024)
        let result = try await EmailFetcher.fetch(endpoint: EmailProvider.gmail.imap, auth: .password(user: "mara@beispiel.de", password: "geheim-neutral"),
                                                  folder: "INBOX", known: nil, limit: 5, transport: provider.factory)
        let fetched = try #require(result.messages.first)
        #expect(fetched.headerOnly)
        #expect(!String(decoding: fetched.body, as: UTF8.self).contains("xxxx"))
        let message = EmailMessage.incoming(fetched, accountID: UUID(), folder: "INBOX", uidValidity: 41)
        #expect(message.subject == "Riesig")
        #expect(message.text.contains("größer als 25 MB"))
        #expect(message.size == 30 * 1024 * 1024)
    }

    @Test func aWrongPasswordIsRefusedWithoutBeingRepeated() async throws {
        let provider = FakeMailProvider(user: "mara@beispiel.de", password: "geheim-neutral")
        do {
            try await EmailFetcher.check(endpoint: EmailProvider.gmail.imap, auth: .password(user: "mara@beispiel.de", password: "falsch-neutral"), transport: provider.factory)
            Issue.record("Ein falsches Passwort darf nicht durchgehen.")
        } catch let error as MailError {
            guard case .authentication = error else { Issue.record("\(error)"); return }
            #expect(error.localizedDescription.contains("imap.gmail.com"))
            #expect(!error.localizedDescription.contains("falsch-neutral"))
        }
        // A password IMAP can't carry as text is refused before anything is sent: it can't smuggle in a command.
        do {
            try await EmailFetcher.check(endpoint: EmailProvider.gmail.imap, auth: .password(user: "mara@beispiel.de", password: "zeile\r\nA2 DELETE INBOX"),
                                         transport: provider.factory)
            Issue.record("Ein Passwort mit Zeilenende darf nicht durchgehen.")
        } catch let error as MailError {
            guard case .unusableCredential = error else { Issue.record("\(error)"); return }
        }
        #expect(!provider.imapLines.contains { $0.contains("zeile") || $0.contains("DELETE") })
    }

    @Test func theSentCopyGoesToTheSentFolder() async throws {
        let provider = FakeMailProvider(user: "mara@icloud.com", password: "geheim-neutral")
        provider.sentFolder = "Gesendete Objekte"
        let message = Data("Subject: Kopie\r\n\r\nText\r\n".utf8)
        try await EmailFetcher.fileSent(message, endpoint: EmailProvider.icloud.imap, auth: .password(user: "mara@icloud.com", password: "geheim-neutral"),
                                        transport: provider.factory)
        #expect(provider.appended.map(\.folder) == ["Gesendete Objekte"])
        #expect(provider.appended.first?.data == message)
    }

    // MARK: SMTP

    @Test func smtpSecuresTheConnectionBeforeTheLogin() async throws {
        let provider = FakeMailProvider(user: "mara@icloud.com", password: "geheim-neutral")
        let draft = EmailDraft(from: EmailAddress(address: "mara@icloud.com"), to: [EmailAddress(address: "kai@example.org")],
                               subject: "Hallo", text: ".\nZeile mit Punkt\n..zwei")
        let message = MIMEComposer.message(draft, messageID: "<s1@icloud.com>")
        let password = MailAuth.password(user: "mara@icloud.com", password: "geheim-neutral")
        try await SMTPClient.deliver(message, from: "mara@icloud.com", to: ["kai@example.org", "eva@example.org"], endpoint: EmailProvider.icloud.smtp,
                                     auth: password, transport: provider.factory)
        let lines = provider.smtpLines
        let tls = try #require(lines.firstIndex(of: "STARTTLS"))
        let login = try #require(lines.firstIndex { $0.hasPrefix("AUTH PLAIN") })
        #expect(tls < login)
        #expect(lines.first == "EHLO [127.0.0.1]")
        #expect(provider.deliveries.first?.recipients == ["kai@example.org", "eva@example.org"])
        #expect(provider.deliveries.first?.from == "mara@icloud.com")
        // What arrives is what was written, dots and all.
        #expect(provider.deliveries.first?.data == message)

        // Gmail on 465 speaks TLS from the first byte.
        try await SMTPClient.deliver(message, from: "mara@icloud.com", to: ["kai@example.org"], endpoint: EmailProvider.gmail.smtp, auth: password,
                                     transport: provider.factory)
        #expect(provider.smtpLines.filter { $0 == "STARTTLS" }.count == 1)

        do {
            try await SMTPClient.deliver(message, from: "mara@icloud.com", to: ["kai@example.org"], endpoint: EmailProvider.icloud.smtp,
                                         auth: .password(user: "mara@icloud.com", password: "falsch-neutral"), transport: provider.factory)
            Issue.record("Ein falsches Passwort darf nicht durchgehen.")
        } catch let error as MailError {
            guard case .authentication = error else { Issue.record("\(error)"); return }
            #expect(error.localizedDescription.contains("535"))
            #expect(!error.localizedDescription.contains("falsch-neutral"))
        }

        provider.refusedRecipient = "niemand@example.org"
        do {
            try await SMTPClient.deliver(message, from: "mara@icloud.com", to: ["niemand@example.org"], endpoint: EmailProvider.icloud.smtp, auth: password,
                                         transport: provider.factory)
            Issue.record("Ein abgelehnter Empfänger muss ein Fehler sein.")
        } catch let error as MailError {
            guard case .refused = error else { Issue.record("\(error)"); return }
            #expect(error.localizedDescription.contains("550"))
        }
        #expect(provider.deliveries.count == 2)
    }

    @Test func outlookSignsInWithAToken() async throws {
        let provider = FakeMailProvider(user: "mara@outlook.de", password: "")
        provider.accessToken = "zugang-neutral"
        let message = Data("Subject: Hallo\r\n\r\nText\r\n".utf8)
        try await SMTPClient.deliver(message, from: "mara@outlook.de", to: ["kai@example.org"], endpoint: EmailProvider.outlook.smtp,
                                     auth: .xoauth2(user: "mara@outlook.de", accessToken: "zugang-neutral"), transport: provider.factory)
        #expect(provider.deliveries.count == 1)
        try await EmailFetcher.check(endpoint: EmailProvider.outlook.imap, auth: .xoauth2(user: "mara@outlook.de", accessToken: "zugang-neutral"),
                                     transport: provider.factory)
        // A token that ran out: the 334 challenge is closed and the refusal comes back.
        do {
            try await SMTPClient.deliver(message, from: "mara@outlook.de", to: ["kai@example.org"], endpoint: EmailProvider.outlook.smtp,
                                         auth: .xoauth2(user: "mara@outlook.de", accessToken: "abgelaufen-neutral"), transport: provider.factory)
            Issue.record("Ein abgelaufenes Token darf nicht durchgehen.")
        } catch let error as MailError {
            guard case .authentication = error else { Issue.record("\(error)"); return }
            #expect(!error.localizedDescription.contains("abgelaufen-neutral"))
        }
        #expect(provider.smtpLines.contains(""))
    }

    // MARK: Microsoft sign-in

    @Test func theMicrosoftSignInPiecesFitTogether() throws {
        let clientID = "1a2b3c4d-1111-2222-3333-444455556666"
        #expect(MicrosoftOAuth.isClientID(clientID))
        #expect(!MicrosoftOAuth.isClientID("meine-app"))
        let pkce = MicrosoftOAuth.pkce()
        #expect(pkce.challenge == MicrosoftOAuth.base64URL(Data(SHA256.hash(data: Data(pkce.verifier.utf8)))))
        #expect(pkce.verifier.count >= 43)
        #expect(!pkce.verifier.contains { "+/=".contains($0) })
        #expect(MicrosoftOAuth.pkce().verifier != pkce.verifier)

        // A tenant that isn't a plain name can't steer the URL elsewhere.
        let oauth = MicrosoftOAuth(clientID: clientID, tenant: "../anderswo")
        let url = oauth.authorizeURL(state: "s1", challenge: pkce.challenge, loginHint: "mara@outlook.de")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(url.host == "login.microsoftonline.com")
        #expect(url.path == "/common/oauth2/v2.0/authorize")
        #expect(value("code_challenge_method") == "S256")
        #expect(value("code_challenge") == pkce.challenge)
        #expect(value("redirect_uri") == "msauth.app.llmdesigner.LLMDesigner://auth")
        #expect(value("scope")?.contains("offline_access") == true)
        #expect(value("scope")?.contains("SMTP.Send") == true)

        let callback = "msauth.app.llmdesigner.LLMDesigner://auth"
        #expect(try MicrosoftOAuth.code(from: URL(string: "\(callback)?code=c1&state=s1")!, state: "s1") == "c1")
        #expect(throws: MailError.self) { try MicrosoftOAuth.code(from: URL(string: "\(callback)?code=c1&state=fremd")!, state: "s1") }
        #expect(throws: MailError.self) { try MicrosoftOAuth.code(from: URL(string: "\(callback)?error=access_denied&state=s1")!, state: "s1") }

        let now = Date()
        let tokens = try MicrosoftOAuth.tokens(from: Data(#"{"access_token":"at-1","refresh_token":"rt-1","expires_in":3599}"#.utf8), now: now)
        #expect(tokens.accessToken == "at-1")
        #expect(tokens.refreshToken == "rt-1")
        #expect(abs(tokens.expiresAt.timeIntervalSince(now) - 3599) < 1)
        do {
            _ = try MicrosoftOAuth.tokens(from: Data(#"{"error":"invalid_grant","error_description":"AADSTS70008: abgelaufen"}"#.utf8))
            Issue.record("Ein Fehler von Microsoft muss ein Fehler sein.")
        } catch {
            #expect(error.localizedDescription.contains("invalid_grant"))
            #expect(error.localizedDescription.contains("neu anmelden"))
        }

        // Tokens go in the body of a POST, never into a URL.
        let request = oauth.refreshRequest(refreshToken: "rt-geheim")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString.contains("rt-geheim") == false)
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("grant_type=refresh_token"))
        #expect(body.contains("refresh_token=rt-geheim"))
        let exchange = String(decoding: oauth.codeRequest(code: "c1", verifier: pkce.verifier).httpBody ?? Data(), as: UTF8.self)
        #expect(exchange.contains("code_verifier=\(pkce.verifier)"))
    }

    @Test func mailsStayOutOfGit() throws {
        #expect(GitSetup.ignoreFileContent.contains("/E-Mail/*/Mails/"))
        #expect(ExternalChanges.isIgnored("E-Mail/1A2B/Mails/3C4D.eml"))
        #expect(!ExternalChanges.isIgnored("E-Mail/1A2B/konto.json"))
        // A repository from before the module gets the rule once, and keeps a choice made about it.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("GitIgnore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(".gitignore")
        try "/Chats/\n".write(to: url, atomically: true, encoding: .utf8)
        try GitSetup.addLaterIgnores(in: folder)
        try GitSetup.addLaterIgnores(in: folder)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.components(separatedBy: "/E-Mail/*/Mails/").count == 2)
        #expect(text.hasPrefix("/Chats/\n"))
        let chosen = text.replacingOccurrences(of: "\n/E-Mail/*/Mails/", with: "\n# /E-Mail/*/Mails/")
        try chosen.write(to: url, atomically: true, encoding: .utf8)
        try GitSetup.addLaterIgnores(in: folder)
        #expect(try String(contentsOf: url, encoding: .utf8) == chosen)
    }

    @Test func secretsKeepTheirKind() throws {
        for secret in [EmailSecret.appPassword("abcd-efgh"), .oauth(refreshToken: "rt-neutral")] {
            let data = try JSONEncoder().encode(secret)
            #expect(try JSONDecoder().decode(EmailSecret.self, from: data) == secret)
        }
        let store = MemoryEmailCredentials()
        let id = UUID()
        #expect(!store.hasSecret(for: id))
        try store.store(.appPassword("abcd"), for: id, label: "Test")
        #expect(store.secret(for: id) == .appPassword("abcd"))
        store.remove(for: id)
        #expect(store.secret(for: id) == nil)
    }
}

/// Hands out what it holds a few bytes at a time, as a slow network would.
private final class TricklingTransport: MailTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: [UInt8]

    init(_ text: String) {
        bytes = Array(text.utf8)
    }

    func receive() async throws -> Data {
        let chunk: [UInt8] = lock.withLock {
            let count = min(3, bytes.count)
            defer { bytes.removeFirst(count) }
            return Array(bytes.prefix(count))
        }
        guard !chunk.isEmpty else { throw MailError.closed(host: "fake") }
        return Data(chunk)
    }

    func send(_ data: Data) async throws {}
    func startTLS() async throws {}
    func close() {}
}
