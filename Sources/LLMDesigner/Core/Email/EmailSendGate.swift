import CryptoKit
import Foundation
import LLMDProtocol

/// Proof that the person agreed to exactly this mail. `EmailCenter.send` takes no mail without one, and one can only be
/// made in this file: by the click on "Senden" in the app's own editor, or from the consent the registry got for a
/// call. There is no setting that skips it, and no chat, agent, terminal or MCP client can make one.
struct EmailSendPermit: Sendable {
    /// What was agreed to. A mail that changed afterwards no longer fits.
    let fingerprint: String

    fileprivate init(_ draft: EmailDraft) {
        fingerprint = EmailSendGate.fingerprint(draft)
    }

    func covers(_ draft: EmailDraft) -> Bool { fingerprint == EmailSendGate.fingerprint(draft) }
}

/// The one door through which a mail leaves this Mac.
@MainActor
enum EmailSendGate {
    /// The consent every mail needs when it wasn't the person who pressed "Senden".
    static let reason = "Die Mail verlässt diesen Mac und lässt sich nicht zurückholen. Diese Rückfrage lässt sich nicht abschalten."

    /// The person pressed "Senden" in the editor, with the whole mail before them. Only `EmailComposerView` calls this.
    static func pressedSend(_ draft: EmailDraft) -> EmailSendPermit {
        EmailSendPermit(draft)
    }

    /// The person agreed in the dialog (or in the inbox of an agent's run) to this call with this mail.
    static func agreed(to draft: EmailDraft, in context: ActionContext) throws -> EmailSendPermit {
        guard let consent = context.consent, consent.version == fingerprint(draft) else {
            throw RPCError.denied("Eine Mail geht nur hinaus, wenn du genau dieser Mail zugestimmt hast.")
        }
        return EmailSendPermit(draft)
    }

    /// What the safety rule has to know about a mail an action wants to send: it asks on every channel, whatever the
    /// levels of the channel, the chat or the task say, and shows the whole mail.
    static func preflight(_ draft: EmailDraft) -> ActionPreflight {
        var check = ActionPreflight()
        check.target = "Von \(draft.from.address) an " + draft.recipients.map(\.address).joined(separator: ", ")
        check.detail = "Betreff: \(draft.subject)\n\n\(draft.text)"
        check.review = draft.review
        check.needsConsent = reason
        check.version = fingerprint(draft)
        return check
    }

    /// Everything the recipients get, and who they are. Each field goes in with its length, so moving text from one
    /// field to the next gives another fingerprint.
    nonisolated static func fingerprint(_ draft: EmailDraft) -> String {
        var hash = SHA256()
        func add(_ data: Data) {
            withUnsafeBytes(of: UInt64(data.count)) { hash.update(bufferPointer: $0) }
            hash.update(data: data)
        }
        func add(_ text: String) { add(Data(text.utf8)) }
        add(draft.from.display)
        for list in [draft.to, draft.cc, draft.bcc] { add(list.map(\.display).joined(separator: "\n")) }
        add(draft.subject)
        add(draft.text)
        add(draft.inReplyTo)
        for file in draft.attachments {
            add(file.name)
            add(file.type)
            add(file.data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
