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

    /// Shows the sign-in of an account in the app; only the person types the app password or signs in at Microsoft.
    func requestEmailSignIn(_ id: UUID) {
        email.signInRequest = id
        NSApp.activate()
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
                throw RPCError.invalidParams("Bitte provider angeben: icloud, gmail oder outlook.")
            }
            return guess
        }
        guard let provider = EmailProvider(rawValue: text) else {
            throw RPCError.invalidParams("„\(text)“ ist kein Anbieter. Möglich: icloud, gmail, outlook.")
        }
        return provider
    }
}
