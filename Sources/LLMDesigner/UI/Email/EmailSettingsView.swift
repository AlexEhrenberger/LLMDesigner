import SwiftUI

/// An account a sheet is about.
struct EmailSheetTarget: Identifiable, Hashable {
    let id: UUID
}

/// The accounts, from the inbox.
struct EmailAccountsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form { EmailSettingsSection() }
                .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 560, height: 440)
    }
}

/// The accounts in the settings: add, sign in, change, fetch now, remove. The mails are in the inbox
/// (`EmailStudioScreen`).
struct EmailSettingsSection: View {
    @Environment(AppModel.self) private var app
    @State private var adding = false
    @State private var signingIn: EmailSheetTarget?
    @State private var editing: EmailSheetTarget?
    @State private var removing: EmailAccount?

    var body: some View {
        let center = app.email
        Section {
            ForEach(center.accountList) { account in
                EmailAccountRow(account: account, center: center, signIn: { signingIn = EmailSheetTarget(id: account.id) },
                                edit: { editing = EmailSheetTarget(id: account.id) }, remove: { removing = account })
            }
            Button("Konto hinzufügen …") { adding = true }
                .sheet(isPresented: $adding) {
                    EmailAccountSheet { id in
                        adding = false
                        // One sheet after the other: the second waits until the first has gone.
                        guard !center.isSignedIn(id) else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { signingIn = EmailSheetTarget(id: id) }
                    }
                    .environment(app)
                }
                .sheet(item: $signingIn) { target in
                    EmailSignInSheet(accountID: target.id).environment(app)
                }
                .sheet(item: $editing) { target in
                    EmailAccountEditSheet(accountID: target.id).environment(app)
                }
                .confirmationDialog("„\(removing?.displayName ?? "")“ entfernen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
                    Button("Entfernen", role: .destructive) {
                        if let removing { app.removeEmailAccount(removing.id) }
                        removing = nil
                    }
                } message: {
                    Text(EmailCenter.removalNote)
                }
        } header: {
            Text("E-Mail")
        } footer: {
            Text("Das Postfach zeigt die Mails aus dem Posteingang und sendet neue. Sie liegen in der Bibliothek (E-Mail/); beim Anbieter ändert sich nichts, dort bleiben sie auch ungelesen. Chats und Agenten können mit ihnen arbeiten (Werkzeuge „E-Mail“) und Entwürfe schreiben. Senden können sie nie allein: Jede Mail braucht deine Bestätigung, und das lässt sich nicht abschalten. Passwörter und Tokens liegen im Schlüsselbund, nie in der Bibliothek. Solange CometAPI die Quelle ist, erreicht keine Mail ein Modell.")
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

private struct EmailAccountRow: View {
    let account: EmailAccount
    let center: EmailCenter
    let signIn: () -> Void
    let edit: () -> Void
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
                Button("Name und Signatur …", action: edit)
                Button(account.provider.usesAppleMail ? "Konto aus Apple Mail wählen …" : signedIn ? "Neu anmelden …" : "Anmelden …", action: signIn)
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

/// What an account is called, the name in its From line and what stands under its mails.
private struct EmailAccountEditSheet: View {
    @Environment(AppModel.self) private var app
    let accountID: UUID
    @State private var name = ""
    @State private var senderName = ""
    @State private var signature = ""

    var body: some View {
        let account = app.email.account(accountID)
        StudioSheetFrame(title: account?.address ?? "Konto", subtitle: account?.provider.label, canSave: account != nil) {
            app.email.update(accountID) {
                $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                $0.senderName = MIMEComposer.singleLine(senderName)
                $0.signature = signature.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } content: {
            StudioFormRow(label: "Name") { StudioField(placeholder: "Privat", text: $name) }
            StudioFormRow(label: "Absendername") { StudioField(placeholder: "Mara Beispiel", text: $senderName) }
            StudioFormRow(label: "Signatur") {
                TextEditor(text: $signature)
                    .font(.system(size: 12.5))
                    .scrollContentBackground(.hidden)
                    .padding(5)
                    .frame(height: 110)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.ink.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.border))
                    .accessibilityLabel("Signatur")
            }
        }
        .onAppear {
            name = account?.name ?? ""
            senderName = account?.senderName ?? ""
            signature = account?.signature ?? ""
        }
    }
}

/// The accounts set up in Apple Mail, to choose one. The list only comes on request: asking for it opens the program
/// and lets macOS ask whether this app may control it.
private struct EmailAppleMailPicker: View {
    @Environment(AppModel.self) private var app
    @Binding var chosen: AppleMailAccount?
    @State private var accounts: [AppleMailAccount]?
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let accounts, !accounts.isEmpty {
                Picker("Konto in Apple Mail", selection: $chosen) {
                    Text("Bitte wählen").tag(AppleMailAccount?.none)
                    ForEach(accounts) { Text($0.address.isEmpty ? $0.name : "\($0.name) – \($0.address)").tag(AppleMailAccount?.some($0)) }
                }
            } else {
                HStack(spacing: 8) {
                    Button(accounts == nil ? "Konten aus Apple Mail zeigen" : "Noch einmal nachsehen") { load() }.disabled(working)
                    if working { ProgressView().controlSize(.small) }
                }
                if accounts != nil { hint("In Apple Mail ist noch kein Konto eingerichtet.") }
            }
            if let problem { hint(problem).foregroundStyle(Theme.danger) }
            Link("Internetaccounts in den Systemeinstellungen öffnen", destination: EmailProvider.appleMail.setupURL)
                .font(.system(size: 11.5))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
    }

    private func load() {
        working = true
        problem = nil
        Task {
            do {
                let found = try await app.email.appleMailAccounts()
                accounts = found
                if found.count == 1 { chosen = found[0] }
            } catch {
                problem = error.localizedDescription
            }
            working = false
        }
    }
}

/// A new account: provider, address, names; for Outlook the client ID of the person's own Entra registration.
struct EmailAccountSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let created: (UUID) -> Void
    @State private var provider: EmailProvider
    @State private var appleMail: AppleMailAccount?
    @State private var address = ""
    @State private var name = ""
    @State private var senderName = ""
    @State private var clientID = ""
    @State private var problem: String?

    init(provider: EmailProvider = .gmail, created: @escaping (UUID) -> Void) {
        self.created = created
        _provider = State(initialValue: provider)
    }

    private var addressIsValid: Bool { EmailAddress(address: address).isValid }
    /// An address of a company or university: Microsoft rarely lets other programs in there.
    private var isOrganisation: Bool { provider == .outlook && addressIsValid && EmailProvider.guess(for: address) != .outlook }
    private var canAdd: Bool { addressIsValid && (provider != .appleMail || appleMail != nil) && (provider != .outlook || clientID.isEmpty || MicrosoftOAuth.isClientID(clientID)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("E-Mail-Konto hinzufügen")
                .font(.system(size: 15, weight: .semibold))
            Form {
                Picker("Anbieter", selection: $provider) {
                    ForEach(EmailProvider.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                if provider == .appleMail {
                    EmailAppleMailPicker(chosen: $appleMail)
                        .onChange(of: appleMail) { _, found in
                            guard let found else { return }
                            address = found.address
                            if name.isEmpty { name = found.name }
                        }
                }
                TextField("Adresse", text: $address, prompt: Text(provider == .gmail ? "mara@gmail.com" : "mara@beispiel.de"))
                    .onChange(of: address) { _, value in
                        // Apple Mail was chosen on purpose and takes every address.
                        if provider != .appleMail, let guess = EmailProvider.guess(for: value) { provider = guess }
                    }
                TextField("Name des Kontos", text: $name, prompt: Text("Privat"))
                TextField("Absendername", text: $senderName, prompt: Text("Mara Beispiel"))
                if isOrganisation {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Das sieht nach dem Postfach einer Hochschule oder Firma aus. Dort lässt Microsoft meist nur freigegebene Programme zu. Einfacher: das Postfach in Apple Mail einrichten und es von dort holen.")
                            .font(.system(size: 11.5))
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Über Apple Mail verbinden") { provider = .appleMail }
                    }
                }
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
        .frame(width: 520)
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
        if provider == .appleMail { account.mailAccountID = appleMail?.id ?? "" }
        if provider == .outlook { account.clientID = clientID.trimmingCharacters(in: .whitespaces) }
        let made = center.add(account)
        created(made.id)
    }
}

/// What the person does once in Microsoft Entra so Outlook can be reached.
private struct EmailOutlookHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Einmalig in Microsoft Entra: App-Registrierung anlegen (Konten in allen Organisationsverzeichnissen und persönliche Microsoft-Konten zulassen), unter Authentifizierung die Plattform „iOS/macOS“ mit der Bundle-ID \(MicrosoftOAuth.bundleID) hinzufügen und „Öffentliche Clientflows zulassen“ einschalten. Die Umleitungs-URI lautet:")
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

/// Signing in: the app password (iCloud, Gmail), the Microsoft sign-in (Outlook) or the choice of an account in Apple
/// Mail. The secret goes from here to the
/// keychain and nowhere else.
struct EmailSignInSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let accountID: UUID
    @State private var password = ""
    @State private var clientID = ""
    @State private var appleMail: AppleMailAccount?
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
                if account.provider.usesAppleMail {
                    EmailAppleMailPicker(chosen: $appleMail)
                } else if account.provider.usesOAuth {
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
                    Button(account.provider.usesOAuth ? "Bei Microsoft anmelden" : account.provider.usesAppleMail ? "Übernehmen" : "Anmelden") { signIn(account) }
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
        if account.provider.usesAppleMail { return appleMail != nil }
        return account.provider.usesOAuth ? (MicrosoftOAuth.isClientID(account.clientID) || MicrosoftOAuth.isClientID(clientID)) : !password.isEmpty
    }

    private func signIn(_ account: EmailAccount) {
        guard canSignIn(account), !working else { return }
        let center = app.email
        if let appleMail, account.provider.usesAppleMail {
            center.chooseAppleMailAccount(appleMail, for: account.id)
            return dismiss()
        }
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
