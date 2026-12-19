import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The editor for a mail. Its "Senden" is the person's yes to the mail that stands there; it is the only place in the
/// app that sends without asking again.
struct EmailComposerView: View {
    @Environment(AppModel.self) private var app
    @Bindable var composer: EmailComposer
    @FocusState private var focus: Field?
    @State private var asksForSubject = false
    @State private var asksToDiscard = false
    @State private var isTargeted = false

    fileprivate enum Field: Hashable { case to, cc, bcc, subject }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if composer.isFromAgent { agentHint }
            if let problem = composer.problem {
                CalendarMessageBar(text: problem, isError: true) { composer.problem = nil }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                row("Von") { accountPicker }
                Divider()
                EmailRecipientField(label: "An", text: $composer.to, field: .to, focus: $focus) {
                    if !composer.showsCopies {
                        Button("Cc/Bcc") { composer.showsCopies = true }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                Divider()
                if composer.showsCopies {
                    EmailRecipientField(label: "Cc", text: $composer.cc, field: .cc, focus: $focus) { EmptyView() }
                    Divider()
                    EmailRecipientField(label: "Bcc", text: $composer.bcc, field: .bcc, focus: $focus) { EmptyView() }
                    Divider()
                }
                row("Betreff") {
                    TextField("", text: $composer.subject)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .focused($focus, equals: .subject)
                        .accessibilityLabel("Betreff")
                }
            }
            Divider()
            if !composer.attachments.isEmpty {
                files
                Divider()
            }
            EmailTextView(text: $composer.text, focusOnAppear: composer.answersID != nil && composer.draftID == nil)
        }
        .disabled(composer.isSending)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.03)))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isTargeted ? Theme.accent : Theme.border, lineWidth: isTargeted ? 2 : 1))
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            composer.attach(files)
            return !files.isEmpty
        } isTargeted: { isTargeted = $0 }
        .onAppear { if composer.to.isEmpty { focus = .to } }
        .confirmationDialog("Ohne Betreff senden?", isPresented: $asksForSubject) {
            Button("Ohne Betreff senden") { send() }
            Button("Zurück", role: .cancel) { focus = .subject }
        }
        .confirmationDialog("Mail verwerfen?", isPresented: $asksToDiscard) {
            Button("Verwerfen", role: .destructive) { app.discardEmailComposer() }
            Button("Weiter schreiben", role: .cancel) {}
        } message: {
            Text(composer.draftID == nil ? "Was du geschrieben hast, geht verloren." : "Der Entwurf kommt in den Papierkorb, spätere Änderungen gehen verloren.")
        }
    }

    // MARK: Bar

    private var bar: some View {
        HStack(spacing: 8) {
            Text(composer.answersID != nil ? "Antwort" : composer.draftID != nil ? "Entwurf" : "Neue Mail")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            IconButton(systemName: "paperclip", help: "Dateien anhängen …", size: 13, frameSize: 28) { chooseFiles() }
            IconButton(systemName: "trash", help: "Verwerfen", size: 13, frameSize: 28) {
                if composer.hasChanges || composer.draftID != nil { asksToDiscard = true } else { app.discardEmailComposer() }
            }
            Button("Entwurf sichern") {
                app.keepEmailComposer()
                app.emailStudio.report("Der Entwurf ist gesichert.")
            }
            .disabled(!composer.hasChanges)
            .help("Als Entwurf in der Bibliothek behalten (⌘S)")
            .keyboardShortcut("s", modifiers: .command)
            Button {
                if composer.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { asksForSubject = true } else { send() }
            } label: {
                if composer.isSending {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Senden", systemImage: "paperplane.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(composer.isSending || composer.to.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .help("Diese Mail senden (⌘↩)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var agentHint: some View {
        Label("Diesen Entwurf hat ein Agent geschrieben. Lies ihn, bevor du ihn sendest: Empfänger, Betreff und Text.", systemImage: "sparkles")
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Theme.warning.opacity(0.12))
    }

    private func send() {
        guard let account = app.email.account(composer.accountID) else {
            composer.problem = "Das Konto gibt es nicht mehr. Bitte ein anderes wählen."
            return
        }
        do {
            let draft = try composer.checkedDraft(from: account.sender)
            // The click stands for exactly the mail in the editor at this moment.
            let permit = EmailSendGate.pressedSend(draft)
            Task { await app.sendEmailComposer(permit: permit, draft: draft) }
        } catch {
            composer.problem = error.localizedDescription
        }
    }

    // MARK: Head

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 48, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 32)
    }

    private var accountPicker: some View {
        Picker("", selection: $composer.accountID) {
            ForEach(app.email.accountList) { account in
                Text(account.sender.display + (app.email.isSignedIn(account.id) ? "" : " (nicht angemeldet)")).tag(account.id)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .buttonStyle(.borderless)
        .accessibilityLabel("Absender")
    }

    // MARK: Files

    private var files: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(composer.attachments) { file in
                    Button { composer.attachments.removeAll { $0.id == file.id } } label: { EmailFileChip(info: file.info, symbol: "xmark.circle") }
                        .buttonStyle(.plain)
                        .help("„\(file.name)“ wieder entfernen")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Dateien anhängen"
        panel.prompt = "Anhängen"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK { composer.attach(panel.urls) }
    }
}

/// A line of recipients. While one is being typed, matching people from the address books and from earlier mails stand
/// below it.
private struct EmailRecipientField<Trailing: View>: View {
    @Environment(AppModel.self) private var app
    let label: String
    @Binding var text: String
    let field: EmailComposerView.Field
    var focus: FocusState<EmailComposerView.Field?>.Binding
    @ViewBuilder var trailing: Trailing
    @State private var suggestions: [EmailAddress] = []
    @State private var highlighted = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 48, alignment: .leading)
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused(focus, equals: field)
                    .accessibilityLabel(label)
                    .onChange(of: text) { _, value in
                        highlighted = 0
                        suggestions = focus.wrappedValue == field ? EmailRecipients.suggestions(for: value, app: app) : []
                    }
                    .onChange(of: focus.wrappedValue) { _, now in if now != field { suggestions = [] } }
                    .onKeyPress(.downArrow) { move(1) }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onKeyPress(.escape) {
                        guard !suggestions.isEmpty else { return .ignored }
                        suggestions = []
                        return .handled
                    }
                    .onKeyPress(.tab) { takeHighlighted() }
                    .onSubmit { _ = takeHighlighted() }
                trailing
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(suggestions.enumerated()), id: \.offset) { index, address in
                        Button { take(address) } label: {
                            HStack(spacing: 8) {
                                EmailAvatar(address: address, size: 20)
                                Text(address.name.isEmpty ? address.address : address.name).foregroundStyle(Theme.textPrimary)
                                if !address.name.isEmpty { Text(address.address).foregroundStyle(Theme.textTertiary) }
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(index == highlighted ? Theme.selection : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 62)
                .padding(.trailing, 14)
                .padding(.bottom, 6)
            }
        }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !suggestions.isEmpty else { return .ignored }
        highlighted = min(max(highlighted + step, 0), suggestions.count - 1)
        return .handled
    }

    private func takeHighlighted() -> KeyPress.Result {
        guard suggestions.indices.contains(highlighted) else { return .ignored }
        take(suggestions[highlighted])
        return .handled
    }

    private func take(_ address: EmailAddress) {
        text = EmailRecipients.completing(text, with: address)
        suggestions = []
        // The field changed under the typing; the next change must not suggest the same person again.
        DispatchQueue.main.async { suggestions = [] }
    }
}

/// Who a recipient that is being typed may be.
@MainActor
enum EmailRecipients {
    /// Where the last recipient starts: after the last comma or semicolon outside quotes.
    nonisolated static func split(_ text: String) -> (before: String, last: String) {
        var quoted = false
        var cut = text.startIndex
        for index in text.indices {
            if text[index] == "\"" { quoted.toggle() }
            if !quoted, text[index] == "," || text[index] == ";" { cut = text.index(after: index) }
        }
        return (String(text[..<cut]), text[cut...].trimmingCharacters(in: .whitespaces))
    }

    nonisolated static func completing(_ text: String, with address: EmailAddress) -> String {
        let before = split(text).before
        return before + (before.isEmpty ? "" : " ") + address.display + ", "
    }

    /// People from the address books first, then who wrote or was written to, the latest first.
    static func suggestions(for text: String, app: AppModel, limit: Int = 6) -> [EmailAddress] {
        let (before, last) = split(text)
        guard last.count >= 2, !last.contains("<") else { return [] }
        let taken = EmailAddress.parseList(before)
        var found: [EmailAddress] = []
        func offer(_ address: EmailAddress) {
            guard found.count < limit, address.isValid, !(taken + found).contains(where: { $0.sameMailbox(as: address) }),
                  address.name.localizedStandardContains(last) || address.address.localizedStandardContains(last) else { return }
            found.append(address)
        }
        app.addressBooks.loadIfNeeded()
        for contact in app.addressBookList.flatMap(\.contacts) {
            for email in contact.emails { offer(EmailAddress(name: contact.displayName == email.value ? "" : contact.displayName, address: email.value)) }
        }
        for message in app.email.allMessages() {
            if found.count >= limit { break }
            if let from = message.from { offer(from) }
            if message.direction != .incoming { message.to.forEach(offer) }
        }
        return found
    }
}
