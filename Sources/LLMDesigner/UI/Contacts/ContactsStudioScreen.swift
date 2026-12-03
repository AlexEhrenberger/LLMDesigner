import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What the address book shows: the chosen contact, the filter, and a contact being edited.
@MainActor
@Observable
final class ContactsStudioModel {
    var selection: UUID?
    var query = ""
    var favoritesOnly = false
    var label: String?
    /// The contact in the editor; for a new one `isNewDraft` is set.
    var draft: Contact?
    var isNewDraft = false
    var message: String?
    var messageIsError = false

    func edit(_ contact: Contact, isNew: Bool = false) {
        draft = contact
        isNewDraft = isNew
        selection = contact.id
    }

    func filtered(_ contacts: [Contact]) -> [Contact] {
        contacts.filter { contact in
            (!favoritesOnly || contact.isFavorite) && (label.map { contact.labels.contains($0) } ?? true) && contact.matches(query)
        }
    }
}

/// The address book studio: the open address book's contacts on the left, the chosen one on the right, and coming
/// birthdays while none is chosen.
struct ContactsStudioScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    @State private var model = ContactsStudioModel()
    @State private var width: CGFloat = 1000

    var body: some View {
        let book = app.currentAddressBook
        VStack(spacing: 0) {
            StudioTopBar(symbol: book?.symbol ?? StudioApplication.contacts.symbol, title: book?.displayName ?? "Adressbuch", detail: detail(book),
                         close: { app.closeContactsStudio() }) {
                EmptyView()
            } trailing: {
                if let book {
                    IconButton(systemName: "square.and.arrow.down", help: "Kontakte aus einer vCard-Datei (.vcf) importieren …", size: 13, frameSize: Theme.titleBarControlSize) {
                        ContactsFiles.importFiles(into: book.id, app: app, undo: undoManager) { report($0, $1) }
                    }
                    IconButton(systemName: "square.and.arrow.up", help: "„\(book.displayName)“ als vCard-Datei exportieren …", size: 13, frameSize: Theme.titleBarControlSize) {
                        ContactsFiles.export(book.id, contacts: nil, app: app) { report($0, $1) }
                    }
                    IconButton(systemName: "plus", help: "Neuer Kontakt", size: 13, frameSize: Theme.titleBarControlSize) {
                        model.edit(Contact(), isNew: true)
                    }
                }
                PowerButton()
            }
            if let book {
                if let message = model.message {
                    CalendarMessageBar(text: message, isError: model.messageIsError) { model.message = nil }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
                HStack(alignment: .top, spacing: 12) {
                    ContactsListPane(model: model, book: book)
                        .frame(width: width < 700 ? 220 : 280)
                    ContactsDetailPane(model: model, book: book)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            } else {
                StudioEmptyState(symbol: StudioApplication.contacts.symbol, title: "Kein Adressbuch",
                                 text: "Lege ein Adressbuch an, etwa „Privat“ oder „Arbeit“. Jedes erscheint als Collection in der Seitenleiste; Kontakte aus anderen Programmen kommen über eine vCard-Datei (.vcf) herein.",
                                 actionTitle: "Adressbuch anlegen") {
                    app.newAddressBook()
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Theme.canvas)
        .onAppear { take(app.contactsStudioCommand) }
        .onChange(of: app.contactsStudioCommand) { _, command in take(command) }
    }

    private func detail(_ book: AddressBook?) -> String {
        guard let book else { return "" }
        let count = book.contacts.count
        var parts = ["\(count) \(count == 1 ? "Kontakt" : "Kontakte")"]
        let soon = app.upcomingBirthdays(days: 14, book: book.id).count
        if soon > 0 { parts.append("\(soon) \(soon == 1 ? "Geburtstag" : "Geburtstage") in den nächsten 14 Tagen") }
        return parts.joined(separator: " · ")
    }

    private func take(_ command: ContactsStudioCommand?) {
        guard let command else { return }
        if let query = command.query { model.query = query }
        if let id = command.contact {
            model.draft = nil
            model.selection = id
            if command.edit, let contact = app.currentAddressBook?.contact(id) { model.edit(contact) }
        }
        if command.newContact { model.edit(Contact(), isNew: true) }
        app.contactsStudioCommand = nil
    }

    private func report(_ message: String, _ isError: Bool) {
        model.message = message
        model.messageIsError = isError
    }
}

// MARK: - List

private struct ContactsListPane: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: ContactsStudioModel
    let book: AddressBook

    private struct Section: Identifiable {
        var title: String
        var contacts: [Contact]
        var id: String { title }
    }

    var body: some View {
        let contacts = model.filtered(book.sortedContacts)
        let sections = sections(contacts)
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                TextField("Name, Nummer, E-Mail, Ort", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.ink.opacity(0.05)))
            .padding(8)
            HStack(spacing: 6) {
                filterButton("Alle", active: !model.favoritesOnly && model.label == nil) { model.favoritesOnly = false; model.label = nil }
                filterButton("Favoriten", symbol: "star.fill", active: model.favoritesOnly) { model.favoritesOnly.toggle() }
                if !book.allLabels.isEmpty {
                    Menu {
                        Button("Alle Etiketten") { model.label = nil }
                        Divider()
                        ForEach(book.allLabels, id: \.self) { label in
                            Button(label) { model.label = label }
                        }
                    } label: {
                        Text(model.label ?? "Etikett")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
            Divider()
            if contacts.isEmpty {
                Text(book.contacts.isEmpty ? "Noch keine Kontakte. „+“ legt einen an, der Pfeil nach unten liest eine vCard-Datei ein." : "Kein Kontakt passt.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(14)
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(sections) { section in
                                StudioSectionHeader(title: section.title, count: section.contacts.count)
                                ForEach(section.contacts) { contact in
                                    ContactListRow(contact: contact, color: book.color.color, isSelected: model.selection == contact.id) {
                                        guard model.draft == nil || model.draft?.id == contact.id else { return }
                                        model.selection = contact.id
                                    }
                                    .id("\(section.id)|\(contact.id)")
                                }
                            }
                        }
                        .padding(6)
                    }
                    .onAppear {
                        if let id = model.selection, let section = sections.first(where: { $0.contacts.contains { $0.id == id } }) {
                            proxy.scrollTo("\(section.id)|\(id)", anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
    }

    /// Favourites first (when the list isn't already only those), then by first letter.
    private func sections(_ contacts: [Contact]) -> [Section] {
        var result: [Section] = []
        if !model.favoritesOnly, model.query.isEmpty {
            let favorites = contacts.filter(\.isFavorite)
            if !favorites.isEmpty { result.append(Section(title: "Favoriten", contacts: favorites)) }
        }
        var letters: [String: [Contact]] = [:]
        for contact in contacts { letters[contact.indexLetter, default: []].append(contact) }
        result += letters.keys.sorted { lhs, rhs in
            // "#" for names without a letter goes last.
            lhs == "#" ? false : rhs == "#" ? true : lhs < rhs
        }.map { Section(title: $0, contacts: letters[$0] ?? []) }
        return result
    }

    private func filterButton(_ title: String, symbol: String? = nil, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol).font(.system(size: 9)) }
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(active ? Theme.textPrimary : Theme.textTertiary)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(active ? Theme.selection : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct ContactListRow: View {
    let contact: Contact
    let color: Color
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                ContactAvatar(contact: contact, color: color, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(contact.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let line = subtitle, !line.isEmpty {
                        Text(line)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if contact.isFavorite {
                    Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.warning)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? Theme.selection : hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var subtitle: String? {
        if !contact.isCompany, !contact.company.isEmpty { return contact.company }
        return contact.phones.first?.value ?? contact.emails.first?.value
    }
}

struct ContactAvatar: View {
    let contact: Contact
    let color: Color
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.2))
            if contact.isCompany {
                Image(systemName: "building.2")
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(color)
            } else {
                Text(contact.initials)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Detail

private struct ContactsDetailPane: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    @Bindable var model: ContactsStudioModel
    let book: AddressBook

    var body: some View {
        Group {
            if let draft = model.draft {
                ContactEditor(contact: draft, isNew: model.isNewDraft, color: book.color.color) { saved in
                    if let saved {
                        if model.isNewDraft {
                            app.addContact(saved, to: book.id, undo: undoManager)
                        } else {
                            app.updateContact(saved, in: book.id, undo: undoManager)
                        }
                        model.selection = saved.id
                    } else if model.isNewDraft {
                        model.selection = nil
                    }
                    model.draft = nil
                    model.isNewDraft = false
                }
                .id(draft.id)
            } else if let id = model.selection, let contact = book.contact(id) {
                ContactDetail(model: model, book: book, contact: contact)
            } else {
                ContactsOverview(model: model, book: book)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.02)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
    }
}

/// While no contact is chosen: the coming birthdays of this address book.
private struct ContactsOverview: View {
    @Environment(AppModel.self) private var app
    let model: ContactsStudioModel
    let book: AddressBook

    var body: some View {
        let birthdays = app.upcomingBirthdays(days: 60, book: book.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(book.displayName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(book.contacts.count) \(book.contacts.count == 1 ? "Kontakt" : "Kontakte"), \(book.contacts.filter(\.isFavorite).count) Favoriten")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                StudioCard(title: "Geburtstage in den nächsten 60 Tagen", symbol: "gift") {
                    if birthdays.isEmpty {
                        Text("Keine. Geburtstage trägst du beim Bearbeiten eines Kontakts ein; der Kalender zeigt sie auch.")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(birthdays) { entry in
                                Button { model.selection = entry.contact.id } label: {
                                    HStack(spacing: 9) {
                                        ContactAvatar(contact: entry.contact, color: book.color.color, size: 24)
                                        Text(entry.contact.displayName)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(Theme.textPrimary)
                                        if let age = entry.age, age > 0 {
                                            Text("wird \(age)")
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(Theme.textSecondary)
                                        }
                                        Spacer(minLength: 0)
                                        Text(ContactDetail.distance(to: entry.day))
                                            .font(.system(size: 11.5).monospacedDigit())
                                            .foregroundStyle(entry.day == .today ? Theme.accent : Theme.textTertiary)
                                    }
                                    .padding(.vertical, 3)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(24)
        }
    }
}

/// A contact to read: every number, address and date, each to copy with a click.
private struct ContactDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    let model: ContactsStudioModel
    let book: AddressBook
    let contact: Contact

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 14) {
                    ContactAvatar(contact: contact, color: book.color.color, size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(contact.displayName)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                        if !contact.role.isEmpty {
                            Text(contact.role)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if !contact.labels.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(contact.labels, id: \.self) { label in
                                    Text(label)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(Theme.textSecondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Theme.ink.opacity(0.06)))
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    IconButton(systemName: contact.isFavorite ? "star.fill" : "star", help: contact.isFavorite ? "Kein Favorit mehr" : "Als Favorit markieren", size: 13, frameSize: 28) {
                        var changed = contact
                        changed.isFavorite.toggle()
                        app.updateContact(changed, in: book.id, undo: undoManager)
                    }
                    Button("Bearbeiten") { model.edit(contact) }
                        .controlSize(.small)
                    moreMenu
                }
                if contact.source == .vcard {
                    Text("Aus einer vCard-Datei übernommen.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                }
                if !contact.phones.isEmpty {
                    StudioCard(title: "Telefon", symbol: "phone") {
                        ForEach(contact.phones) { phone in ContactValueRow(label: phone.label, value: phone.value) }
                    }
                }
                if !contact.emails.isEmpty {
                    StudioCard(title: "E-Mail", symbol: "envelope") {
                        ForEach(contact.emails) { email in
                            ContactValueRow(label: email.label, value: email.value, link: URL(string: "mailto:\(email.value)"))
                        }
                    }
                }
                if !contact.addresses.isEmpty {
                    StudioCard(title: contact.addresses.count == 1 ? "Adresse" : "Adressen", symbol: "house") {
                        ForEach(contact.addresses) { address in
                            ContactValueRow(label: address.label, value: address.lines.joined(separator: "\n"))
                        }
                    }
                }
                if contact.birthday != nil || !contact.website.isEmpty {
                    StudioCard(title: "Weiteres", symbol: "info.circle") {
                        if let birthday = contact.birthday {
                            let next = birthday.next(from: .today)
                            let age = birthday.age(on: next)
                            ContactValueRow(label: "Geburtstag", value: birthday.german,
                                            note: "\(Self.distance(to: next))" + (age.map { $0 > 0 ? " · wird \($0)" : "" } ?? ""))
                        }
                        if !contact.website.isEmpty {
                            ContactValueRow(label: "Webseite", value: contact.website, link: URL(string: contact.website.contains("://") ? contact.website : "https://\(contact.website)"))
                        }
                    }
                }
                if !contact.notes.isEmpty {
                    StudioCard(title: "Notiz", symbol: "note.text") {
                        Text(contact.notes)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(24)
        }
    }

    private var moreMenu: some View {
        IconMenu(systemName: "ellipsis.circle", help: "Weitere Aktionen", size: 13, frameSize: 28) {
            Button("Als vCard exportieren …", systemImage: "square.and.arrow.up") {
                ContactsFiles.export(book.id, contacts: [contact.id], app: app) { message, isError in
                    model.message = message
                    model.messageIsError = isError
                }
            }
            let others = app.addressBookList.filter { $0.id != book.id }
            if !others.isEmpty {
                Menu("In anderes Adressbuch verschieben") {
                    ForEach(others) { other in
                        Button(other.displayName) {
                            app.updateContact(contact, in: book.id, moveTo: other.id, undo: undoManager)
                            model.selection = nil
                        }
                    }
                }
            }
            Divider()
            Button("Kontakt löschen", systemImage: "trash", role: .destructive) {
                app.deleteContact(contact.id, in: book.id, undo: undoManager)
                model.selection = nil
            }
        }
    }

    /// "heute", "morgen", "in 12 Tagen".
    static func distance(to day: CalendarDay) -> String {
        let days = CalendarDay.today.days(to: day)
        switch days {
        case 0: return "heute"
        case 1: return "morgen"
        case 2...: return "in \(days) Tagen · \(day.short)"
        default: return day.german
        }
    }
}

private struct ContactValueRow: View {
    let label: String
    let value: String
    var link: URL?
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label.isEmpty ? "–" : label)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 90, alignment: .trailing)
            VStack(alignment: .leading, spacing: 1) {
                if let link {
                    Link(value, destination: link)
                        .font(.system(size: 13))
                } else {
                    Text(value)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                }
                if let note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer(minLength: 0)
            CopyButton(help: "\(label.isEmpty ? "Wert" : label) kopieren", size: 11, frameSize: 24) { value }
        }
    }
}

// MARK: - Files

/// The open and save panels for `.vcf` files.
@MainActor
enum ContactsFiles {
    static var contentTypes: [UTType] {
        [UTType(filenameExtension: "vcf"), .vCard].compactMap { $0 }
    }

    static func importFiles(into id: UUID?, app: AppModel, undo: UndoManager?, report: @escaping (String, Bool) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Kontakte importieren"
        panel.message = "Wähle eine oder mehrere vCard-Dateien (.vcf), etwa aus Apple Kontakte, Google oder Outlook. Kontakte, die es schon gibt, werden ergänzt statt verdoppelt."
        panel.allowedContentTypes = contentTypes
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var messages: [String] = []
        for url in panel.urls {
            do {
                let summary = try app.importContactsFile(Data(contentsOf: url), into: id, undo: undo)
                messages.append("\(url.lastPathComponent): \(summary.message)")
            } catch {
                report("\(url.lastPathComponent): \(error.localizedDescription)", true)
                return
            }
        }
        report(messages.joined(separator: "\n"), false)
    }

    static func export(_ id: UUID, contacts: Set<UUID>?, app: AppModel, report: @escaping (String, Bool) -> Void) {
        guard let file = app.exportContactsFile(id, contacts: contacts), file.count > 0 else {
            report("Im Adressbuch ist noch kein Kontakt.", true)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Kontakte exportieren"
        panel.nameFieldStringValue = file.fileName + ".vcf"
        panel.allowedContentTypes = contentTypes
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(file.text.utf8).write(to: url, options: .atomic)
            report("\(file.count) \(file.count == 1 ? "Kontakt" : "Kontakte") gesichert als \(url.lastPathComponent).", false)
        } catch {
            report("Die Datei ließ sich nicht schreiben: \(error.localizedDescription)", true)
        }
    }
}
