import Foundation

// Adressbuch: one file per address book, `Adressbuecher/<id>.json` as `{"format": 1, "adressbuch": {…}}`. A contact
// holds people's private data, so every action that shows one reads sensitive data (B in the safety rule).

/// Where a contact came from: typed by the person, or read from a vCard someone sent.
enum ContactSource: String, Codable, Sendable {
    case manual = "manuell", vcard
}

/// A phone number or an e-mail address with what it is for: "mobil", "privat", "geschäftlich".
struct ContactValue: Identifiable, Hashable, Sendable {
    /// Only in memory, for lists in the editor.
    var id = UUID()
    var label: String
    var value: String

    init(label: String = "", value: String) {
        self.label = label
        self.value = value
    }

    static func == (lhs: ContactValue, rhs: ContactValue) -> Bool { lhs.label == rhs.label && lhs.value == rhs.value }
    func hash(into hasher: inout Hasher) {
        hasher.combine(label)
        hasher.combine(value)
    }

    static let phoneLabels = ["mobil", "privat", "geschäftlich", "Fax", "andere"]
    static let emailLabels = ["privat", "geschäftlich", "andere"]

    /// "mobil: 0170 1234567", or the value alone.
    var line: String { label.isEmpty ? value : "\(label): \(value)" }

    /// `mobil: 0170 1234567` or `0170 1234567`. A colon in a value (a SIP address) only counts after a known label.
    init(line: String, defaultLabel: String) {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = line.firstIndex(of: ":") {
            let label = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !label.isEmpty, !value.isEmpty, label.count <= 20, !label.contains("@"), !label.contains("/") {
                self.init(label: label, value: value)
                return
            }
        }
        self.init(label: defaultLabel, value: line)
    }
}

extension ContactValue: Codable {
    private enum CodingKeys: String, CodingKey { case bezeichnung, wert }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(label: c.soft(.bezeichnung, ""), value: c.soft(.wert, ""))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !label.isEmpty { try c.encode(label, forKey: .bezeichnung) }
        try c.encode(value, forKey: .wert)
    }
}

/// A postal address.
struct ContactAddress: Identifiable, Hashable, Sendable {
    var id = UUID()
    var label = "privat"
    var street = ""
    var postalCode = ""
    var city = ""
    var region = ""
    var country = ""

    static func == (lhs: ContactAddress, rhs: ContactAddress) -> Bool {
        (lhs.label, lhs.street, lhs.postalCode, lhs.city, lhs.region, lhs.country) == (rhs.label, rhs.street, rhs.postalCode, rhs.city, rhs.region, rhs.country)
    }

    func hash(into hasher: inout Hasher) {
        for part in [label, street, postalCode, city, region, country] { hasher.combine(part) }
    }

    static let labels = ["privat", "geschäftlich", "andere"]

    var isEmpty: Bool { [street, postalCode, city, region, country].allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }

    /// As on an envelope: street, postal code and city, region, country.
    var lines: [String] {
        let place = [postalCode, city].filter { !$0.isEmpty }.joined(separator: " ")
        return [street, place, region, country].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var oneLine: String { lines.joined(separator: ", ") }
}

extension ContactAddress: Codable {
    private enum CodingKeys: String, CodingKey { case bezeichnung, strasse, plz, ort, region, land }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = c.soft(.bezeichnung, "")
        street = c.soft(.strasse, "")
        postalCode = c.soft(.plz, "")
        city = c.soft(.ort, "")
        region = c.soft(.region, "")
        country = c.soft(.land, "")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !label.isEmpty { try c.encode(label, forKey: .bezeichnung) }
        if !street.isEmpty { try c.encode(street, forKey: .strasse) }
        if !postalCode.isEmpty { try c.encode(postalCode, forKey: .plz) }
        if !city.isEmpty { try c.encode(city, forKey: .ort) }
        if !region.isEmpty { try c.encode(region, forKey: .region) }
        if !country.isEmpty { try c.encode(country, forKey: .land) }
    }
}

/// A birthday, with or without the year: `1990-05-17` or `--05-17` (as vCard writes a day without a year).
struct ContactBirthday: Hashable, Sendable, Codable, CustomStringConvertible {
    var year: Int?
    var month: Int
    var day: Int

    init?(year: Int?, month: Int, day: Int) {
        // Without a year the 29th of February is allowed: 2000 was a leap year.
        guard (1...12).contains(month), day >= 1, day <= FinanceDay.daysIn(year: year ?? 2000, month: month) else { return nil }
        if let year, !(1800...2200).contains(year) { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// `1990-05-17`, `17.05.1990`, `19900517`, `--05-17`, `--0517`, `17.05.` and `17.5.`
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("--") {
            let digits = text.dropFirst(2).filter(\.isNumber)
            guard digits.count == 4, let month = Int(digits.prefix(2)), let day = Int(digits.suffix(2)) else { return nil }
            self.init(year: nil, month: month, day: day)
            return
        }
        if text.count == 8, text.allSatisfy(\.isNumber), let year = Int(text.prefix(4)), let month = Int(text.dropFirst(4).prefix(2)), let day = Int(text.suffix(2)) {
            self.init(year: year, month: month, day: day)
            return
        }
        // A date-time from vCard 4 (`1990-05-17T00:00:00Z`) is the day.
        let dayText = text.split(separator: "T").first.map(String.init) ?? text
        if let full = FinanceDay(dayText) {
            self.init(year: full.year, month: full.month, day: full.day)
            return
        }
        // "17.05." and "17.5." are a day without a year.
        let numbers = dayText.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count == 2, dayText.contains(".") else { return nil }
        self.init(year: nil, month: numbers[1], day: numbers[0])
    }

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let value = ContactBirthday(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Kein Geburtstag: \(text)"))
        }
        self = value
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(iso)
    }

    var iso: String {
        year.map { String(format: "%04d-%02d-%02d", $0, month, day) } ?? String(format: "--%02d-%02d", month, day)
    }

    var german: String {
        year.map { String(format: "%02d.%02d.%04d", day, month, $0) } ?? String(format: "%02d.%02d.", day, month)
    }

    var description: String { iso }

    /// The day it falls on in a year; the 29th of February on the 28th in other years.
    func day(in year: Int) -> CalendarDay {
        CalendarDay(year: year, month: month, day: min(day, FinanceDay.daysIn(year: year, month: month)))
    }

    /// The next birthday on or after `day`.
    func next(from day: CalendarDay) -> CalendarDay {
        let thisYear = self.day(in: day.year)
        return thisYear >= day ? thisYear : self.day(in: day.year + 1)
    }

    /// How old the person turns on that birthday; nil without a year.
    func age(on birthday: CalendarDay) -> Int? {
        year.map { birthday.year - $0 }
    }
}

/// A person or a company.
struct Contact: Identifiable, Hashable, Sendable {
    var id = UUID()
    var firstName = ""
    var lastName = ""
    var company = ""
    var jobTitle = ""
    var emails: [ContactValue] = []
    var phones: [ContactValue] = []
    var addresses: [ContactAddress] = []
    var birthday: ContactBirthday?
    var website = ""
    var notes = ""
    /// Groups like "Familie" or "Arbeit".
    var labels: [String] = []
    var isFavorite = false
    var source: ContactSource = .manual
    /// The UID of an imported vCard; an export writes it back, a second import finds it.
    var uid: String?
    var createdAt = Date()
    var updatedAt = Date()

    var fullName: String {
        [firstName, lastName].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The name, the company, the first address or "Ohne Namen".
    var displayName: String {
        if !fullName.isEmpty { return fullName }
        let company = company.trimmingCharacters(in: .whitespaces)
        if !company.isEmpty { return company }
        return emails.first?.value ?? phones.first?.value ?? "Ohne Namen"
    }

    var isCompany: Bool { fullName.isEmpty && !company.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Sorted by last name, as an address book is; companies and people without one by what they show.
    var sortKey: String {
        let last = lastName.trimmingCharacters(in: .whitespaces)
        return (last.isEmpty ? displayName : last + " " + firstName).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
    }

    /// The letter it is listed under: A–Z, or # for anything else.
    var indexLetter: String {
        guard let first = sortKey.first?.uppercased(), first.range(of: "^[A-Z]$", options: .regularExpression) != nil else { return "#" }
        return first
    }

    var initials: String {
        let letters = [firstName, lastName].compactMap { $0.trimmingCharacters(in: .whitespaces).first.map(String.init) }
        if !letters.isEmpty { return letters.joined().uppercased() }
        return String(displayName.prefix(1)).uppercased()
    }

    /// The company and the position, as one line under the name.
    var role: String {
        [jobTitle, company].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var isEmpty: Bool {
        fullName.isEmpty && company.isEmpty && emails.isEmpty && phones.isEmpty && addresses.allSatisfy(\.isEmpty) && birthday == nil && notes.isEmpty
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        let texts = [firstName, lastName, fullName, company, jobTitle, website, notes] + labels + emails.map(\.value) + phones.map(\.value)
            + addresses.map(\.oneLine)
        if texts.contains(where: { $0.localizedCaseInsensitiveContains(query) }) { return true }
        // "0170 123" finds "+49 170 1234567" and "01701234567".
        let digits = query.filter(\.isNumber)
        guard digits.count >= 3, digits.count == query.filter({ !$0.isWhitespace && $0 != "+" && $0 != "/" && $0 != "-" }).count else { return false }
        let trimmed = digits.hasPrefix("0") ? String(digits.dropFirst()) : digits
        return phones.contains { $0.value.filter(\.isNumber).contains(trimmed) }
    }

    /// Drops empty rows the editor left and keeps labels unique.
    mutating func normalize() {
        emails = emails.map { ContactValue(label: $0.label.trimmingCharacters(in: .whitespaces), value: $0.value.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.value.isEmpty }
        phones = phones.map { ContactValue(label: $0.label.trimmingCharacters(in: .whitespaces), value: $0.value.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.value.isEmpty }
        addresses = addresses.filter { !$0.isEmpty }
        var seen = Set<String>()
        labels = labels.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        for keyPath in [\Contact.firstName, \.lastName, \.company, \.jobTitle, \.website] {
            self[keyPath: keyPath] = self[keyPath: keyPath].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

extension Contact: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, vorname, nachname, firma, position, emails, telefone, adressen, geburtstag, webseite, notiz, etiketten, favorit, quelle, uid, erstellt, geaendert
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.soft(.id, UUID())
        firstName = c.soft(.vorname, "")
        lastName = c.soft(.nachname, "")
        company = c.soft(.firma, "")
        jobTitle = c.soft(.position, "")
        emails = c.softItems(.emails)
        phones = c.softItems(.telefone)
        addresses = c.softItems(.adressen)
        birthday = c.soft(.geburtstag, ContactBirthday?.none)
        website = c.soft(.webseite, "")
        notes = c.soft(.notiz, "")
        labels = c.soft(.etiketten, [String]())
        isFavorite = c.soft(.favorit, false)
        source = c.soft(.quelle, ContactSource.manual)
        uid = c.soft(.uid, String?.none)
        createdAt = c.soft(.erstellt, Date())
        updatedAt = c.soft(.geaendert, createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        if !firstName.isEmpty { try c.encode(firstName, forKey: .vorname) }
        if !lastName.isEmpty { try c.encode(lastName, forKey: .nachname) }
        if !company.isEmpty { try c.encode(company, forKey: .firma) }
        if !jobTitle.isEmpty { try c.encode(jobTitle, forKey: .position) }
        if !emails.isEmpty { try c.encode(emails, forKey: .emails) }
        if !phones.isEmpty { try c.encode(phones, forKey: .telefone) }
        if !addresses.isEmpty { try c.encode(addresses, forKey: .adressen) }
        try c.encodeIfPresent(birthday, forKey: .geburtstag)
        if !website.isEmpty { try c.encode(website, forKey: .webseite) }
        if !notes.isEmpty { try c.encode(notes, forKey: .notiz) }
        if !labels.isEmpty { try c.encode(labels, forKey: .etiketten) }
        if isFavorite { try c.encode(true, forKey: .favorit) }
        try c.encode(source, forKey: .quelle)
        try c.encodeIfPresent(uid, forKey: .uid)
        try c.encode(createdAt, forKey: .erstellt)
        try c.encode(updatedAt, forKey: .geaendert)
    }
}

/// One address book: "Privat", "Arbeit", "Verein". Each is a collection of its own in the sidebar.
struct AddressBook: StoredRecord {
    var id = UUID()
    var name = ""
    var symbol = AddressBook.defaultSymbol
    var color: FolderColor = .teal
    var contacts: [Contact] = []
    var createdAt = Date()
    var updatedAt = Date()

    static let defaultSymbol = "person.crop.rectangle.stack"
    static let defaultName = "Kontakte"
    static let symbols = ["person.crop.rectangle.stack", "person.2", "briefcase", "house", "heart", "star", "building.2", "graduationcap",
                          "figure.run", "stethoscope", "wrench.and.screwdriver", "music.note"]

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AddressBook.defaultName : trimmed
    }

    func contact(_ id: UUID) -> Contact? {
        contacts.first { $0.id == id }
    }

    /// In the order of the address book: by last name.
    var sortedContacts: [Contact] {
        contacts.sorted { $0.sortKey.localizedStandardCompare($1.sortKey) == .orderedAscending }
    }

    /// The groups its contacts are in, in alphabetical order.
    var allLabels: [String] {
        var seen = Set<String>()
        return contacts.flatMap(\.labels).filter { seen.insert($0.lowercased()).inserted }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var hasImportedContacts: Bool { contacts.contains { $0.source != .manual } }
}

extension AddressBook: Codable {
    private enum CodingKeys: String, CodingKey { case id, name, symbol, farbe, kontakte, erstellt, geaendert }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.soft(.id, UUID())
        name = c.soft(.name, "")
        symbol = c.soft(.symbol, AddressBook.defaultSymbol)
        color = c.soft(.farbe, FolderColor.teal)
        contacts = c.softItems(.kontakte)
        createdAt = c.soft(.erstellt, Date())
        updatedAt = c.soft(.geaendert, createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(color, forKey: .farbe)
        // In the order of the address book, so a diff shows a changed contact where one looks for it.
        try c.encode(sortedContacts, forKey: .kontakte)
        try c.encode(createdAt, forKey: .erstellt)
        try c.encode(updatedAt, forKey: .geaendert)
    }
}
