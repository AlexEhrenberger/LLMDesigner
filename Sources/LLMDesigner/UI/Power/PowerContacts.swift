import SwiftUI

/// The address books in small: every contact, found by name, number, address or place; opened, each number and
/// address drags into a document or the chat as text.
struct PowerContacts: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let query = app.power.query
        if let id = app.power.contactID, let found = app.findContact(id), query.isEmpty {
            PowerContactView(contact: found.contact, book: found.book)
        } else {
            PowerContactList(query: query)
        }
    }
}

private struct PowerContactList: View {
    @Environment(AppModel.self) private var app
    let query: String

    var body: some View {
        let _ = app.addressBooks.loadIfNeeded()
        let books = app.addressBookList
        let birthdays = query.isEmpty ? app.upcomingBirthdays(days: 14) : []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                if !birthdays.isEmpty {
                    StudioSectionHeader(title: "Geburtstage bald", symbol: "gift", count: birthdays.count)
                    ForEach(birthdays) { entry in
                        let when = entry.day == .today ? "heute" : entry.day == CalendarDay.today.adding(days: 1) ? "morgen" : "\(entry.day.shortWeekdayName), \(entry.day.short)"
                        PowerListRow(title: entry.contact.displayName, subtitle: when + (entry.age.map { $0 > 0 ? " · wird \($0)" : "" } ?? ""), symbol: "gift") {
                            app.power.contactID = entry.contact.id
                        }
                    }
                }
                ForEach(books) { book in
                    let contacts = book.sortedContacts.filter { $0.matches(query) }
                    if !contacts.isEmpty {
                        StudioSectionHeader(title: book.displayName, symbol: book.symbol, count: contacts.count)
                        ForEach(contacts) { contact in
                            PowerListRow(title: contact.displayName, subtitle: subtitle(contact), symbol: contact.isCompany ? "building.2" : contact.isFavorite ? "star.fill" : "person") {
                                app.power.contactID = contact.id
                            }
                            .powerDrag(markdown: PowerContactView.card(contact), plain: PowerContactView.card(contact))
                        }
                    }
                }
                if !books.contains(where: { book in book.contacts.contains { $0.matches(query) } }) {
                    PowerEmpty(text: query.isEmpty ? "Noch keine Kontakte. Lege im Adressbuch welche an oder importiere eine vCard-Datei." : "Kein Kontakt passt zur Suche.")
                }
                Button {
                    app.openContactsStudio()
                } label: {
                    Label("Adressbuch", systemImage: "arrow.up.forward.app").font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .padding(10)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
    }

    private func subtitle(_ contact: Contact) -> String {
        [contact.isCompany ? "" : contact.company, contact.phones.first?.value ?? contact.emails.first?.value ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

private struct PowerContactView: View {
    @Environment(AppModel.self) private var app
    let contact: Contact
    let book: AddressBook

    var body: some View {
        VStack(spacing: 0) {
            PowerItemBar(title: contact.displayName, symbol: book.symbol, openHelp: "Im Adressbuch öffnen") {
                app.power.closeItem()
            } onOpen: {
                app.openContactsStudio(ContactsStudioCommand(contact: contact.id), book: book.id)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 10) {
                        ContactAvatar(contact: contact, color: book.color.color, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(contact.displayName).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                            if !contact.role.isEmpty {
                                Text(contact.role).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 6)
                    .powerDrag(markdown: Self.card(contact), plain: Self.card(contact))
                    ForEach(contact.phones) { phone in item(phone.label, phone.value, symbol: "phone") }
                    ForEach(contact.emails) { email in item(email.label, email.value, symbol: "envelope") }
                    ForEach(contact.addresses) { address in item(address.label, address.lines.joined(separator: "\n"), symbol: "house") }
                    if let birthday = contact.birthday {
                        item("Geburtstag", birthday.german, symbol: "gift")
                    }
                    if !contact.website.isEmpty { item("Webseite", contact.website, symbol: "globe") }
                    if !contact.notes.isEmpty { item("Notiz", contact.notes, symbol: "note.text") }
                    Text("Jede Zeile lässt sich als Text ins Dokument oder in den Chat ziehen.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(8)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
        }
    }

    private func item(_ label: String, _ value: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 16)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(label.isEmpty ? " " : label)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                Text(value)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
            CopyButton(help: "Kopieren", size: 11, frameSize: 22) { value }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .powerDrag(markdown: value, plain: value)
    }

    /// Name, numbers, addresses and e-mail as lines of text, for a letter head or a message.
    static func card(_ contact: Contact) -> String {
        var lines = [contact.displayName]
        if !contact.role.isEmpty { lines.append(contact.role) }
        lines += contact.addresses.flatMap(\.lines)
        lines += contact.phones.map { "\($0.label.isEmpty ? "Telefon" : $0.label): \($0.value)" }
        lines += contact.emails.map(\.value)
        return lines.joined(separator: "\n")
    }
}
