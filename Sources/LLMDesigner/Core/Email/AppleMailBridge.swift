import AppKit
import Foundation

/// Runs an AppleScript with arguments and gives back what it returned; replaceable in tests.
typealias AppleScriptRunner = @Sendable (_ script: String, _ arguments: [String]) async throws -> String

/// An account set up in the program Apple Mail.
struct AppleMailAccount: Identifiable, Hashable, Sendable {
    /// Apple Mail's own id of the account.
    var id: String
    var name: String
    var address: String
}

/// The program Apple Mail as a source of mails. It is signed in already, also where a university or company admits no
/// other program (Exchange), and it speaks to the server itself. This side only asks it for messages as they came over
/// the wire and hands it mails the person agreed to. Nothing is marked, moved or deleted.
///
/// Every value goes into a script as data, never into its text: an address or a subject can't become a command.
struct AppleMailBridge: Sendable {
    var run: AppleScriptRunner = AppleMailBridge.osascript

    /// Fields and records in an answer. Mails can't hold them: only names, addresses and numbers are sent this way.
    private static let field = "\u{1F}", record = "\u{1E}"

    static var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.mail").isEmpty }

    // MARK: Accounts

    static let accountsScript = """
    on main(argv)
        set fieldMark to character id 31
        set recordMark to character id 30
        set output to ""
        tell application id "com.apple.mail"
            repeat with oneAccount in accounts
                try
                    if enabled of oneAccount then
                        set theAddress to ""
                        try
                            set theAddresses to email addresses of oneAccount
                            if (count of theAddresses) > 0 then set theAddress to item 1 of theAddresses
                        end try
                        set output to output & (id of oneAccount) & fieldMark & (name of oneAccount) & fieldMark & theAddress & recordMark
                    end if
                end try
            end repeat
        end tell
        return output
    end main
    """

    func accounts() async throws -> [AppleMailAccount] {
        try await run(Self.accountsScript, []).components(separatedBy: Self.record).compactMap { line in
            let parts = line.trimmingCharacters(in: .newlines).components(separatedBy: Self.field)
            guard parts.count == 3, !parts[0].isEmpty else { return nil }
            return AppleMailAccount(id: parts[0], name: parts[1], address: parts[2])
        }
    }

    // MARK: Reading

    /// Finds the inbox of an account: the part of the common inbox that belongs to it. Asking by name alone fails for
    /// Exchange, where the folder is called after the language ("Posteingang").
    private static let inboxHandler = """
    on inboxOf(accountID)
        tell application id "com.apple.mail"
            repeat with oneBox in (mailboxes of inbox)
                try
                    if (id of account of oneBox) is accountID then return contents of oneBox
                end try
            end repeat
            set theAccount to first account whose id is accountID
            repeat with oneName in {"INBOX", "Posteingang", "Inbox"}
                try
                    set theBox to mailbox (contents of oneName) of theAccount
                    get name of theBox
                    return theBox
                end try
            end repeat
        end tell
        error "LLMD-KEIN-POSTEINGANG"
    end inboxOf
    """

    static let listScript = inboxHandler + """

    on main(argv)
        set theBox to my inboxOf(item 1 of argv)
        set wanted to (item 2 of argv) as integer
        set fieldMark to character id 31
        set recordMark to character id 30
        set output to ""
        with timeout of 300 seconds
            tell application id "com.apple.mail"
                set total to count of messages of theBox
                if total is 0 then return "0" & recordMark
                if wanted > total then set wanted to total
                set firstIndex to 1
                set lastIndex to wanted
                -- Mail usually lists the newest first; where it doesn't, the newest are at the end.
                if total > 1 and (date received of message 1 of theBox) < (date received of message total of theBox) then
                    set firstIndex to total - wanted + 1
                    set lastIndex to total
                end if
                set theIDs to id of messages firstIndex thru lastIndex of theBox
                set theStates to read status of messages firstIndex thru lastIndex of theBox
                set theSizes to message size of messages firstIndex thru lastIndex of theBox
            end tell
        end timeout
        set output to (total as text) & recordMark
        repeat with index from 1 to count of theIDs
            set isRead to "0"
            if item index of theStates then set isRead to "1"
            set output to output & ((item index of theIDs) as text) & fieldMark & isRead & fieldMark & ((item index of theSizes) as text) & recordMark
        end repeat
        return output
    end main
    """

    struct Entry: Equatable, Sendable {
        var id: UInt32
        var isRead: Bool
        var size: Int
    }

    /// The newest `count` messages of the account's inbox, and how many there are in all.
    func newest(_ count: Int, account: String) async throws -> (total: Int, entries: [Entry]) {
        let records = try await run(Self.listScript, [account, String(max(1, count))]).components(separatedBy: Self.record)
        let total = Int(records.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        let entries = records.dropFirst().compactMap { line -> Entry? in
            let parts = line.trimmingCharacters(in: .newlines).components(separatedBy: Self.field)
            guard parts.count == 3, let id = UInt32(parts[0]) else { return nil }
            return Entry(id: id, isRead: parts[1] == "1", size: Int(parts[2]) ?? 0)
        }
        return (total, entries)
    }

    static let sourceScript = inboxHandler + """

    on main(argv)
        set theBox to my inboxOf(item 1 of argv)
        set theID to (item 2 of argv) as integer
        with timeout of 300 seconds
            tell application id "com.apple.mail"
                set theMessage to first message of theBox whose id is theID
                if (item 3 of argv) is "header" then return all headers of theMessage
                return source of theMessage
            end tell
        end timeout
    end main
    """

    /// One message as it came over the wire; of one that is too large only the header.
    func message(_ entry: Entry, account: String) async throws -> IMAPFetchedMessage {
        let headerOnly = entry.size > EmailFetcher.maxMessageBytes
        var text = try await run(Self.sourceScript, [account, String(entry.id), headerOnly ? "header" : "all"])
        // Older versions hand out classic Mac line ends.
        if !text.contains("\n") { text = text.replacingOccurrences(of: "\r", with: "\n") }
        return IMAPFetchedMessage(uid: entry.id, size: max(entry.size, text.utf8.count), internalDate: nil, body: Data(text.utf8),
                                  headerOnly: headerOnly, isSeen: entry.isRead)
    }

    /// New mails since the last time, like `EmailFetcher.fetch`: Mail counts its messages up, so what is above the last
    /// number seen is new. A lower highest number means Mail built its index anew; then the newest count again (what
    /// is here already is recognised by its Message-ID).
    func fetch(account: String, known: EmailFolderSync?, limit: Int) async throws -> EmailFetcher.Result {
        let listed = try await newest(max(200, limit), account: account).entries
        let highest = listed.map(\.id).max() ?? known?.lastUID ?? 0
        var candidates: [Entry]
        if let last = known?.lastUID, highest >= last {
            candidates = listed.filter { $0.id > last }.sorted { $0.id < $1.id }
        } else {
            candidates = listed.sorted { $0.id < $1.id }.suffix(limit)
        }
        var messages: [IMAPFetchedMessage] = []
        var last = known.map { highest >= $0.lastUID ? $0.lastUID : 0 } ?? 0
        var bytes = 0
        for entry in candidates.prefix(limit) {
            if bytes > EmailFetcher.maxBatchBytes { break }
            let message = try await message(entry, account: account)
            messages.append(message)
            bytes += message.body.count
            last = max(last, entry.id)
        }
        if candidates.isEmpty { last = max(last, highest) }
        let remaining = candidates.filter { $0.id > last }.count
        return EmailFetcher.Result(messages: messages, sync: EmailFolderSync(uidValidity: 0, lastUID: last), remaining: remaining)
    }

    /// The next `limit` mails that aren't here yet, older than the ones that are.
    func fetchOlder(account: String, known: Set<UInt32>, limit: Int) async throws -> EmailFetcher.Result {
        let (total, listed) = try await newest(known.count + limit, account: account)
        let oldest = known.min() ?? .max
        let candidates = listed.filter { !known.contains($0.id) && $0.id < oldest }.sorted { $0.id > $1.id }.prefix(limit)
        var messages: [IMAPFetchedMessage] = []
        for entry in candidates { messages.append(try await message(entry, account: account)) }
        return EmailFetcher.Result(messages: messages, sync: EmailFolderSync(uidValidity: 0, lastUID: 0),
                                   remaining: candidates.isEmpty ? 0 : max(0, total - known.count - messages.count))
    }

    // MARK: Sending

    static let sendScript = """
    on main(argv)
        set recordMark to character id 30
        set fieldMark to character id 31
        set theSender to item 1 of argv
        set theSubject to item 2 of argv
        set theText to item 3 of argv
        set toList to my split(item 4 of argv, recordMark)
        set ccList to my split(item 5 of argv, recordMark)
        set bccList to my split(item 6 of argv, recordMark)
        set fileList to my split(item 7 of argv, recordMark)
        with timeout of 300 seconds
            tell application id "com.apple.mail"
                set theMessage to make new outgoing message with properties {subject:theSubject, content:theText, sender:theSender, visible:false}
                tell theMessage
                    repeat with one in toList
                        set parts to my split(contents of one, fieldMark)
                        make new to recipient at end of to recipients with properties {name:item 1 of parts, address:item 2 of parts}
                    end repeat
                    repeat with one in ccList
                        set parts to my split(contents of one, fieldMark)
                        make new cc recipient at end of cc recipients with properties {name:item 1 of parts, address:item 2 of parts}
                    end repeat
                    repeat with one in bccList
                        set parts to my split(contents of one, fieldMark)
                        make new bcc recipient at end of bcc recipients with properties {name:item 1 of parts, address:item 2 of parts}
                    end repeat
                    repeat with one in fileList
                        tell content
                            make new attachment with properties {file name:(POSIX file (contents of one))} at after last paragraph
                        end tell
                    end repeat
                end tell
                -- Mail reads the files on its own time; sent too early they would be missing.
                if (count of fileList) > 0 then delay 2
                if (send theMessage) then return "gesendet"
            end tell
        end timeout
        return "abgelehnt"
    end main

    on split(theText, theMark)
        if theText is "" then return {}
        set oldMarks to AppleScript's text item delimiters
        set AppleScript's text item delimiters to theMark
        set theItems to text items of theText
        set AppleScript's text item delimiters to oldMarks
        return theItems
    end split
    """

    /// Hands a mail to Apple Mail, which sends it from the account with this address.
    func send(_ draft: EmailDraft) async throws {
        func list(_ addresses: [EmailAddress]) -> String {
            addresses.map { address in
                // A name is free text; the marks between the fields may not come from it.
                let name = String(String.UnicodeScalarView(address.name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
                return name + Self.field + address.address
            }.joined(separator: Self.record)
        }
        var folder: URL?
        defer {
            // "Sent" means Mail has it in its outbox; the files may still be read after that.
            if let folder {
                Task.detached {
                    try? await Task.sleep(for: .seconds(120))
                    try? FileManager.default.removeItem(at: folder)
                }
            }
        }
        var paths: [String] = []
        if !draft.attachments.isEmpty {
            let made = FileManager.default.temporaryDirectory.appendingPathComponent("LLMDesigner-Mail-\(UUID().uuidString)", isDirectory: true)
            folder = made
            for (index, file) in draft.attachments.enumerated() {
                // A folder each, so two files of the same name both go along.
                let place = made.appendingPathComponent("\(index)", isDirectory: true)
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let url = place.appendingPathComponent(MIMEComposer.safeFileName(file.name))
                try file.data.write(to: url)
                paths.append(url.path)
            }
        }
        let answer = try await run(Self.sendScript, [draft.from.display, draft.subject, draft.text, list(draft.to), list(draft.cc), list(draft.bcc),
                                                     paths.joined(separator: Self.record)])
        guard answer.trimmingCharacters(in: .whitespacesAndNewlines) == "gesendet" else {
            throw MailError.refused(host: EmailProvider.appleMailHost, reply: "Apple Mail hat die Mail nicht gesendet.")
        }
    }

    // MARK: Running

    /// Reads the arguments from a file only this user can open. As arguments of the process they would stand in the
    /// process list, where every user of this Mac can read them: whole mails, with all recipients.
    static let wrapper = """

    on run commandLine
        set oldMarks to AppleScript's text item delimiters
        set AppleScript's text item delimiters to character id 29
        set argv to text items of (read (POSIX file (item 1 of commandLine)) as «class utf8»)
        set AppleScript's text item delimiters to oldMarks
        return my main(argv)
    end run
    """

    /// The arguments as `wrapper` reads them. Control characters that mark or mean something are dropped (tabs and line
    /// ends stay, and the marks between fields, which only this file sets).
    static func packed(_ arguments: [String]) -> Data {
        let kept = CharacterSet(charactersIn: "\n\t" + field + record)
        let clean = arguments.map { text in
            String(String.UnicodeScalarView(text.unicodeScalars.filter { kept.contains($0) || !CharacterSet.controlCharacters.contains($0) }))
        }
        // The end mark keeps the file from being empty, which `read` takes for an error.
        return Data((clean + ["."]).joined(separator: "\u{1D}").utf8)
    }

    /// `osascript` in a process of its own: it doesn't hold up the app while Mail loads a message. macOS asks the
    /// person once whether LLM Designer may control Mail.
    static let osascript: AppleScriptRunner = { script, arguments in
        try await Task.detached(priority: .userInitiated) {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("LLMDesigner-Mail-\(UUID().uuidString).txt")
            guard FileManager.default.createFile(atPath: file.path, contents: packed(arguments), attributes: [.posixPermissions: 0o600]) else {
                throw MailError.refused(host: EmailProvider.appleMailHost, reply: "Die Anfrage ließ sich nicht vorbereiten.")
            }
            defer { try? FileManager.default.removeItem(at: file) }
            let script = script + wrapper
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-", file.path]
            let input = Pipe(), output = Pipe(), errors = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = errors
            do { try process.run() } catch {
                throw MailError.connection(host: EmailProvider.appleMailHost, reason: error.localizedDescription)
            }
            // The errors are read beside the output: a full pipe would stop the script.
            let problems = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }
            input.fileHandleForWriting.write(Data(script.utf8))
            try? input.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let problem = String(decoding: await problems.value, as: UTF8.self)
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw AppleMailBridge.error(problem) }
            return String(decoding: data, as: UTF8.self)
        }.value
    }

    /// What went wrong, in words the person can act on.
    static func error(_ text: String) -> MailError {
        let host = EmailProvider.appleMailHost
        if text.contains("-1743") || text.contains("-1744") {
            return .unusableCredential("LLM Designer darf Apple Mail nicht steuern. Erlauben: Systemeinstellungen › Datenschutz & Sicherheit › Automation › LLM Designer › Mail.")
        }
        if text.contains("LLMD-KEIN-POSTEINGANG") || text.contains("-1728") || text.contains("-1719") {
            return .refused(host: host, reply: "Das Konto oder die Mail gibt es in Apple Mail nicht (mehr).")
        }
        if text.contains("-1712") { return .connection(host: host, reason: "Apple Mail antwortet nicht. Ist dort ein Fenster mit einer Frage offen?") }
        if text.contains("-600") || text.contains("-609") || text.contains("-10814") {
            return .connection(host: host, reason: "Apple Mail ließ sich nicht öffnen.")
        }
        return .refused(host: host, reply: MailError.shortened(text))
    }
}
