import SwiftUI

/// An account a sheet is about.
struct EmailSheetTarget: Identifiable, Hashable {
    let id: UUID
}

/// The accounts in the settings: add, sign in, fetch now, remove. Not an inbox: reading and answering happen in the
/// chat, in AgentSteps and in the terminal.
struct EmailSettingsSection: View {
    @Environment(AppModel.self) private var app
    @State private var adding = false
    @State private var signingIn: EmailSheetTarget?
    @State private var removing: EmailAccount?

    var body: some View {
        let center = app.email
        Section {
            ForEach(center.accountList) { account in
                EmailAccountRow(account: account, center: center, signIn: { signingIn = EmailSheetTarget(id: account.id) }, remove: { removing = account })
            }
            Button("Konto hinzufügen …") { adding = true }
                .sheet(isPresented: $adding) {
                    EmailAccountSheet { id in
                        adding = false
                        // One sheet after the other: the second waits until the first has gone.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { signingIn = EmailSheetTarget(id: id) }
                    }
                    .environment(app)
                }
                .sheet(item: $signingIn) { target in
                    EmailSignInSheet(accountID: target.id).environment(app)
                }
                .confirmationDialog("„\(removing?.displayName ?? "")“ entfernen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
                    Button("Entfernen", role: .destructive) {
                        if let removing { center.remove(removing.id) }
                        removing = nil
                    }
                } message: {
                    Text("Die Zugangsdaten verschwinden aus dem Schlüsselbund, die abgeholten Mails gehen mit dem Ordner in den Papierkorb. Beim Anbieter bleibt alles, wie es ist.")
                }
        } header: {
            Text("E-Mail")
        } footer: {
            Text("Kein Mail-Programm: Die App holt neue Mails aus dem Posteingang in die Bibliothek (E-Mail/) und sendet Text-Mails, damit Chats, Agenten und das Terminal mit ihnen arbeiten können (Werkzeuge „E-Mail“, llmd email …). Beim Anbieter bleiben die Mails ungelesen. Passwörter und Tokens liegen im Schlüsselbund, nie in der Bibliothek. Solange CometAPI die Quelle ist, erreicht keine Mail ein Modell.")
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

private struct EmailAccountRow: View {
    let account: EmailAccount
    let center: EmailCenter
    let signIn: () -> Void
    let remove: () -> Void

    var body: some View {
        let signedIn = center.isSignedIn(account.id)
        let busy = center.busy.contains(account.id)
        HStack(spacing: 10) {
            Image(systemName: account.provider.symbol)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.displayName)
                    .foregroundStyle(Theme.textPrimary)
                Text("\(account.provider.label) · \(account.address)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(status(signedIn: signedIn, busy: busy))
                    .font(.system(size: 11.5))
                    .foregroundStyle(center.lastError(account.id) != nil ? Theme.danger : Theme.textTertiary)
                    .lineLimit(2)
            }
            Spacer()
            if busy {
                ProgressView().controlSize(.small)
            } else if signedIn {
                Button("Abholen") { Task { _ = try? await center.fetch(account.id) } }
            } else {
                Button("Anmelden …", action: signIn)
            }
            Menu {
                Button(signedIn ? "Neu anmelden …" : "Anmelden …", action: signIn)
                Divider()
                Button("Entfernen …", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func status(signedIn: Bool, busy: Bool) -> String {
        if let error = center.lastError(account.id) { return error }
        if busy { return "spricht mit dem Server …" }
        guard signedIn else { return "Anmeldung fehlt" }
        let count = center.mailbox(account.id).messages(loaded: true).filter { $0.direction == .incoming }.count
        guard let last = account.lastFetch else { return "angemeldet · noch nicht abgeholt" }
        return "angemeldet · \(count) Mails · zuletzt abgeholt \(last.formatted(date: .abbreviated, time: .shortened))"
    }
}

/// A new account: provider, address, names; for Outlook the client ID of the person's own Entra registration.
struct EmailAccountSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let created: (UUID) -> Void
    @State private var provider: EmailProvider = .icloud
    @State private var address = ""
    @State private var name = ""
    @State private var senderName = ""
    @State private var clientID = ""
    @State private var problem: String?

    private var addressIsValid: Bool { EmailAddress(address: address).isValid }
    private var canAdd: Bool { addressIsValid && (provider != .outlook || clientID.isEmpty || MicrosoftOAuth.isClientID(clientID)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("E-Mail-Konto hinzufügen")
                .font(.system(size: 15, weight: .semibold))
            Form {
                Picker("Anbieter", selection: $provider) {
                    ForEach(EmailProvider.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField("Adresse", text: $address, prompt: Text("mara@icloud.com"))
                    .onChange(of: address) { _, value in
                        if let guess = EmailProvider.guess(for: value) { provider = guess }
                    }
                TextField("Name des Kontos", text: $name, prompt: Text("Privat"))
                TextField("Absendername", text: $senderName, prompt: Text("Mara Beispiel"))
                if provider == .outlook {
                    TextField("Client-ID", text: $clientID, prompt: Text("Anwendungs-ID aus Microsoft Entra"))
                    EmailOutlookHelp()
                }
            }
            .formStyle(.grouped)
            Text(provider.setupHint)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem).font(.system(size: 11.5)).foregroundStyle(Theme.danger)
            }
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Weiter") { add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func add() {
        let center = app.email
        let mailbox = EmailAddress(address: address)
        if center.accountList.contains(where: { EmailAddress(address: $0.address).sameMailbox(as: mailbox) }) {
            problem = "Für \(mailbox.address) gibt es schon ein Konto."
            return
        }
        var account = EmailAccount(provider: provider, address: mailbox.address)
        account.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        account.senderName = MIMEComposer.singleLine(senderName)
        if provider == .outlook { account.clientID = clientID.trimmingCharacters(in: .whitespaces) }
        let made = center.add(account)
        created(made.id)
    }
}

/// What the person does once in Microsoft Entra so Outlook can be reached.
private struct EmailOutlookHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Einmalig in Microsoft Entra: App-Registrierung anlegen (persönliche Microsoft-Konten zulassen), unter Authentifizierung die Plattform „iOS/macOS“ mit der Bundle-ID \(MicrosoftOAuth.bundleID) hinzufügen und „Öffentliche Clientflows zulassen“ einschalten. Die Umleitungs-URI lautet:")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(MicrosoftOAuth.redirectURI)
                .font(.system(size: 11.5, design: .monospaced))
                .textSelection(.enabled)
            Link("Microsoft Entra öffnen", destination: EmailProvider.outlook.setupURL)
                .font(.system(size: 11.5))
        }
    }
}

/// Signing in: the app password (iCloud, Gmail) or the Microsoft sign-in (Outlook). The secret goes from here to the
/// keychain and nowhere else.
struct EmailSignInSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let accountID: UUID
    @State private var password = ""
    @State private var clientID = ""
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        let center = app.email
        VStack(alignment: .leading, spacing: 14) {
            if let account = center.account(accountID) {
                Text("Anmelden: \(account.address)")
                    .font(.system(size: 15, weight: .semibold))
                Text(account.provider.setupHint)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if account.provider.usesOAuth {
                    if !MicrosoftOAuth.isClientID(account.clientID) {
                        TextField("Client-ID", text: $clientID, prompt: Text("Anwendungs-ID aus Microsoft Entra"))
                            .textFieldStyle(.roundedBorder)
                    }
                    EmailOutlookHelp()
                } else {
                    Link(account.provider == .icloud ? "App-Passwort bei Apple erstellen" : "App-Passwort bei Google erstellen", destination: account.provider.setupURL)
                        .font(.system(size: 12))
                    SecureField("App-Passwort", text: $password)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { signIn(account) }
                }
                if let problem {
                    Text(problem)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    if working { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Abbrechen") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(account.provider.usesOAuth ? "Bei Microsoft anmelden" : "Anmelden") { signIn(account) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(working || !canSignIn(account))
                }
            } else {
                Text("Das Konto gibt es nicht mehr.")
                Button("Schließen") { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func canSignIn(_ account: EmailAccount) -> Bool {
        account.provider.usesOAuth ? (MicrosoftOAuth.isClientID(account.clientID) || MicrosoftOAuth.isClientID(clientID)) : !password.isEmpty
    }

    private func signIn(_ account: EmailAccount) {
        guard canSignIn(account), !working else { return }
        let center = app.email
        working = true
        problem = nil
        Task {
            do {
                if account.provider.usesOAuth {
                    if !MicrosoftOAuth.isClientID(account.clientID) {
                        center.update(account.id) { $0.clientID = clientID.trimmingCharacters(in: .whitespaces) }
                    }
                    try await center.signInWithMicrosoft(account.id)
                } else {
                    try await center.signIn(account.id, appPassword: password)
                }
                password = ""
                working = false
                dismiss()
            } catch is CancellationError {
                working = false
            } catch {
                working = false
                problem = error.localizedDescription
            }
        }
    }
}
