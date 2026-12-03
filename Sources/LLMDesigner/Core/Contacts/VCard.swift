import Foundation

/// Reads and writes vCards (`.vcf`, versions 2.1, 3.0 and 4.0): what Apple Contacts, Google, Outlook and phones export.
enum VCard {
    enum Problem: LocalizedError {
        case noCards

        var errorDescription: String? {
            switch self {
            case .noCards: "Die Datei enthält keine Kontakte im vCard-Format (.vcf)."
            }
        }
    }

    static func parse(_ text: String) throws -> [Contact] {
        let lines = ContentLines.unfold(text).compactMap(ContentLines.parse)
        var contacts: [Contact] = []
        var current: [ContentLines.Line]?
        for line in lines {
            if line.name == "BEGIN", line.value.uppercased() == "VCARD" {
                current = []
            } else if line.name == "END", line.value.uppercased() == "VCARD" {
                if let current, let contact = contact(from: current) { contacts.append(contact) }
                current = nil
            } else {
                current?.append(line)
            }
        }
        guard !contacts.isEmpty || lines.contains(where: { $0.name == "BEGIN" && $0.value.uppercased() == "VCARD" }) else { throw Problem.noCards }
        return contacts
    }

    private static func contact(from lines: [ContentLines.Line]) -> Contact? {
        func first(_ name: String) -> ContentLines.Line? { lines.first { $0.name == name } }
        var contact = Contact(source: .vcard)
        if let name = first("N") {
            let parts = ContentLines.components(name.value)
            contact.lastName = parts.first ?? ""
            // Given and additional names; prefixes and suffixes ("Dr.", "jun.") stay out of the sort key.
            contact.firstName = [parts.count > 1 ? parts[1] : "", parts.count > 2 ? parts[2] : ""].filter { !$0.isEmpty }.joined(separator: " ")
        }
        if let organization = first("ORG") {
            contact.company = ContentLines.components(organization.value).filter { !$0.isEmpty }.joined(separator: ", ")
        }
        // Without N the formatted name is split; a company's card repeats its name there and stays a company.
        if contact.fullName.isEmpty, let formatted = first("FN").map({ ContentLines.unescape($0.value).trimmingCharacters(in: .whitespaces) }),
           !formatted.isEmpty, formatted != contact.company {
            let words = formatted.split(separator: " ").map(String.init)
            contact.firstName = words.count > 1 ? words.dropLast().joined(separator: " ") : formatted
            contact.lastName = words.count > 1 ? words.last ?? "" : ""
        }
        contact.jobTitle = first("TITLE").map { ContentLines.unescape($0.value) } ?? ""
        contact.emails = lines.filter { $0.name == "EMAIL" }.map { line in
            ContactValue(label: label(line.types, phone: false), value: ContentLines.unescape(line.value).trimmingCharacters(in: .whitespaces))
        }
        contact.phones = lines.filter { $0.name == "TEL" }.map { line in
            // vCard 4 writes `tel:+49…` as a URI.
            var value = ContentLines.unescape(line.value).trimmingCharacters(in: .whitespaces)
            if value.lowercased().hasPrefix("tel:") { value = String(value.dropFirst(4)) }
            return ContactValue(label: label(line.types, phone: true), value: value)
        }
        contact.addresses = lines.filter { $0.name == "ADR" }.map { line in
            let parts = ContentLines.components(line.value)
            func part(_ index: Int) -> String { index < parts.count ? parts[index].trimmingCharacters(in: .whitespacesAndNewlines) : "" }
            // Post office box; extended address; street; locality; region; postal code; country.
            let street = [part(2), part(1), part(0)].filter { !$0.isEmpty }.joined(separator: "\n")
            return ContactAddress(label: label(line.types, phone: false), street: street, postalCode: part(5), city: part(3), region: part(4), country: part(6))
        }
        contact.birthday = first("BDAY").flatMap { ContactBirthday($0.value) }
        contact.website = first("URL").map { ContentLines.unescape($0.value) } ?? ""
        contact.notes = first("NOTE").map { ContentLines.unescape($0.value) } ?? ""
        contact.labels = lines.filter { $0.name == "CATEGORIES" }.flatMap { ContentLines.components($0.value, separator: ",") }
        contact.uid = first("UID").map { ContentLines.unescape($0.value) }
        contact.normalize()
        return contact.isEmpty ? nil : contact
    }

    /// German labels for vCard's types.
    static func label(_ types: Set<String>, phone: Bool) -> String {
        if phone, types.contains("CELL") || types.contains("IPHONE") || types.contains("MOBILE") { return "mobil" }
        if phone, types.contains("FAX") { return "Fax" }
        if types.contains("WORK") { return "geschäftlich" }
        if types.contains("HOME") { return "privat" }
        return types.contains("OTHER") ? "andere" : (phone ? "mobil" : "privat")
    }

    /// vCard's type for a German label; free labels go out as they are.
    static func vcardType(of label: String, phone: Bool) -> String? {
        switch label.lowercased() {
        case "mobil", "handy", "mobile": "CELL"
        case "privat", "zuhause", "home": phone ? "HOME,VOICE" : "HOME"
        case "geschäftlich", "arbeit", "büro", "work": phone ? "WORK,VOICE" : "WORK"
        case "fax": "FAX"
        case "andere", "": nil
        default: nil
        }
    }

    // MARK: Writing

    /// Contacts as vCard 3.0, which every program reads.
    static func write(_ contacts: [Contact]) -> String {
        var lines: [String] = []
        for contact in contacts {
            lines.append("BEGIN:VCARD")
            lines.append("VERSION:3.0")
            lines.append("UID:" + ContentLines.escape(contact.uid ?? "\(contact.id.uuidString)@llmdesigner"))
            lines.append("N:" + [contact.lastName, contact.firstName, "", "", ""].map(ContentLines.escape).joined(separator: ";"))
            lines.append("FN:" + ContentLines.escape(contact.displayName))
            if !contact.company.isEmpty { lines.append("ORG:" + ContentLines.escape(contact.company)) }
            if !contact.jobTitle.isEmpty { lines.append("TITLE:" + ContentLines.escape(contact.jobTitle)) }
            for email in contact.emails {
                let types = vcardType(of: email.label, phone: false).map { "INTERNET," + $0 } ?? "INTERNET"
                lines.append("EMAIL;TYPE=\(types):" + ContentLines.escape(email.value))
            }
            for phone in contact.phones {
                let types = vcardType(of: phone.label, phone: true).map { ";TYPE=" + $0 } ?? ""
                lines.append("TEL\(types):" + ContentLines.escape(phone.value))
            }
            for address in contact.addresses {
                let types = vcardType(of: address.label, phone: false).map { ";TYPE=" + $0 } ?? ""
                let parts = ["", "", address.street, address.city, address.region, address.postalCode, address.country].map(ContentLines.escape)
                lines.append("ADR\(types):" + parts.joined(separator: ";"))
            }
            if let birthday = contact.birthday {
                // 3.0 has no day without a year; `--MMDD` is what Apple Contacts writes and reads.
                lines.append("BDAY:" + (birthday.year != nil ? birthday.iso : String(format: "--%02d%02d", birthday.month, birthday.day)))
            }
            if !contact.website.isEmpty { lines.append("URL:" + ContentLines.escape(contact.website)) }
            if !contact.notes.isEmpty { lines.append("NOTE:" + ContentLines.escape(contact.notes)) }
            if !contact.labels.isEmpty { lines.append("CATEGORIES:" + contact.labels.map(ContentLines.escape).joined(separator: ",")) }
            lines.append("END:VCARD")
        }
        return ContentLines.join(lines)
    }
}
