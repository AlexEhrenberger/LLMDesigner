import SwiftUI

/// The inbox in small: the open mails of all accounts, found by sender, subject or text; opened, a mail's text drags
/// into a document or the chat. Answering happens in the inbox itself.
struct PowerEmail: View {
    @Environment(AppModel.self) private var app
    /// More than this nobody scrolls through beside a document; the search finds the rest.
    private static let limit = 150

    var body: some View {
        let query = app.power.query
        if let id = app.power.emailID, let message = app.email.message(id), query.isEmpty {
            mail(message)
        } else {
            list(query)
        }
    }

    private func list(_ query: String) -> some View {
        let found = app.email.allMessages().filter { query.isEmpty ? EmailFolder.inbox.contains($0) : $0.direction != .draft && $0.matches(query) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(found.prefix(Self.limit)) { message in
                    PowerListRow(title: message.subjectOrPlaceholder, subtitle: "\(person(message)) · \(EmailListRow.when(message.date))",
                                 symbol: message.isRead ? "envelope.open" : "envelope.badge", isCurrent: !message.isRead) {
                        app.power.emailID = message.id
                        app.power.query = ""
                    }
                }
                if found.isEmpty {
                    PowerEmpty(text: !query.isEmpty ? "Keine Mail passt zur Suche." : app.email.accountList.isEmpty ? "Noch kein Konto. Verbinde im Postfach Gmail, Apple Mail oder Exchange." : "Der Eingang ist leer.")
                }
                Button { app.openEmailStudio() } label: {
                    Label("Postfach", systemImage: "arrow.up.forward.app").font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .padding(10)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
    }

    private func mail(_ message: EmailMessage) -> some View {
        VStack(spacing: 0) {
            PowerItemBar(title: message.subjectOrPlaceholder, symbol: StudioApplication.email.symbol, openHelp: "Im Postfach öffnen") {
                app.power.closeItem()
            } onOpen: {
                app.openEmailStudio(mail: message.id)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.from?.display ?? "Unbekannt").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.textPrimary).lineLimit(2)
                HStack {
                    Text(message.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Theme.textTertiary)
                    Spacer(minLength: 0)
                    Label("Text ziehen", systemImage: "hand.draw")
                        .foregroundStyle(Theme.accent)
                        .powerDrag(markdown: message.text, plain: message.text)
                        .help("Zieht den Text der Mail in ein Dokument oder den Chat")
                }
                .font(.system(size: 11))
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
            Divider()
            EmailTextView(reading: message.text.isEmpty ? "(Diese Mail hat keinen Text.)" : message.text) { _ in
                // Links are followed in the inbox, which shows where they lead.
                app.openEmailStudio(mail: message.id)
            }
        }
        .onAppear { if !message.isRead { app.email.change(message) { $0.isRead = true } } }
    }

    private func person(_ message: EmailMessage) -> String {
        let address = message.direction == .incoming ? message.from : message.to.first
        return address.map { $0.name.isEmpty ? $0.address : $0.name } ?? "Unbekannt"
    }
}
