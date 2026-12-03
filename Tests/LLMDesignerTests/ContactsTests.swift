import Testing
import Foundation
@testable import LLMDesigner

/// The address book without the registry: birthdays, vCards in and out, search and storage. Nothing here touches the
/// shared model.
@Suite("Adressbuch")
struct ContactsTests {
    private func day(_ text: String) -> CalendarDay { CalendarDay(text)! }

    @Test func birthdaysAreReadWithAndWithoutYear() {
        let cases: [(String, String?)] = [
            ("1990-05-17", "1990-05-17"), ("17.05.1990", "1990-05-17"), ("19900517", "1990-05-17"), ("1990-05-17T00:00:00Z", "1990-05-17"),
            ("--05-17", "--05-17"), ("--0517", "--05-17"), ("17.05.", "--05-17"), ("17.5.", "--05-17"), ("29.02.", "--02-29"),
            ("17.05", "--05-17"), ("31.02.1990", nil), ("17", nil), ("morgen", nil), ("", nil),
        ]
        for (text, iso) in cases {
            #expect(ContactBirthday(text)?.iso == iso, "\(text)")
        }
        let leap = ContactBirthday("2000-02-29")!
        #expect(leap.day(in: 2031) == day("2031-02-28"), "in Jahren ohne 29. Februar am 28.")
        #expect(leap.next(from: day("2031-03-01")) == day("2032-02-29"))
        #expect(leap.age(on: day("2032-02-29")) == 32)
        #expect(ContactBirthday("17.05.")?.age(on: day("2031-05-17")) == nil)
        #expect(ContactBirthday("17.05.1990")?.german == "17.05.1990")
    }

    @Test func vCardsOfAllVersionsAreRead() throws {
        let text = """
        BEGIN:VCARD
        VERSION:3.0
        N:Beispiel;Mara;Luise;Dr.;
        FN:Dr. Mara Luise Beispiel
        ORG:Beispiel GmbH;Entwicklung
        TITLE:Leiterin
        EMAIL;TYPE=INTERNET,WORK:mara@beispiel.de
        EMAIL;TYPE=INTERNET,HOME:mara.privat@beispiel.de
        item1.TEL;TYPE=CELL:+49 170 1234567
        TEL;TYPE=WORK,VOICE:030 1234-0
        TEL;TYPE=FAX:030 1234-99
        ADR;TYPE=HOME:;;Musterweg 1;Neustadt;Bayern;12345;Deutschland
        BDAY:1990-05-17
        URL:https://beispiel.de
        NOTE:Erste Zeile\\nzweite Zeile\\, mit Komma
        CATEGORIES:Arbeit,Verein
        UID:karte-1
        END:VCARD
        BEGIN:VCARD
        VERSION:2.1
        N;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:M=C3=BCller;J=C3=BCrgen;;;
        TEL;CELL:0171 7654321
        ADR;HOME;ENCODING=QUOTED-PRINTABLE:;;Lange Stra=C3=9Fe 5;M=C3=BCnchen;;80331;
        END:VCARD
        BEGIN:VCARD
        VERSION:4.0
        FN:Beispiel Bäckerei
        ORG:Beispiel Bäckerei
        TEL;VALUE=uri;TYPE=work:tel:+49-89-1234
        BDAY:--1224
        END:VCARD
        BEGIN:VCARD
        VERSION:3.0
        END:VCARD
        """
        let contacts = try VCard.parse(text)
        #expect(contacts.count == 3, "die leere Karte fällt weg")

        let mara = contacts[0]
        #expect(mara.firstName == "Mara Luise" && mara.lastName == "Beispiel")
        #expect(mara.company == "Beispiel GmbH, Entwicklung")
        #expect(mara.jobTitle == "Leiterin")
        #expect(mara.emails.map(\.line) == ["geschäftlich: mara@beispiel.de", "privat: mara.privat@beispiel.de"])
        #expect(mara.phones.map(\.label) == ["mobil", "geschäftlich", "Fax"], "auch mit Gruppenvorsilbe item1.")
        #expect(mara.addresses.first?.oneLine == "Musterweg 1, 12345 Neustadt, Bayern, Deutschland")
        #expect(mara.birthday?.iso == "1990-05-17")
        #expect(mara.notes == "Erste Zeile\nzweite Zeile, mit Komma")
        #expect(mara.labels == ["Arbeit", "Verein"])
        #expect(mara.uid == "karte-1")
        #expect(mara.source == .vcard)

        let juergen = contacts[1]
        #expect(juergen.displayName == "Jürgen Müller", "vCard 2.1 mit Quoted-Printable")
        #expect(juergen.phones.first?.line == "mobil: 0171 7654321")
        #expect(juergen.addresses.first?.street == "Lange Straße 5" && juergen.addresses.first?.city == "München")

        let bakery = contacts[2]
        #expect(bakery.isCompany && bakery.displayName == "Beispiel Bäckerei", "eine Firma bleibt eine Firma")
        #expect(bakery.phones.first?.value == "+49-89-1234")
        #expect(bakery.birthday?.iso == "--12-24")

        #expect(throws: VCard.Problem.self) { try VCard.parse("BEGIN:VCALENDAR\nEND:VCALENDAR") }
    }

    @Test func vCardsAreWrittenAndReadBack() throws {
        var contact = Contact(firstName: "Mara", lastName: "Beispiel; mit Strichpunkt", company: "Beispiel GmbH", jobTitle: "Leiterin")
        contact.emails = [ContactValue(label: "geschäftlich", value: "mara@beispiel.de")]
        contact.phones = [ContactValue(label: "mobil", value: "0170 1234567"), ContactValue(label: "Fax", value: "030 99")]
        contact.addresses = [ContactAddress(label: "privat", street: "Musterweg 1", postalCode: "12345", city: "Neustadt", country: "Deutschland")]
        contact.birthday = ContactBirthday("17.05.")
        contact.notes = "Zeile 1\nZeile 2, mit Komma"
        contact.labels = ["Verein", "Arbeit, intern"]
        var company = Contact(company: "Beispiel Bäckerei")
        company.phones = [ContactValue(label: "geschäftlich", value: "089 1234")]

        let text = VCard.write([contact, company])
        #expect(text.contains("BDAY:--0517"))
        #expect(text.contains("TEL;TYPE=CELL:0170 1234567"))
        let back = try VCard.parse(text)
        #expect(back.count == 2)
        let read = back[0]
        #expect(read.firstName == contact.firstName && read.lastName == contact.lastName)
        #expect(read.company == contact.company && read.jobTitle == contact.jobTitle)
        #expect(read.emails == contact.emails)
        #expect(read.phones == contact.phones)
        #expect(read.addresses == contact.addresses)
        #expect(read.birthday == contact.birthday)
        #expect(read.notes == contact.notes)
        #expect(read.labels == contact.labels)
        #expect(read.uid == "\(contact.id.uuidString)@llmdesigner")
        #expect(back[1].isCompany && back[1].displayName == "Beispiel Bäckerei")
    }

    @Test func contactsAreFoundByNumberPlaceAndName() {
        var contact = Contact(firstName: "Erika", lastName: "Musterfrau")
        contact.phones = [ContactValue(label: "mobil", value: "+49 (170) 123-4567")]
        contact.addresses = [ContactAddress(city: "Neustadt")]
        #expect(contact.matches("musterfrau"))
        #expect(contact.matches("1701234567"), "Nummern ohne Leerzeichen und Klammern")
        #expect(contact.matches("Neustadt"))
        #expect(!contact.matches("Berlin"))
        #expect(contact.initials == "EM")
        #expect(contact.sortKey.hasPrefix("musterfrau"))
        #expect(contact.indexLetter == "M")
        #expect(Contact(firstName: "Özil").indexLetter == "O", "Umlaute unter dem Grundbuchstaben")
        #expect(Contact(company: "123 Werbung").indexLetter == "#")
        #expect(ContactValue(line: "privat: mara@beispiel.de", defaultLabel: "andere") == ContactValue(label: "privat", value: "mara@beispiel.de"))
        #expect(ContactValue(line: "0170 1234567", defaultLabel: "mobil").label == "mobil")
    }

    @Test func addressBooksAreStoredWithGermanKeysAndForgiveBrokenEntries() throws {
        var contact = Contact(firstName: "Mara", lastName: "Beispiel")
        contact.phones = [ContactValue(label: "mobil", value: "0170 1234567")]
        contact.birthday = ContactBirthday("17.05.")
        var book = AddressBook(name: "Privat", color: .orange)
        book.contacts = [contact]
        let data = try JSONEncoder().encode(book)
        let json = String(decoding: data, as: UTF8.self)
        for key in ["\"kontakte\"", "\"vorname\"", "\"telefone\"", "\"bezeichnung\"", "\"geburtstag\"", "\"--05-17\""] {
            #expect(json.contains(key), "\(key)")
        }
        let back = try JSONDecoder().decode(AddressBook.self, from: data)
        #expect(back == book)

        let broken = """
        {"id":"\(UUID().uuidString)","name":"Kaputt","kontakte":[{"vorname":"Gut"},{"vorname":"Schlecht","geburtstag":"31.02."},17]}
        """
        let read = try JSONDecoder().decode(AddressBook.self, from: Data(broken.utf8))
        #expect(read.contacts.map(\.firstName).contains("Gut"))
        #expect(read.color == .teal, "ohne Farbe die Vorgabe")
    }
}
