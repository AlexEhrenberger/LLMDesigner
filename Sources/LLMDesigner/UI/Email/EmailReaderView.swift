import AppKit
import SwiftUI

/// A mail to read: who, when, what, its files and its text, as the sender set it or plain.
struct EmailReaderView: View {
    @Environment(AppModel.self) private var app
    let message: EmailMessage
    @State private var content: EmailContent?
    @State private var pictures = false
    @State private var prefersText = false
    @State private var htmlUnavailable = false
    @State private var showsRecipients = false
    @State private var link: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let html = content?.html, showsHTML, !pictures, EmailHTMLPage.hasRemotePictures(html) { picturesBar }
            if !message.attachments.isEmpty { attachments }
            Divider()
            mailBody
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.03)))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
        .task(id: message.id) {
            let loaded = await app.email.content(of: message)
            if !Task.isCancelled { content = loaded }
        }
        .confirmationDialog("Link öffnen?", isPresented: Binding(get: { link != nil }, set: { if !$0 { link = nil } }), presenting: link) { url in
            Button("Im Browser öffnen") { NSWorkspace.shared.open(url) }
            Button("Adresse kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { url in
            Text("Er führt zu \(url.host ?? "?"):\n\(String(url.absoluteString.prefix(400)))")
        }
    }

    private var showsHTML: Bool { content?.html != nil && !prefersText && !htmlUnavailable }

    private func open(_ url: URL) {
        if let mail = EmailLink.mailto(url) {
            app.composeEmail(to: mail.to, subject: mail.subject)
        } else {
            link = url
        }
    }

    // MARK: Head

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(message.subjectOrPlaceholder)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                actions
            }
            HStack(alignment: .top, spacing: 10) {
                EmailAvatar(address: message.direction == .incoming ? message.from : message.to.first, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    senderLine
                    recipientLine
                    if showsRecipients { recipientDetails }
                }
                Spacer(minLength: 8)
                Text(message.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Locale(identifier: "de_DE"))))
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
            if let answer = message.answeredBy.flatMap(app.email.message) {
                Button {
                    app.openEmailStudio(mail: answer.id)
                } label: {
                    Label("Beantwortet am \(answer.date.formatted(date: .abbreviated, time: .shortened))", systemImage: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
                .help("Deine Antwort zeigen")
            }
        }
        .padding(14)
    }

    /// The address stands next to the name: the name alone is whatever the sender wants it to be.
    private var senderLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(message.from.map { $0.name.isEmpty ? $0.address : $0.name } ?? "Unbekannter Absender")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .layoutPriority(1)
            if let from = message.from, !from.name.isEmpty {
                Text(from.address)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .truncationMode(.middle)
            }
        }
        .lineLimit(1)
        .textSelection(.enabled)
    }

    private var recipientLine: some View {
        Button { withAnimation(.snappy(duration: 0.15)) { showsRecipients.toggle() } } label: {
            HStack(spacing: 4) {
                Text("An " + (message.to.isEmpty ? "–" : message.to.map { $0.name.isEmpty ? $0.address : $0.name }.joined(separator: ", "))
                    + (message.cc.isEmpty ? "" : " · Cc \(message.cc.count)") + (message.bcc.isEmpty ? "" : " · Bcc \(message.bcc.count)"))
                    .lineLimit(1)
                Image(systemName: showsRecipients ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.textTertiary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Alle Empfänger und Adressen zeigen")
    }

    private var recipientDetails: some View {
        VStack(alignment: .leading, spacing: 2) {
            recipients("Von", message.from.map { [$0] } ?? [])
            recipients("Antwort an", message.replyTo)
            recipients("An", message.to)
            recipients("Cc", message.cc)
            recipients("Bcc", message.bcc)
        }
        .padding(.top, 3)
    }

    @ViewBuilder
    private func recipients(_ label: String, _ list: [EmailAddress]) -> some View {
        if !list.isEmpty {
            (Text(label + ": ").foregroundStyle(Theme.textTertiary) + Text(list.prefix(40).map(\.display).joined(separator: ", ") + (list.count > 40 ? " und \(list.count - 40) weitere" : "")).foregroundStyle(Theme.textSecondary))
                .font(.system(size: 11.5))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            IconButton(systemName: "arrowshape.turn.up.left", help: "Antworten (⌘R)", size: 13, frameSize: 28) { app.replyToEmail(message, all: false) }
            if message.to.count + message.cc.count > 1 {
                IconButton(systemName: "arrowshape.turn.up.left.2", help: "Allen antworten (⇧⌘R)", size: 13, frameSize: 28) { app.replyToEmail(message, all: true) }
            }
            IconButton(systemName: "arrowshape.turn.up.right", help: "Weiterleiten", size: 13, frameSize: 28) { Task { await app.forwardEmail(message) } }
            if message.direction == .incoming {
                IconButton(systemName: message.isDone ? "tray.and.arrow.down" : "checkmark.circle", help: message.isDone ? "Zurück in den Eingang" : "Erledigt: aus dem Eingang nehmen", size: 13, frameSize: 28) {
                    app.markEmail(message, done: !message.isDone)
                }
            }
            IconMenu(systemName: "ellipsis", help: "Mehr", size: 13, frameSize: 28) {
                if message.direction == .incoming {
                    Button("Als ungelesen markieren") { app.markEmailUnread(message) }
                }
                if content?.html != nil, !htmlUnavailable {
                    Button(prefersText ? "Formatiert zeigen" : "Als reinen Text zeigen") { prefersText.toggle() }
                }
                Button("Text kopieren") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.text, forType: .string)
                }
                Divider()
                Button("Als Datei sichern (.eml) …") { saveWhole() }
            }
        }
    }

    // MARK: Files

    private var picturesBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.badge.exclamationmark").foregroundStyle(Theme.textTertiary)
            Text("Bilder aus dem Internet sind nicht geladen. Sie würden verraten, dass du die Mail geöffnet hast.")
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Bilder laden") { pictures = true }.controlSize(.small)
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Theme.ink.opacity(0.04))
    }

    private var attachments: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let files = content?.files, !files.isEmpty {
                    ForEach(files) { file in
                        Button { EmailFiles.save(file) } label: { EmailFileChip(info: file.info, symbol: "square.and.arrow.down") }
                            .buttonStyle(.plain)
                            .help("„\(file.name)“ sichern …")
                    }
                    if files.count > 1 {
                        Button("Alle sichern …") { EmailFiles.saveAll(files) }.controlSize(.small)
                    }
                } else {
                    ForEach(Array(message.attachments.enumerated()), id: \.offset) { _, info in EmailFileChip(info: info) }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
    }

    private func saveWhole() {
        Task {
            guard let raw = await app.email.mailbox(message.accountID).raw(message.id) else {
                return app.emailStudio.report("Die Datei der Mail fehlt in der Bibliothek.", isError: true)
            }
            EmailFiles.save(EmailFile(name: MIMEComposer.safeFileName(message.subjectOrPlaceholder + ".eml"), type: "message/rfc822", data: raw))
        }
    }

    // MARK: Text

    @ViewBuilder
    private var mailBody: some View {
        if content == nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let html = content?.html, showsHTML {
            EmailHTMLView(html: html, pictures: pictures, onLink: open) { htmlUnavailable = true }
        } else {
            EmailTextView(reading: message.text.isEmpty ? "(Diese Mail hat keinen Text.)" : message.text, onLink: open)
        }
    }
}

/// First letters on a colour that stays the same for an address.
struct EmailAvatar: View {
    let address: EmailAddress?
    var size: CGFloat = 28

    var body: some View {
        let color = Self.color(address?.address ?? "")
        ZStack {
            Circle().fill(color.opacity(0.2))
            Text(initials).font(.system(size: size * 0.38, weight: .semibold)).foregroundStyle(color)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var initials: String {
        guard let address else { return "?" }
        let words = address.name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard let first = words.first?.first else { return address.address.first.map { String($0).uppercased() } ?? "?" }
        return (String(first) + (words.count > 1 ? String(words.last!.first!) : "")).uppercased()
    }

    /// Swift's own hash changes with every start.
    private static func color(_ address: String) -> Color {
        let sum = address.lowercased().unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return Color(hue: Double(sum % 360) / 360, saturation: 0.55, brightness: 0.75)
    }
}

struct EmailFileChip: View {
    let info: EmailAttachmentInfo
    var symbol = "paperclip"

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Theme.accent)
            Text(info.name).lineLimit(1).truncationMode(.middle).foregroundStyle(Theme.textPrimary)
            Text(ByteCountFormatter.string(fromByteCount: Int64(info.size), countStyle: .file)).foregroundStyle(Theme.textTertiary)
        }
        .font(.system(size: 11.5))
        .frame(maxWidth: 260)
        .fixedSize()
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.ink.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.border))
        .contentShape(Rectangle())
    }
}

/// Files out of a mail go where the person says, and macOS knows they came from outside: it checks programs among them
/// before they open. Nothing is opened from here.
@MainActor
enum EmailFiles {
    static func save(_ file: EmailFile) {
        let panel = NSSavePanel()
        panel.title = "Anhang sichern"
        panel.nameFieldStringValue = file.name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        attempt { try write(file, to: url) }
    }

    static func saveAll(_ files: [EmailFile]) {
        let panel = NSOpenPanel()
        panel.title = "Alle Anhänge sichern"
        panel.prompt = "Hier sichern"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        attempt {
            for file in files { try write(file, to: freeURL(for: file.name, in: folder)) }
        }
    }

    /// A name that isn't taken yet: several files at once never replace anything.
    nonisolated static func freeURL(for name: String, in folder: URL) -> URL {
        let safe = MIMEComposer.safeFileName(name)
        let base = (safe as NSString).deletingPathExtension, type = (safe as NSString).pathExtension
        var url = folder.appendingPathComponent(safe)
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(number)" + (type.isEmpty ? "" : ".\(type)"))
            number += 1
        }
        return url
    }

    nonisolated static func write(_ file: EmailFile, to url: URL) throws {
        try file.data.write(to: url, options: .atomic)
        var target = url
        var values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeEmailAttachment as String,
                                       kLSQuarantineAgentNameKey as String: "LLM Designer"]
        try target.setResourceValues(values)
    }

    private static func attempt(_ body: () throws -> Void) {
        do { try body() } catch { NSAlert(error: error).runModal() }
    }
}
