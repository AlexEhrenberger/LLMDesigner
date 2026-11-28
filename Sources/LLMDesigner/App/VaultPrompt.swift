import AppKit

/// The password dialogs of the Tresor. They are AppKit alerts with secure fields, so they also work at launch, before
/// the window exists. A password never leaves these functions except to derive the key.
@MainActor
enum VaultPrompt {
    /// Asks for the password of the Tresor at `url` until it opens or the person gives up; nil when cancelled.
    static func unlock(_ url: URL, reason: String) -> AppLibrary? {
        let vault: LibraryVault
        do {
            vault = try LibraryVault.open(url)
        } catch {
            show(error.localizedDescription)
            return nil
        }
        var hint = reason
        while true {
            guard let password = password(title: "Tresor „\(vault.name)“ öffnen", text: hint) else { return nil }
            do {
                return try VaultSession.unlock(vault, password: password).library()
            } catch VaultError.wrongPassword {
                hint = "Das Passwort stimmt nicht. Versuch es noch einmal."
            } catch {
                show("Der Tresor ließ sich nicht öffnen: \(error.localizedDescription)")
                return nil
            }
        }
    }

    /// One password; nil when cancelled.
    static func password(title: String, text: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.icon = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "Passwort"
        alert.accessoryView = field
        alert.addButton(withTitle: "Öffnen")
        alert.addButton(withTitle: "Abbrechen")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue
        return value.isEmpty ? nil : value
    }

    /// A new password, typed twice and long enough; nil when cancelled.
    static func newPassword(title: String, text: String) -> String? {
        var problem: String?
        while true {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = problem.map { "\($0)\n\n\(text)" } ?? text
            alert.icon = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: nil)
            let first = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 300, height: 24))
            first.placeholderString = "Neues Passwort (mindestens \(LibraryVault.minimumPasswordLength) Zeichen)"
            let second = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
            second.placeholderString = "Passwort wiederholen"
            first.nextKeyView = second
            let stack = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 54))
            stack.addSubview(first)
            stack.addSubview(second)
            alert.accessoryView = stack
            alert.addButton(withTitle: "Verschlüsseln")
            alert.addButton(withTitle: "Abbrechen")
            alert.window.initialFirstResponder = first
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            do {
                try LibraryVault.checkPassword(first.stringValue, repeated: second.stringValue)
                return first.stringValue
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private static func show(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Tresor"
        alert.informativeText = text
        alert.runModal()
    }
}
