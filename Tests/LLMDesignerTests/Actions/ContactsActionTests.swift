import Testing
import Foundation
import LLMDProtocol
@testable import LLMDesigner

extension ActionSuites {
/// Every address book action through the registry. The model is shared by the whole test run, so each test makes an
/// address book of its own and names it in every call.
@MainActor
@Suite("Adressbuch: Actions", .serialized)
struct ContactsActionTests {
    let h = ActionHarness()

    private func unique(_ name: String) -> String { "\(name) \(UUID().uuidString.prefix(6))" }

    private func addressBook(_ name: String = "Testadressbuch") async throws -> String {
        let made = try await h.call("contacts.books.create", ["name": .string(unique(name))])
        return try #require(made["id"]?.stringValue)
    }

    private func book(_ id: String) -> AddressBook? { h.app.addressBook(UUID(uuidString: id)!) }

    @Test func addressBooksAreCreatedChangedAndDeleted() async throws {
        let name = unique("Verein")
        let made = try await h.call("contacts.books.create", ["name": .string(name), "color": "pink", "symbol": "heart"])
        let id = try #require(made["id"]?.stringValue)
        #expect(book(id)?.color == .pink && book(id)?.symbol == "heart")
        let list = try await h.call("contacts.books.list")
        #expect(list["books"]?.arrayValue?.contains { $0["id"]?.stringValue == id && $0["contacts"] == 0 } == true)

        try await h.call("contacts.books.update", ["book": .string(id), "name": "Sportverein"])
        #expect(book(id)?.name == "Sportverein")
        try await h.call("writer.edit.undo")
        #expect(book(id)?.name == name)

        try await h.call("contacts.books.delete", ["book": .string(id)])
        #expect(book(id) == nil)
        try await h.call("writer.edit.undo")
        #expect(book(id) != nil)
        #expect(await h.errorCode("contacts.books.delete", ["book": "Kein solches Adressbuch"]) == RPCError.notFoundCode)
    }

    @Test func contactsAreAddedFoundChangedMovedAndDeleted() async throws {
        let first = try await addressBook()
        let second = try await addressBook("Zweites Adressbuch")
        // One word, so "Mara <last>" splits into first and last name.
        let last = "Beispiel\(UUID().uuidString.prefix(6))"
        let made = try await h.call("contacts.contact.add", [
            "book": .string(first), "name": .string("Mara \(last)"), "company": "Beispiel GmbH",
            "phones": ["mobil: 0170 1234567", "030 765432"], "emails": ["mara@beispiel.de"],
            "address": "Musterweg 1, 12345 Neustadt, Deutschland", "birthday": "17.05.1990", "labels": ["Verein", "verein", "Arbeit"],
        ])
        let id = try #require(made["id"]?.stringValue)
        #expect(made["firstName"] == "Mara" && made["lastName"]?.stringValue == last)
        #expect(made["phones"]?.arrayValue == ["mobil: 0170 1234567", "mobil: 030 765432"])
        #expect(made["emails"]?.arrayValue == ["privat: mara@beispiel.de"])
        #expect(made["addresses"]?.arrayValue == ["privat: Musterweg 1, 12345 Neustadt, Deutschland"])
        #expect(made["birthday"] == "17.05.1990")
        #expect(made["labels"]?.arrayValue == ["Verein", "Arbeit"], "doppelte Etiketten fallen weg")
        #expect(made["source"] == "manuell")

        let byNumber = try await h.call("contacts.contact.list", ["book": .string(first), "query": "01701234567"])
        #expect(byNumber["count"] == 1)
        #expect(byNumber["contacts"]?.arrayValue?.first?["phone"] == "0170 1234567")
        let byLabel = try await h.call("contacts.contact.list", ["book": .string(first), "label": "arbeit"])
        #expect(byLabel["count"] == 1)
        let everywhere = try await h.call("contacts.contact.list", ["query": .string(last)])
        #expect(everywhere["count"] == 1, "ohne book in allen Adressbüchern")
        let read = try await h.call("contacts.contact.read", ["contact": .string("Mara \(last)")])
        #expect(read["company"] == "Beispiel GmbH")
        #expect(read["bookID"]?.stringValue == first)

        let changed = try await h.call("contacts.contact.update", ["contact": .string(id), "addPhones": ["privat: 089 111"], "favorite": true, "jobTitle": "Leiterin"])
        #expect(changed["phones"]?.arrayValue?.count == 3)
        #expect(changed["favorite"] == true)
        try await h.call("writer.edit.undo")
        #expect(book(first)?.contact(UUID(uuidString: id)!)?.phones.count == 2)
        #expect(await h.errorCode("contacts.contact.update", ["contact": .string(id), "emails": ["keine adresse"]]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("contacts.contact.update", ["contact": .string(id), "birthday": "31.02.1990"]) == RPCError.invalidParamsCode)

        let moved = try await h.call("contacts.contact.update", ["contact": .string(id), "moveTo": .string(second)])
        #expect(moved["bookID"]?.stringValue == second)
        #expect(book(first)?.contacts.isEmpty == true && book(second)?.contacts.count == 1)
        try await h.call("writer.edit.undo")
        #expect(book(first)?.contacts.count == 1 && book(second)?.contacts.isEmpty == true, "das Verschieben geht als Ganzes zurück")

        try await h.call("contacts.contact.delete", ["contact": .string(id)])
        #expect(book(first)?.contacts.isEmpty == true)
        try await h.call("writer.edit.undo")
        #expect(book(first)?.contacts.count == 1)
        #expect(await h.errorCode("contacts.contact.add", ["book": .string(first)]) == RPCError.invalidParamsCode, "ein leerer Kontakt")
        #expect(await h.errorCode("contacts.contact.read", ["contact": "Niemand Unbekannt"]) == RPCError.notFoundCode)
    }

    @Test func birthdaysShowInTheListAndInTheCalendar() async throws {
        let id = try await addressBook()
        let soon = CalendarDay.today.adding(days: 3)
        let name = unique("Geburtstagskind")
        try await h.call("contacts.contact.add", ["book": .string(id), "name": .string(name),
                                                  "birthday": .string(String(format: "%02d.%02d.%04d", soon.day, soon.month, soon.year - 40))])
        let list = try await h.call("contacts.birthdays", ["book": .string(id), "days": 7])
        let entry = try #require(list["birthdays"]?.arrayValue?.first)
        #expect(entry["name"]?.stringValue == name)
        #expect(entry["inDays"] == 3)
        #expect(entry["turns"] == 40)
        let none = try await h.call("contacts.birthdays", ["book": .string(id), "days": 2])
        #expect(none["birthdays"]?.arrayValue?.isEmpty == true)

        let calendar = try await h.call("calendar.events.list", ["from": .string(soon.iso), "to": .string(soon.iso), "birthdays": true, "query": .string(name)])
        let birthday = try #require(calendar["occurrences"]?.arrayValue?.first)
        #expect(birthday["title"]?.stringValue == "Geburtstag \(name) (40)")
        #expect(birthday["allDay"] == true)
        #expect(birthday["birthdayOf"]?.stringValue != nil)
        let without = try await h.call("calendar.events.list", ["from": .string(soon.iso), "to": .string(soon.iso), "query": .string(name)])
        #expect(without["count"] == 0, "ohne birthdays keine Geburtstage")
    }

    @Test func vCardsComeInOnceAndGoOut() async throws {
        let id = try await addressBook()
        let last = unique("Musterfrau")
        let vcf = """
        BEGIN:VCARD
        VERSION:3.0
        N:\(last);Erika;;;
        TEL;TYPE=CELL:0151 2223334
        EMAIL;TYPE=INTERNET,HOME:erika@beispiel.de
        CATEGORIES:Familie
        END:VCARD
        BEGIN:VCARD
        VERSION:3.0
        FN:Beispiel Werkstatt \(last)
        ORG:Beispiel Werkstatt \(last)
        TEL;TYPE=WORK:089 4445556
        END:VCARD
        """
        let first = try await h.call("contacts.import.vcf", ["text": .string(vcf), "book": .string(id)])
        #expect(first["message"]?.stringValue?.hasPrefix("2 Kontakte übernommen") == true)
        // The same person again, now with a second number: one contact, both numbers, the label kept.
        let update = vcf.replacingOccurrences(of: "TEL;TYPE=CELL:0151 2223334", with: "TEL;TYPE=CELL:0151 2223334\nTEL;TYPE=HOME:030 999")
        let again = try await h.call("contacts.import.vcf", ["text": .string(update), "book": .string(id)])
        #expect(again["message"]?.stringValue?.contains("1 aktualisiert") == true)
        #expect(book(id)?.contacts.count == 2)
        let erika = try #require(book(id)?.contacts.first { $0.lastName == last })
        #expect(erika.phones.count == 2)
        #expect(erika.labels == ["Familie"])
        #expect(erika.source == .vcard)
        #expect(await h.errorCode("contacts.import.vcf", ["text": "kein vCard", "book": .string(id)]) == RPCError.invalidTargetCode)

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Kontakte-\(UUID().uuidString.prefix(6)).vcf")
        defer { try? FileManager.default.removeItem(at: file) }
        let written = try await h.call("contacts.export.vcf", ["book": .string(id), "contacts": [.string(erika.id.uuidString)], "path": .string(file.path)])
        #expect(written["contacts"] == 1)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("BEGIN:VCARD") && text.contains("N:\(last);Erika;;;"))
        #expect(!text.contains("Werkstatt"), "nur der gewählte Kontakt")

        try await h.call("writer.edit.undo")
        try await h.call("writer.edit.undo")
        #expect(book(id)?.contacts.isEmpty == true, "beide Importe gehen zurück")
    }

    @Test func filesAreOnlyReadWithConsentAndContactsAreClosedToMCP() async throws {
        let id = try await addressBook()
        var asked: [ApprovalRequest] = []
        h.registry.approval.presenter = { request in
            asked.append(request)
            return false
        }
        #expect(await h.errorCode("contacts.import.vcf", ["file": "/tmp/irgendwas.vcf", "book": .string(id)], channel: .chat) == RPCError.deniedCode)
        h.registry.approval.presenter = { _ in true }
        #expect(asked.first?.action == "contacts.import.vcf")

        #expect(await h.errorCode("contacts.contact.list", channel: .mcp) == RPCError.deniedCode)
        #expect(await h.errorCode("contacts.contact.read", ["contact": "x"], channel: .mcp) == RPCError.deniedCode)
        #expect(await h.errorCode("contacts.birthdays", channel: .mcp) == RPCError.deniedCode)
        let list = try await h.call("contacts.books.list", channel: .mcp)
        #expect(list["books"]?.arrayValue?.isEmpty == false)
        for action in ["contacts.contact.list", "contacts.contact.read", "contacts.birthdays"] {
            #expect(h.registry.descriptor(action)?.security.sensitive == true, "\(action): Kontakte sind private Daten")
        }
        #expect(h.registry.descriptor("contacts.import.vcf")?.security.readsUntrusted == true)
        #expect(h.registry.descriptor("contacts.contact.delete")?.kind == .destructive)
        #expect(h.registry.descriptor("contacts.books.delete")?.kind == .destructive)
        #expect(h.registry.descriptor("contacts.export.vcf")?.security.effect == .outbound)

        // A card someone sent is foreign text: reading the address book marks the run.
        try await h.call("contacts.import.vcf", ["text": "BEGIN:VCARD\nVERSION:3.0\nFN:Fremde Karte\nEND:VCARD", "book": .string(id)], channel: .ui)
        let run = "kontakte-\(UUID().uuidString)"
        try await h.call("contacts.contact.list", ["book": .string(id)], run: run)
        #expect(h.registry.runState(id: run, channel: .cli).hasReadUntrusted)
    }

    @Test func theStudioOpensWithAContact() async throws {
        let id = try await addressBook()
        let made = try await h.call("contacts.contact.add", ["book": .string(id), "name": .string(unique("Studio Beispiel"))])
        let contact = try #require(made["id"]?.stringValue)
        try await h.call("contacts.studio.open", ["contact": .string(contact)])
        #expect(h.app.contactsStudioOpen)
        #expect(h.app.openAddressBookID?.uuidString == id)
        #expect(h.app.contactsStudioCommand?.contact?.uuidString == contact)
        h.app.contactsStudioCommand = nil
        h.app.closeContactsStudio()
    }
}
}
