import Foundation
import LLMDProtocol

// The address book's actions. A contact is other people's private data: names, numbers, addresses, birthdays. Every
// action that shows one reads sensitive data (B), so MCP refuses them. Contacts from an imported vCard were written by
// someone else; reading an address book that has some counts as foreign too (A).

extension ActionRegistry {
    func registerContactsActions() {
        register(ContactsBooksListAction.self)
        register(ContactsBooksCreateAction.self)
        register(ContactsBooksUpdateAction.self)
        register(ContactsBooksDeleteAction.self)
        register(ContactsListAction.self)
        register(ContactsReadAction.self)
        register(ContactsAddAction.self)
        register(ContactsUpdateAction.self)
        register(ContactsDeleteAction.self)
        register(ContactsBirthdaysAction.self)
        register(ContactsImportAction.self)
        register(ContactsExportAction.self)
        register(ContactsStudioOpenAction.self)
    }
}

let addressBookProperty: JSONSchema = .string("Adressbuch (ID oder Name); ohne Angabe das zuletzt geöffnete")
let contactProperty: JSONSchema = .string("Kontakt (ID aus contacts.contact.list oder eindeutiger Name)")
let contactFieldProperties: [String: JSONSchema] = [
    "name": .string("Ganzer Name; der letzte Teil wird der Nachname"),
    "firstName": .string("Vorname"),
    "lastName": .string("Nachname"),
    "company": .string("Firma"),
    "jobTitle": .string("Position"),
    "emails": .array(of: .string(), "E-Mail-Adressen, je „privat: mara@example.org“ oder nur die Adresse (ersetzt die bisherigen)"),
    "phones": .array(of: .string(), "Telefonnummern, je „mobil: 0170 1234567“ oder nur die Nummer (ersetzt die bisherigen)"),
    "addEmails": .array(of: .string(), "E-Mail-Adressen hinzufügen"),
    "addPhones": .array(of: .string(), "Telefonnummern hinzufügen"),
    "address": .string("Anschrift in einer Zeile: „Musterweg 1, 12345 Neustadt, Deutschland“ (ersetzt die erste)"),
    "street": .string("Straße und Hausnummer"),
    "postalCode": .string("Postleitzahl"),
    "city": .string("Ort"),
    "country": .string("Land"),
    "addressLabel": .string("Art der Anschrift: privat, geschäftlich, andere"),
    "birthday": .string("Geburtstag: 1990-05-17, 17.05.1990 oder ohne Jahr 17.05."),
    "website": .string("Webseite"),
    "notes": .string("Notiz"),
    "labels": .array(of: .string(), "Gruppen wie Familie oder Arbeit (ersetzt die bisherigen)"),
    "favorite": .boolean("Als Favorit oben in der Liste"),
]

extension AppModel {
    /// An address book by id or name; without one the address book open last.
    func actionAddressBook(_ reference: String?) throws -> AddressBook {
        addressBooks.loadIfNeeded()
        guard let reference = reference?.trimmingCharacters(in: .whitespacesAndNewlines), !reference.isEmpty else {
            guard let current = currentAddressBook else { throw RPCError.notFound("Es gibt noch kein Adressbuch. Lege eines mit contacts.books.create an.") }
            return current
        }
        let list = addressBookList
        if let id = UUID(uuidString: reference) {
            guard let book = addressBooks.record(id) else { throw RPCError.notFound("Adressbuch \(reference) gibt es nicht.") }
            return book
        }
        let found = list.filter { $0.displayName.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        if found.count == 1 { return found[0] }
        let partial = list.filter { $0.displayName.localizedCaseInsensitiveContains(reference) }
        if found.isEmpty, partial.count == 1 { return partial[0] }
        if found.count + partial.count > 1 {
            throw RPCError.ambiguous("„\(reference)“ passt auf mehrere Adressbücher; bitte die ID angeben.", candidates: (found.isEmpty ? partial : found).map(\.id.uuidString))
        }
        throw RPCError.notFound("Kein Adressbuch heißt „\(reference)“.")
    }

    /// A contact by id or name, in the named address book or in all of them.
    func actionContact(_ reference: String, book: String?) throws -> (book: AddressBook, contact: Contact) {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let books = try book.map { [try actionAddressBook($0)] } ?? addressBookList
        if let id = UUID(uuidString: reference) {
            for book in books { if let contact = book.contact(id) { return (book, contact) } }
            throw RPCError.notFound("Kontakt \(reference) gibt es nicht.")
        }
        let all = books.flatMap { book in book.contacts.map { (book: book, contact: $0) } }
        let found = all.filter { $0.contact.displayName.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        if found.count == 1 { return found[0] }
        let partial = all.filter { $0.contact.matches(reference) }
        if found.isEmpty, partial.count == 1 { return partial[0] }
        if found.count + partial.count > 1 {
            throw RPCError.ambiguous("Mehrere Kontakte passen zu „\(reference)“. Bitte die ID aus contacts.contact.list verwenden.",
                                     candidates: (found.isEmpty ? partial : found).prefix(20).map(\.contact.id.uuidString))
        }
        throw RPCError.notFound("Kein Kontakt heißt „\(reference)“.")
    }
}

/// The fields `contacts.contact.add` and `contacts.contact.update` share.
struct ContactFields: Decodable, Sendable {
    var name: String?
    var firstName: String?
    var lastName: String?
    var company: String?
    var jobTitle: String?
    var emails: [String]?
    var phones: [String]?
    var addEmails: [String]?
    var addPhones: [String]?
    var address: String?
    var street: String?
    var postalCode: String?
    var city: String?
    var country: String?
    var addressLabel: String?
    var birthday: String?
    var website: String?
    var notes: String?
    var labels: [String]?
    var favorite: Bool?

    func apply(to contact: inout Contact) throws {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let words = name.split(separator: " ").map(String.init)
            contact.firstName = words.count > 1 ? words.dropLast().joined(separator: " ") : name
            contact.lastName = words.count > 1 ? words.last ?? "" : ""
        }
        if let firstName { contact.firstName = firstName }
        if let lastName { contact.lastName = lastName }
        if let company { contact.company = company }
        if let jobTitle { contact.jobTitle = jobTitle }
        if let emails { contact.emails = emails.map { ContactValue(line: $0, defaultLabel: "privat") } }
        if let phones { contact.phones = phones.map { ContactValue(line: $0, defaultLabel: "mobil") } }
        contact.emails += (addEmails ?? []).map { ContactValue(line: $0, defaultLabel: "privat") }
        contact.phones += (addPhones ?? []).map { ContactValue(line: $0, defaultLabel: "mobil") }
        for email in contact.emails where !email.value.contains("@") {
            throw RPCError.invalidParams("„\(email.value)“ ist keine E-Mail-Adresse.")
        }
        if address != nil || street != nil || postalCode != nil || city != nil || country != nil || addressLabel != nil {
            var place = contact.addresses.first ?? ContactAddress()
            if let address { place = Self.address(address, label: place.label) }
            if let street { place.street = street }
            if let postalCode { place.postalCode = postalCode }
            if let city { place.city = city }
            if let country { place.country = country }
            if let addressLabel { place.label = addressLabel }
            if contact.addresses.isEmpty { contact.addresses = [place] } else { contact.addresses[0] = place }
        }
        if let birthday {
            if birthday.trimmingCharacters(in: .whitespaces).isEmpty {
                contact.birthday = nil
            } else {
                guard let day = ContactBirthday(birthday) else {
                    throw RPCError.invalidParams("„\(birthday)“ ist kein Geburtstag. Erwartet: 1990-05-17, 17.05.1990 oder 17.05.")
                }
                contact.birthday = day
            }
        }
        if let website { contact.website = website }
        if let notes { contact.notes = notes }
        if let labels { contact.labels = labels }
        if let favorite { contact.isFavorite = favorite }
        contact.normalize()
    }

    /// "Musterweg 1, 12345 Neustadt, Deutschland": the part with the postal code is the place, what comes before
    /// it the street, what comes after it the country.
    static func address(_ line: String, label: String) -> ContactAddress {
        var place = ContactAddress(label: label)
        let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let index = parts.firstIndex(where: { $0.range(of: #"^\d{4,5}\s"#, options: .regularExpression) != nil }) {
            let words = parts[index].split(separator: " ", maxSplits: 1).map(String.init)
            place.postalCode = words[0]
            place.city = words.count > 1 ? words[1] : ""
            place.street = parts[..<index].joined(separator: ", ")
            place.country = parts[(index + 1)...].joined(separator: ", ")
        } else if parts.count >= 2 {
            place.street = parts[0]
            place.city = parts[1]
            place.country = parts.dropFirst(2).joined(separator: ", ")
        } else {
            place.street = line.trimmingCharacters(in: .whitespaces)
        }
        return place
    }
}

// MARK: - Output

struct AddressBookSummaryOutput: Encodable, Sendable {
    var id: String
    var name: String
    var symbol: String
    var color: String
    var contacts: Int
    var open: Bool
}

struct ContactSummaryOutput: Encodable, Sendable {
    var id: String
    var name: String
    var book: String
    var company: String?
    var email: String?
    var phone: String?
    var labels: [String]?
    var favorite: Bool?

    init(_ contact: Contact, in book: AddressBook) {
        id = contact.id.uuidString
        name = contact.displayName
        self.book = book.displayName
        company = contact.role.isEmpty ? nil : contact.role
        email = contact.emails.first?.value
        phone = contact.phones.first?.value
        labels = contact.labels.isEmpty ? nil : contact.labels
        favorite = contact.isFavorite ? true : nil
    }
}

struct ContactOutput: Encodable, Sendable {
    var id: String
    var book: String
    var bookID: String
    var name: String
    var firstName: String?
    var lastName: String?
    var company: String?
    var jobTitle: String?
    var emails: [String]
    var phones: [String]
    var addresses: [String]
    var birthday: String?
    var nextBirthday: String?
    var turns: Int?
    var website: String?
    var notes: String?
    var labels: [String]
    var favorite: Bool
    var source: String

    init(_ contact: Contact, in book: AddressBook) {
        id = contact.id.uuidString
        self.book = book.displayName
        bookID = book.id.uuidString
        name = contact.displayName
        firstName = contact.firstName.isEmpty ? nil : contact.firstName
        lastName = contact.lastName.isEmpty ? nil : contact.lastName
        company = contact.company.isEmpty ? nil : contact.company
        jobTitle = contact.jobTitle.isEmpty ? nil : contact.jobTitle
        emails = contact.emails.map(\.line)
        phones = contact.phones.map(\.line)
        addresses = contact.addresses.map { ($0.label.isEmpty ? "" : "\($0.label): ") + $0.oneLine }
        birthday = contact.birthday?.german
        if let birthday = contact.birthday {
            let next = birthday.next(from: .today)
            nextBirthday = next.iso
            turns = birthday.age(on: next)
        }
        website = contact.website.isEmpty ? nil : contact.website
        notes = contact.notes.isEmpty ? nil : contact.notes
        labels = contact.labels
        favorite = contact.isFavorite
        source = contact.source.rawValue
    }
}

// MARK: - Address books

struct ContactsBooksListAction: LLMDAction {
    struct Output: Encodable, Sendable {
        var books: [AddressBookSummaryOutput]
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.books.list", summary: "Listet die Adressbücher mit der Zahl ihrer Kontakte; open ist das, das Actions ohne book nehmen",
        kind: .read, security: .plainRead, output: .freeObject(), example: "llmd contacts books list", groups: ["contacts.core"]
    )
    static func run(_ args: NoArgs, context: ActionContext) async throws -> Output {
        let app = context.app
        app.addressBooks.loadIfNeeded()
        let open = app.currentAddressBook?.id
        return Output(books: app.addressBookList.map {
            AddressBookSummaryOutput(id: $0.id.uuidString, name: $0.displayName, symbol: $0.symbol, color: $0.color.rawValue, contacts: $0.contacts.count, open: $0.id == open)
        })
    }
}

struct ContactsBooksCreateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var name: String
        var color: String?
        var symbol: String?
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.books.create", summary: "Legt ein weiteres Adressbuch an (z. B. Arbeit, Verein); es steht in den Collections der Seitenleiste",
        kind: .write, security: .localWrite,
        input: .object(["name": .string("Name, z. B. Arbeit"), "color": ProjectArgs.colorSchema, "symbol": .choice(AddressBook.symbols, "Symbol in der Seitenleiste")],
                       required: ["name"]),
        output: .freeObject(), example: "llmd contacts books create --name Verein", groups: ["contacts.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw RPCError.invalidParams("Der Name fehlt.") }
        if let symbol = args.symbol, !AddressBook.symbols.contains(symbol) { throw RPCError.invalidParams("Unbekanntes Symbol „\(symbol)“.") }
        let color = try ProjectArgs.color(args.color) ?? nil
        let app = context.app
        let made = app.newAddressBook(name: name, symbol: args.symbol ?? AddressBook.defaultSymbol, color: color, open: context.channel == .ui)
        let library = app.addressBooks
        context.undoGroup.add(UndoStep(label: "Adressbuch anlegen", undo: { [weak library] in library?.remove(made.id) }, redo: { [weak library] in library?.restore(made) }))
        return OKOutput(id: made.id.uuidString, message: made.displayName)
    }
}

struct ContactsBooksUpdateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var book: String
        var name: String?
        var color: String?
        var symbol: String?
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.books.update", summary: "Benennt ein Adressbuch um oder ändert Farbe und Symbol",
        kind: .write, security: .localWrite,
        input: .object(["book": addressBookProperty, "name": .string("Neuer Name"), "color": ProjectArgs.colorSchema,
                        "symbol": .choice(AddressBook.symbols, "Symbol")], required: ["book"]),
        output: .freeObject(), example: "llmd contacts books update --book Verein --name Sportverein"
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let book = try app.actionAddressBook(args.book)
        if let symbol = args.symbol, !AddressBook.symbols.contains(symbol) { throw RPCError.invalidParams("Unbekanntes Symbol „\(symbol)“.") }
        let color = try ProjectArgs.color(args.color)
        let name = args.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name, name.isEmpty { throw RPCError.invalidParams("Der Name darf nicht leer sein.") }
        context.recording(app.addressBooks, [book.id], label: "Adressbuch ändern") {
            if let name { app.renameAddressBook(book.id, to: name) }
            app.addressBooks.update(book.id) { book in
                if let color { book.color = color ?? .teal }
                if let symbol = args.symbol { book.symbol = symbol }
            }
        }
        return OKOutput(id: book.id.uuidString, message: app.addressBook(book.id)?.displayName)
    }
}

struct ContactsBooksDeleteAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var book: String
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.books.delete", summary: "Legt ein Adressbuch mit allen Kontakten in den Papierkorb",
        kind: .destructive, security: .destructive,
        input: .object(["book": addressBookProperty], required: ["book"]), output: .freeObject(),
        example: "llmd contacts books delete --book Alt"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let book = try context.app.actionAddressBook(args.book)
        return ActionPreflight(target: book.displayName, detail: "\(book.contacts.count) Kontakte")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let book = try app.actionAddressBook(args.book)
        context.recording(app.addressBooks, [book.id], label: "Adressbuch löschen") { app.deleteAddressBook(book.id) }
        return OKOutput(id: book.id.uuidString, message: book.displayName)
    }
}

// MARK: - Contacts

struct ContactsListAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var book: String?
        var query: String?
        var label: String?
        var favorites: Bool?
        var limit: Int?
    }
    struct Output: Encodable, Sendable {
        var count: Int
        var contacts: [ContactSummaryOutput]
        var truncated: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.contact.list", summary: "Sucht Kontakte nach Name, Firma, E-Mail, Telefon, Ort oder Gruppe, in allen Adressbüchern oder einem (private Daten)",
        kind: .read, security: .sensitiveRead,
        input: .object(["book": .string("Nur dieses Adressbuch (ID oder Name); ohne Angabe alle"), "query": .string("Suchtext"),
                        "label": .string("Nur Kontakte dieser Gruppe"), "favorites": .boolean("Nur Favoriten"),
                        "limit": .integer("Höchstens so viele (Vorgabe 100)", minimum: 1, maximum: 5_000)]),
        output: .freeObject(), example: "llmd contacts contact list --query Neustadt", groups: ["contacts.core"]
    )
    static func books(_ args: Args, app: AppModel) throws -> [AddressBook] {
        try args.book.map { [try app.actionAddressBook($0)] } ?? app.addressBookList
    }
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let books = try books(args, app: context.app)
        return ActionPreflight(readsUntrusted: books.contains(where: \.hasImportedContacts), target: args.book ?? "alle Adressbücher")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let books = try books(args, app: context.app)
        let found = books.flatMap { book in
            book.sortedContacts.filter { contact in
                contact.matches(args.query ?? "")
                    && (args.label.map { label in contact.labels.contains { $0.localizedCaseInsensitiveCompare(label) == .orderedSame } } ?? true)
                    && (args.favorites != true || contact.isFavorite)
            }.map { ContactSummaryOutput($0, in: book) }
        }
        let limit = args.limit ?? 100
        return Output(count: found.count, contacts: Array(found.prefix(limit)), truncated: found.count > limit ? true : nil)
    }
}

struct ContactsReadAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var contact: String
        var book: String?
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.contact.read", summary: "Liest einen Kontakt mit allen Nummern, Adressen, Anschriften und dem Geburtstag (private Daten)",
        kind: .read, security: .sensitiveRead,
        input: .object(["contact": contactProperty, "book": addressBookProperty], required: ["contact"]),
        output: .freeObject(), example: "llmd contacts contact read --contact \"Mara Beispiel\"", groups: ["contacts.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let found = try context.app.actionContact(args.contact, book: args.book)
        return ActionPreflight(readsUntrusted: found.contact.source != .manual, target: found.contact.displayName)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> ContactOutput {
        let found = try context.app.actionContact(args.contact, book: args.book)
        return ContactOutput(found.contact, in: found.book)
    }
}

struct ContactsAddAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var book: String?
        var fields: ContactFields

        init(from decoder: Decoder) throws {
            struct BookKey: Decodable { var book: String? }
            book = try BookKey(from: decoder).book
            fields = try ContactFields(from: decoder)
        }
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.contact.add", summary: "Legt einen Kontakt an: Name oder Firma, E-Mail-Adressen, Telefonnummern, Anschrift, Geburtstag, Gruppen",
        kind: .write, security: .localWrite,
        input: .object(contactFieldProperties.merging(["book": addressBookProperty]) { first, _ in first }),
        output: .freeObject(), example: "llmd contacts contact add --name \"Mara Beispiel\" --phones \"mobil: 0170 1234567\" --birthday 17.05.1990",
        groups: ["contacts.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> ContactOutput {
        var contact = Contact()
        try args.fields.apply(to: &contact)
        guard !contact.isEmpty else { throw RPCError.invalidParams("Gib mindestens einen Namen, eine Firma, eine E-Mail-Adresse oder eine Nummer an.") }
        let app = context.app
        app.addressBooks.loadIfNeeded()
        let book: AddressBook
        if args.book?.trimmingCharacters(in: .whitespaces).isEmpty ?? true, app.currentAddressBook == nil {
            // The first contact of the library starts its first address book.
            book = app.newAddressBook(open: false)
            let library = app.addressBooks
            context.undoGroup.add(UndoStep(label: "Adressbuch anlegen", undo: { [weak library] in library?.remove(book.id) }, redo: { [weak library] in library?.restore(book) }))
        } else {
            book = try app.actionAddressBook(args.book)
        }
        let made = context.recording(app.addressBooks, [book.id], label: "Kontakt anlegen") { app.addContact(contact, to: book.id) }
        return ContactOutput(made, in: app.addressBook(book.id) ?? book)
    }
}

struct ContactsUpdateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var contact: String
        var book: String?
        var moveTo: String?
        var fields: ContactFields

        init(from decoder: Decoder) throws {
            struct Keys: Decodable {
                var contact: String
                var book: String?
                var moveTo: String?
            }
            let keys = try Keys(from: decoder)
            contact = keys.contact
            book = keys.book
            moveTo = keys.moveTo
            fields = try ContactFields(from: decoder)
        }
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.contact.update", summary: "Ändert einen Kontakt: nur was angegeben ist; Listen wie emails ersetzen, addEmails und addPhones ergänzen; moveTo verschiebt ihn in ein anderes Adressbuch",
        kind: .write, security: .localWrite,
        input: .object(contactFieldProperties.merging([
            "contact": contactProperty, "book": addressBookProperty, "moveTo": .string("In dieses Adressbuch verschieben (ID oder Name)"),
        ]) { first, _ in first }, required: ["contact"]),
        output: .freeObject(), example: "llmd contacts contact update --contact \"Mara Beispiel\" --add-phones \"privat: 030 123456\"", groups: ["contacts.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let found = try context.app.actionContact(args.contact, book: args.book)
        return ActionPreflight(target: found.contact.displayName)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> ContactOutput {
        let app = context.app
        let found = try app.actionContact(args.contact, book: args.book)
        let target = try args.moveTo.map { try app.actionAddressBook($0) }
        var contact = found.contact
        try args.fields.apply(to: &contact)
        guard !contact.isEmpty else { throw RPCError.invalidParams("Danach bliebe der Kontakt leer.") }
        let changed = contact
        context.recording(app.addressBooks, [found.book.id] + (target.map { [$0.id] } ?? []), label: "Kontakt ändern") {
            app.updateContact(changed, in: found.book.id, moveTo: target?.id)
        }
        let bookID = target?.id ?? found.book.id
        guard let book = app.addressBook(bookID), let stored = book.contact(contact.id) else { throw RPCError.internal("Der Kontakt ist nicht mehr da.") }
        return ContactOutput(stored, in: book)
    }
}

struct ContactsDeleteAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var contact: String
        var book: String?
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.contact.delete", summary: "Löscht einen Kontakt",
        kind: .destructive, security: .destructive,
        input: .object(["contact": contactProperty, "book": addressBookProperty], required: ["contact"]), output: .freeObject(),
        example: "llmd contacts contact delete --contact \"Mara Beispiel\"", groups: ["contacts.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let found = try context.app.actionContact(args.contact, book: args.book)
        return ActionPreflight(target: found.contact.displayName)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let found = try app.actionContact(args.contact, book: args.book)
        context.recording(app.addressBooks, [found.book.id], label: "Kontakt löschen") { app.deleteContact(found.contact.id, in: found.book.id) }
        return OKOutput(id: found.contact.id.uuidString, message: found.contact.displayName)
    }
}

struct ContactsBirthdaysAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var days: Int?
        var from: String?
        var book: String?
    }
    struct Entry: Encodable, Sendable {
        var contact: String
        var name: String
        var day: String
        var weekday: String
        var inDays: Int
        var turns: Int?
    }
    struct Output: Encodable, Sendable {
        var birthdays: [Entry]
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.birthdays", summary: "Zeigt die nächsten Geburtstage (Vorgabe: 30 Tage) mit dem Alter, das jemand wird (private Daten)",
        kind: .read, security: .sensitiveRead,
        input: .object(["days": .integer("So viele Tage voraus (Vorgabe 30)", minimum: 0, maximum: 366), "from": calendarDayProperty,
                        "book": .string("Nur dieses Adressbuch (ID oder Name); ohne Angabe alle")]),
        output: .freeObject(), example: "llmd contacts birthdays --days 14", groups: ["contacts.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let books = try args.book.map { [try context.app.actionAddressBook($0)] } ?? context.app.addressBookList
        return ActionPreflight(readsUntrusted: books.contains(where: \.hasImportedContacts))
    }
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let start = try CalendarArgs.day(args.from, "from") ?? .today
        let book = try args.book.map { try app.actionAddressBook($0).id }
        return Output(birthdays: app.upcomingBirthdays(from: start, days: args.days ?? 30, book: book).map {
            Entry(contact: $0.contact.id.uuidString, name: $0.contact.displayName, day: $0.day.iso, weekday: $0.day.weekdayName, inDays: start.days(to: $0.day), turns: $0.age)
        })
    }
}

// MARK: - Files

struct ContactsImportAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var file: String?
        var text: String?
        var book: String?
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.import.vcf", summary: "Liest vCards (.vcf aus Apple Kontakte, Google, Outlook oder dem Telefon) in ein Adressbuch; schon vorhandene Kontakte werden aktualisiert",
        kind: .write, security: ActionSecurity(readsUntrusted: true, sensitive: false, effect: .local),
        input: .object(["file": .string("Pfad der .vcf-Datei"), "text": .string("Inhalt statt einer Datei (z. B. mit --stdin)"),
                        "book": .string("Ziel-Adressbuch (ID oder Name); ohne Angabe das zuletzt geöffnete")]),
        output: .freeObject(), example: "llmd contacts import vcf --file ~/Downloads/Kontakte.vcf"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        var check = ActionPreflight(target: args.file ?? "vCard-Text")
        if args.file != nil, context.channel.asksBeforeReadingFiles {
            check.needsConsent = "Eine Datei von dieser Stelle der Festplatte würde gelesen und als Kontakte übernommen."
        }
        return check
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let data: Data
        if let file = args.file {
            let url = ActionExportFolder.expanded(file)
            guard let read = try? Data(contentsOf: url) else { throw RPCError.notFound("Die Datei \(url.path) lässt sich nicht lesen.") }
            data = read
        } else if let text = args.text, !text.isEmpty {
            data = Data(text.utf8)
        } else {
            throw RPCError.invalidParams("Gib file oder text an.")
        }
        let app = context.app
        app.addressBooks.loadIfNeeded()
        let existed = Set(app.addressBooks.records.map(\.id))
        let target = try args.book.map { try app.actionAddressBook($0).id }
        do {
            let summary = try context.recording(app.addressBooks, target.map { [$0] } ?? app.currentAddressBook.map { [$0.id] } ?? [], label: "Kontakte importieren") {
                try app.importContactsFile(data, into: target)
            }
            if !existed.contains(summary.bookID), let made = app.addressBook(summary.bookID) {
                let library = app.addressBooks
                context.undoGroup.add(UndoStep(label: "Adressbuch anlegen", undo: { [weak library] in library?.remove(made.id) }, redo: { [weak library] in library?.restore(made) }))
            }
            return OKOutput(id: summary.bookID.uuidString, message: summary.message)
        } catch let problem as VCard.Problem {
            throw RPCError.invalidTarget(problem.localizedDescription)
        }
    }
}

struct ContactsExportAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var book: String?
        var contacts: [String]?
        var path: String?
        var overwrite: Bool?
    }
    struct Output: Encodable, Sendable {
        var path: String
        var contacts: Int
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.export.vcf", summary: "Schreibt ein Adressbuch oder einzelne Kontakte als vCard-Datei (.vcf), die Apple Kontakte, Google und Outlook lesen",
        kind: .destructive, security: .outbound,
        input: .object(["book": addressBookProperty, "contacts": .array(of: .string(), "Nur diese Kontakte (IDs oder Namen)"),
                        "path": .string("Zieldatei; ohne Angabe im Exportordner"), "overwrite": .boolean("Eine vorhandene Datei ersetzen")]),
        output: .freeObject(), example: "llmd contacts export vcf --book Arbeit"
    )
    static func selection(_ args: Args, app: AppModel) throws -> (book: AddressBook, ids: Set<UUID>?) {
        let book = try app.actionAddressBook(args.book)
        let ids = try args.contacts.map { Set(try $0.map { try app.actionContact($0, book: book.id.uuidString).contact.id }) }
        return (book, ids)
    }
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let chosen = try selection(args, app: context.app)
        let count = chosen.ids?.count ?? chosen.book.contacts.count
        return context.exportPreflight(path: args.path, readsUntrusted: chosen.book.hasImportedContacts, readsSensitive: true,
                                       detail: "Adressbuch „\(chosen.book.displayName)“, \(count) Kontakte")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let chosen = try selection(args, app: context.app)
        guard let made = context.app.exportContactsFile(chosen.book.id, contacts: chosen.ids) else { throw RPCError.notFound("Das Adressbuch gibt es nicht mehr.") }
        let url = try context.exportURL(named: made.fileName, extension: "vcf", path: args.path, overwrite: args.overwrite)
        try Data(made.text.utf8).write(to: url, options: .atomic)
        return Output(path: url.path, contacts: made.count)
    }
}

struct ContactsStudioOpenAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var book: String?
        var contact: String?
        var query: String?
    }
    static let descriptor = ActionDescriptor(
        id: "contacts.studio.open", summary: "Zeigt ein Adressbuch in der App, auf Wunsch mit einem Kontakt oder einer Suche",
        kind: .read, security: .plainRead,
        input: .object(["book": addressBookProperty, "contact": contactProperty, "query": .string("Suchtext für die Liste")]),
        output: .freeObject(), example: "llmd contacts studio open --contact \"Mara Beispiel\"", groups: ["contacts.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let found = try args.contact.map { try app.actionContact($0, book: args.book) }
        let book = try found?.book ?? (args.book == nil && app.currentAddressBook == nil ? nil : app.actionAddressBook(args.book))
        app.openContactsStudio(ContactsStudioCommand(contact: found?.contact.id, query: args.query), book: book?.id)
        return OKOutput(id: app.openAddressBookID?.uuidString, message: app.currentAddressBook?.displayName)
    }
}
