import Foundation

/// What an action or another studio (the calendar's birthdays) wants the address book to show.
struct ContactsStudioCommand: Equatable {
    var contact: UUID?
    var query: String?
    /// Opens the contact in its editor.
    var edit = false
    /// Starts a new contact in the editor.
    var newContact = false
}

enum ContactsSettings {
    static let openKey = "addressBookOpen"
}

/// What a `.vcf` import did.
struct ContactsImportSummary: Sendable {
    var bookID: UUID
    var added = 0
    var updated = 0
    var unchanged = 0

    var message: String {
        var parts = ["\(added) \(added == 1 ? "Kontakt" : "Kontakte") übernommen"]
        if updated > 0 { parts.append("\(updated) aktualisiert") }
        if unchanged > 0 { parts.append("\(unchanged) schon vorhanden") }
        return parts.joined(separator: " · ")
    }
}

/// A coming birthday, for the address book's list and the actions.
struct ContactBirthdayEntry: Identifiable, Hashable, Sendable {
    var contact: Contact
    var bookID: UUID
    var day: CalendarDay
    var age: Int?

    var id: String { "\(contact.id.uuidString)|\(day.iso)" }
}

extension AppModel {
    // MARK: Address books

    /// In the order they were made: the first address book stays at the top of the sidebar.
    var addressBookList: [AddressBook] {
        addressBooks.records.sorted { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id.uuidString < $1.id.uuidString }
    }

    func addressBook(_ id: UUID) -> AddressBook? {
        addressBooks.record(id)
    }

    /// The address book new contacts and actions without one go to: the one open last, else the first.
    var currentAddressBook: AddressBook? {
        if let id = openAddressBookID, let book = addressBooks.record(id) { return book }
        return addressBookList.first
    }

    /// Opens the address book studio; without any address book it starts one.
    func openContactsStudio(_ command: ContactsStudioCommand? = nil, book: UUID? = nil) {
        closeDocument()
        showChats()
        addressBooks.loadIfNeeded()
        if let book, addressBooks.record(book) != nil {
            openAddressBookID = book
        } else if let current = currentAddressBook {
            openAddressBookID = current.id
        } else {
            openAddressBookID = newAddressBook(open: false).id
        }
        if let command { contactsStudioCommand = command }
        contactsStudioOpen = true
    }

    func closeContactsStudio() {
        addressBooks.saveAll()
        contactsStudioOpen = false
    }

    func selectAddressBook(fromSidebar id: UUID) {
        guard !(contactsStudioOpen && openAddressBookID == id) else { return }
        openContactsStudio(book: id)
    }

    @discardableResult
    func newAddressBook(name: String = AddressBook.defaultName, symbol: String = AddressBook.defaultSymbol, color: FolderColor? = nil, open: Bool = true) -> AddressBook {
        addressBooks.loadIfNeeded()
        let used = Set(addressBooks.records.map(\.color))
        let order: [FolderColor] = [.teal, .orange, .pink, .green, .blue, .purple, .yellow, .red]
        let book = AddressBook(name: uniqueCollectionName(name.isEmpty ? AddressBook.defaultName : name, taken: addressBooks.records.map(\.displayName)),
                               symbol: symbol, color: color ?? order.first { !used.contains($0) } ?? .teal)
        addressBooks.add(book)
        if open { openContactsStudio(book: book.id) }
        return book
    }

    func renameAddressBook(_ id: UUID, to name: String, undo: UndoManager? = nil) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        addressBooks.change(id, "Adressbuch umbenennen", undo: undo) { $0.name = name }
    }

    /// The address book's file goes to the Trash; ⌘Z brings it back.
    func deleteAddressBook(_ id: UUID, undo: UndoManager? = nil) {
        guard addressBooks.record(id) != nil else { return }
        if openAddressBookID == id { openAddressBookID = addressBookList.first { $0.id != id }?.id }
        addressBooks.delete(id, label: "Adressbuch löschen", undo: undo)
    }

    // MARK: Contacts

    @discardableResult
    func addContact(_ contact: Contact, to bookID: UUID, undo: UndoManager? = nil) -> Contact {
        var contact = contact
        contact.normalize()
        contact.createdAt = Date()
        contact.updatedAt = contact.createdAt
        let made = contact
        addressBooks.change(bookID, "Kontakt anlegen", undo: undo) { $0.contacts.append(made) }
        return made
    }

    /// Writes a contact back. With `moveTo` it changes to another address book as well.
    func updateContact(_ contact: Contact, in bookID: UUID, moveTo target: UUID? = nil, undo: UndoManager? = nil) {
        var contact = contact
        contact.normalize()
        guard let old = addressBook(bookID)?.contact(contact.id) else { return }
        guard old != contact || (target != nil && target != bookID) else { return }
        contact.updatedAt = Date()
        let changed = contact
        if let target, target != bookID, addressBooks.record(target) != nil {
            addressBooks.change(bookID, "Kontakt verschieben", undo: undo) { $0.contacts.removeAll { $0.id == changed.id } }
            addressBooks.change(target, "Kontakt verschieben", undo: undo) { $0.contacts.append(changed) }
        } else {
            addressBooks.change(bookID, "Kontakt ändern", undo: undo) { book in
                if let index = book.contacts.firstIndex(where: { $0.id == changed.id }) { book.contacts[index] = changed }
            }
        }
    }

    func deleteContact(_ id: UUID, in bookID: UUID, undo: UndoManager? = nil) {
        addressBooks.change(bookID, "Kontakt löschen", undo: undo) { $0.contacts.removeAll { $0.id == id } }
    }

    /// Finds a contact in any address book.
    func findContact(_ id: UUID) -> (book: AddressBook, contact: Contact)? {
        for book in addressBookList {
            if let contact = book.contact(id) { return (book, contact) }
        }
        return nil
    }

    /// Birthdays from `day` on, for `days` days, in all address books (or one).
    func upcomingBirthdays(from day: CalendarDay = .today, days: Int = 30, book: UUID? = nil) -> [ContactBirthdayEntry] {
        addressBooks.loadIfNeeded()
        let last = day.adding(days: max(0, days))
        var result: [ContactBirthdayEntry] = []
        for addressBook in addressBookList where book == nil || addressBook.id == book {
            for contact in addressBook.contacts {
                guard let birthday = contact.birthday else { continue }
                let next = birthday.next(from: day)
                guard next <= last else { continue }
                result.append(ContactBirthdayEntry(contact: contact, bookID: addressBook.id, day: next, age: birthday.age(on: next)))
            }
        }
        return result.sorted { $0.day != $1.day ? $0.day < $1.day : $0.contact.sortKey < $1.contact.sortKey }
    }

    // MARK: Import and export

    /// Reads a `.vcf` file into an address book (the open one, or a new one). A card with a UID already there, or the
    /// same name with a shared address or number, updates that contact instead of doubling it.
    @discardableResult
    func importContactsFile(_ data: Data, into bookID: UUID? = nil, undo: UndoManager? = nil) throws -> ContactsImportSummary {
        guard let text = ContentLines.text(data) else { throw VCard.Problem.noCards }
        let parsed = try VCard.parse(text)
        addressBooks.loadIfNeeded()
        let target = bookID.flatMap { addressBooks.record($0)?.id } ?? currentAddressBook?.id ?? newAddressBook(open: false).id
        var summary = ContactsImportSummary(bookID: target)
        addressBooks.change(target, "Kontakte importieren", undo: undo) { book in
            for incoming in parsed {
                guard let index = book.contacts.firstIndex(where: { Self.isSameContact($0, incoming) }) else {
                    var contact = incoming
                    contact.createdAt = Date()
                    contact.updatedAt = contact.createdAt
                    book.contacts.append(contact)
                    summary.added += 1
                    continue
                }
                let existing = book.contacts[index]
                var contact = incoming
                contact.id = existing.id
                contact.isFavorite = existing.isFavorite
                var seen = Set<String>()
                contact.labels = (existing.labels + incoming.labels).filter { seen.insert($0.lowercased()).inserted }
                contact.createdAt = existing.createdAt
                contact.updatedAt = existing.updatedAt
                // What the person typed stays theirs unless the card brings something.
                if contact.notes.isEmpty { contact.notes = existing.notes }
                if contact.birthday == nil { contact.birthday = existing.birthday }
                contact.source = existing.source
                contact.uid = contact.uid ?? existing.uid
                if contact == existing {
                    summary.unchanged += 1
                } else {
                    contact.updatedAt = Date()
                    book.contacts[index] = contact
                    summary.updated += 1
                }
            }
        }
        return summary
    }

    nonisolated static func isSameContact(_ existing: Contact, _ incoming: Contact) -> Bool {
        if let uid = incoming.uid, let other = existing.uid { return uid == other }
        guard existing.displayName.lowercased() == incoming.displayName.lowercased() else { return false }
        let mine = Set((existing.emails + existing.phones).map { $0.value.lowercased().filter { !$0.isWhitespace } })
        let theirs = Set((incoming.emails + incoming.phones).map { $0.value.lowercased().filter { !$0.isWhitespace } })
        return mine.isEmpty || theirs.isEmpty || !mine.isDisjoint(with: theirs)
    }

    /// An address book, or some of its contacts, as a `.vcf` file and a file name for it.
    func exportContactsFile(_ bookID: UUID, contacts ids: Set<UUID>? = nil) -> (text: String, fileName: String, count: Int)? {
        guard let book = addressBook(bookID) else { return nil }
        let contacts = book.sortedContacts.filter { ids?.contains($0.id) ?? true }
        let name = contacts.count == 1 ? contacts[0].displayName : book.displayName
        return (VCard.write(contacts), name, contacts.count)
    }
}
