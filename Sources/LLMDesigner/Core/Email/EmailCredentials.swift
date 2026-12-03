import Foundation
import Security

/// What an account signs in with. Never part of the library, an action's result, the log or an error message.
enum EmailSecret: Codable, Equatable, Sendable {
    /// iCloud, Gmail: the app password the person made at Apple or Google.
    case appPassword(String)
    /// Outlook: the refresh token Microsoft gave after the person signed in. Access tokens stay in memory only.
    case oauth(refreshToken: String)

    private enum CodingKeys: String, CodingKey { case art, geheimnis }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let secret = try c.decode(String.self, forKey: .geheimnis)
        self = try c.decode(String.self, forKey: .art) == "oauth" ? .oauth(refreshToken: secret) : .appPassword(secret)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .appPassword(let password):
            try c.encode("app-passwort", forKey: .art)
            try c.encode(password, forKey: .geheimnis)
        case .oauth(let token):
            try c.encode("oauth", forKey: .art)
            try c.encode(token, forKey: .geheimnis)
        }
    }
}

/// Where the secrets of the accounts are kept, by account id. In the app the keychain; in tests a dictionary, so no
/// test touches the person's keychain.
protocol EmailCredentialStore: AnyObject, Sendable {
    func secret(for account: UUID) -> EmailSecret?
    /// Whether there is one, without reading it (reading may make macOS ask for the login password).
    func hasSecret(for account: UUID) -> Bool
    func store(_ secret: EmailSecret, for account: UUID, label: String) throws
    func remove(for account: UUID)
}

/// The login keychain, one generic password per account. The app is signed ad hoc, so after every new build macOS
/// asks once whether the app may read the item ("Immer erlauben"); that is the keychain doing its job.
final class KeychainEmailCredentials: EmailCredentialStore {
    static let service = "app.llmdesigner.LLMDesigner.email"

    private func query(_ account: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: account.uuidString]
    }

    func secret(for account: UUID) -> EmailSecret? {
        var query = query(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(EmailSecret.self, from: data)
    }

    func hasSecret(for account: UUID) -> Bool {
        var query = query(account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
    }

    func store(_ secret: EmailSecret, for account: UUID, label: String) throws {
        let data = try JSONEncoder().encode(secret)
        let base = query(account)
        let update: [String: Any] = [kSecValueData as String: data, kSecAttrLabel as String: label]
        var status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = base
            add.merge(update) { $1 }
            add[kSecAttrDescription as String] = "LLM Designer: E-Mail-Zugang"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            let reason = (SecCopyErrorMessageString(status, nil) as String?) ?? "Fehler \(status)"
            throw MailError.unusableCredential("Der Zugang konnte nicht im Schlüsselbund gesichert werden: \(reason)")
        }
    }

    func remove(for account: UUID) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// For tests and previews.
final class MemoryEmailCredentials: EmailCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var secrets: [UUID: EmailSecret] = [:]

    func secret(for account: UUID) -> EmailSecret? { lock.withLock { secrets[account] } }
    func hasSecret(for account: UUID) -> Bool { lock.withLock { secrets[account] != nil } }
    func store(_ secret: EmailSecret, for account: UUID, label: String) throws { lock.withLock { secrets[account] = secret } }
    func remove(for account: UUID) { _ = lock.withLock { secrets.removeValue(forKey: account) } }
}
