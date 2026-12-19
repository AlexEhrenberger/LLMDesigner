import Foundation
import UniformTypeIdentifiers

/// The folders of the inbox screen. They are views on what is in the library, not folders at the provider.
enum EmailFolder: String, CaseIterable, Identifiable, Sendable {
    case inbox = "eingang", done = "erledigt", drafts = "entwuerfe", sent = "gesendet"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inbox: "Eingang"
        case .done: "Erledigt"
        case .drafts: "Entwürfe"
        case .sent: "Gesendet"
        }
    }

    var symbol: String {
        switch self {
        case .inbox: "tray"
        case .done: "checkmark.circle"
        case .drafts: "pencil.and.scribble"
        case .sent: "paperplane"
        }
    }

    func contains(_ message: EmailMessage) -> Bool {
        switch self {
        case .inbox: message.direction == .incoming && !message.isDone
        case .done: message.direction == .incoming && message.isDone
        case .drafts: message.direction == .draft
        case .sent: message.direction == .outgoing
        }
    }

    static func of(_ message: EmailMessage) -> EmailFolder {
        allCases.first { $0.contains(message) } ?? .inbox
    }
}

/// A mail being written: what stands in the editor, as typed.
@MainActor
@Observable
final class EmailComposer: Identifiable {
    nonisolated let id = UUID()
    var accountID: UUID
    var to = ""
    var cc = ""
    var bcc = ""
    var subject = ""
    var text = ""
    var attachments: [EmailFile] = []
    var showsCopies = false
    var inReplyTo = ""
    var references: [String] = []
    /// The mail this one answers.
    var answersID: UUID?
    /// The kept draft, once there is one.
    var draftID: UUID?
    /// An agent wrote this draft.
    var isFromAgent = false
    var isSending = false
    var problem: String?
    /// What the editor held when it opened or was last kept; nothing is kept of a mail nobody wrote anything in.
    private var keptState = ""

    /// Files of one mail together; providers refuse more than about 25 MB, and base64 adds a third.
    static let maxAttachmentBytes = 18 * 1024 * 1024

    init(_ draft: EmailDraft, accountID: UUID) {
        self.accountID = accountID
        func line(_ list: [EmailAddress]) -> String { list.map(\.display).joined(separator: ", ") }
        to = line(draft.to)
        cc = line(draft.cc)
        bcc = line(draft.bcc)
        subject = draft.subject
        text = draft.text
        attachments = draft.attachments
        inReplyTo = draft.inReplyTo
        references = draft.references
        showsCopies = !draft.cc.isEmpty || !draft.bcc.isEmpty
        markKept()
    }

    private var state: String {
        ([accountID.uuidString, to, cc, bcc, subject, text] + attachments.map(\.id.uuidString)).joined(separator: "\u{1F}")
    }

    var hasChanges: Bool { state != keptState }
    func markKept() { keptState = state }

    /// The mail as it would go out; what can't be read as an address is an error.
    func checkedDraft(from sender: EmailAddress) throws -> EmailDraft {
        var draft = lenientDraft(from: sender)
        draft.to = try EmailArgs.addresses([to], "An")
        draft.cc = try EmailArgs.addresses([cc], "Cc")
        draft.bcc = try EmailArgs.addresses([bcc], "Bcc")
        return draft
    }

    /// The same for keeping: half an address is no reason to lose the text.
    func lenientDraft(from sender: EmailAddress) -> EmailDraft {
        EmailDraft(from: sender, to: EmailAddress.parseList(to), cc: EmailAddress.parseList(cc), bcc: EmailAddress.parseList(bcc),
                   subject: MIMEComposer.singleLine(subject), text: text, inReplyTo: inReplyTo, references: references, attachments: attachments)
    }

    /// Adds files the person chose or dropped; one that can't be read or is too large is named in `problem`.
    func attach(_ urls: [URL]) {
        problem = nil
        for url in urls {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]))
            guard size?.isDirectory != true else {
                problem = "„\(url.lastPathComponent)“ ist ein Ordner. Bitte als Archiv (.zip) anhängen."
                continue
            }
            let total = attachments.reduce(0) { $0 + $1.data.count } + (size?.fileSize ?? 0)
            guard total <= Self.maxAttachmentBytes else {
                problem = "Mit „\(url.lastPathComponent)“ wären die Anhänge größer als 18 MB; das nehmen viele Anbieter nicht an."
                continue
            }
            guard let data = try? Data(contentsOf: url) else {
                problem = "„\(url.lastPathComponent)“ ließ sich nicht lesen."
                continue
            }
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            attachments.append(EmailFile(name: MIMEComposer.safeFileName(url.lastPathComponent), type: type, data: data))
        }
    }
}

/// What the inbox shows: account, folder, the chosen mail, the search, and a mail being written. It lives with the
/// `AppModel`, so a mail half written survives a look into another studio.
@MainActor
@Observable
final class EmailStudioModel {
    /// nil: all accounts together.
    var accountID: UUID?
    var folder: EmailFolder = .inbox
    var selection: UUID?
    var query = ""
    var unreadOnly = false
    var composer: EmailComposer?
    var message: String?
    var messageIsError = false
    /// The accounts whose oldest mail is here already.
    var reachedOldest: Set<UUID> = []

    func report(_ text: String?, isError: Bool = false) {
        message = text
        messageIsError = isError
    }

    /// The mails of the open folder, newest first. The chosen one stays in the list when reading it took it out of
    /// "Ungelesen".
    func messages(_ center: EmailCenter) -> [EmailMessage] {
        center.allMessages(account: accountID).filter { message in
            folder.contains(message) && (!unreadOnly || folder != .inbox || !message.isRead || message.id == selection) && message.matches(query)
        }
    }
}
