import Testing
import Foundation
import LLMDProtocol
@testable import LLMDesigner

extension ActionSuites {
/// Every calendar action through the registry. The model is shared by the whole test run, so each test makes a
/// calendar of its own and names it in every call.
@MainActor
@Suite("Kalender: Actions", .serialized)
struct CalendarActionTests {
    let h = ActionHarness()

    private func unique(_ name: String) -> String { "\(name) \(UUID().uuidString.prefix(6))" }

    /// A calendar of this test; its id goes into every call.
    private func calendar(_ name: String = "Testkalender") async throws -> String {
        let made = try await h.call("calendar.calendars.create", ["name": .string(unique(name))])
        return try #require(made["id"]?.stringValue)
    }

    private func book(_ id: String) -> CalendarBook? { h.app.calendarBook(UUID(uuidString: id)!) }

    @Test func calendarsAreCreatedChangedAndDeleted() async throws {
        let name = unique("Arbeit")
        let made = try await h.call("calendar.calendars.create", ["name": .string(name), "color": "orange", "symbol": "briefcase"])
        let id = try #require(made["id"]?.stringValue)
        #expect(book(id)?.color == .orange && book(id)?.symbol == "briefcase")
        let list = try await h.call("calendar.calendars.list")
        #expect(list["calendars"]?.arrayValue?.contains { $0["id"]?.stringValue == id && $0["name"]?.stringValue == name } == true)

        try await h.call("calendar.calendars.update", ["calendar": .string(id), "name": "Büro", "color": "teal"])
        #expect(book(id)?.name == "Büro" && book(id)?.color == .teal)
        try await h.call("writer.edit.undo")
        #expect(book(id)?.name == name)
        #expect(await h.errorCode("calendar.calendars.update", ["calendar": .string(id), "symbol": "kein.symbol"]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("calendar.calendars.create", ["name": "  "]) == RPCError.invalidParamsCode)

        try await h.call("calendar.calendars.delete", ["calendar": .string(id)])
        #expect(book(id) == nil)
        try await h.call("writer.edit.undo")
        #expect(book(id) != nil)
        #expect(await h.errorCode("calendar.calendars.delete", ["calendar": "Kein solcher Kalender"]) == RPCError.notFoundCode)
    }

    @Test func eventsAreAddedListedChangedAndDeleted() async throws {
        let calendar = try await calendar()
        let title = unique("Zahnarzt")
        let made = try await h.call("calendar.event.add", ["calendar": .string(calendar), "title": .string(title), "date": "2031-03-10", "time": "9:30",
                                                           "duration": 45, "location": "Praxis Beispiel", "notes": "Karte mitnehmen"])
        let id = try #require(made["id"]?.stringValue)
        #expect(made["start"] == "2031-03-10T09:30")
        #expect(made["end"] == "2031-03-10T10:15")
        #expect(made["time"] == "09:30–10:15")
        #expect(made["source"] == "manuell")

        let listed = try await h.call("calendar.events.list", ["calendar": .string(calendar), "from": "2031-03-01", "to": "2031-03-31"])
        #expect(listed["count"] == 1)
        let first = listed["occurrences"]?.arrayValue?.first
        #expect(first?["title"]?.stringValue == title)
        #expect(first?["weekday"] == "Montag")
        #expect(first?["location"] == "Praxis Beispiel")
        let week = try await h.call("calendar.events.list", ["calendar": .string(calendar), "period": "woche", "date": "2031-03-12"])
        #expect(week["from"] == "2031-03-10" && week["to"] == "2031-03-16")
        #expect(week["count"] == 1)
        let found = try await h.call("calendar.events.list", ["from": "2031-03-01", "to": "2031-03-31", "query": .string(title)])
        #expect(found["count"] == 1, "die Suche geht durch alle Kalender")

        let read = try await h.call("calendar.event.read", ["event": .string(title)])
        #expect(read["notes"] == "Karte mitnehmen")
        #expect(read["calendarID"]?.stringValue == calendar)

        let moved = try await h.call("calendar.event.update", ["event": .string(id), "date": "2031-03-11", "time": "14:00"])
        #expect(moved["start"] == "2031-03-11T14:00")
        #expect(moved["end"] == "2031-03-11T14:45", "die Länge bleibt")
        try await h.call("writer.edit.undo")
        #expect(book(calendar)?.events.first?.startTime == CalendarTime("2031-03-10T09:30"))
        #expect(await h.errorCode("calendar.event.update", ["event": .string(id), "endTime": "08:00"]) == RPCError.invalidParamsCode, "Ende vor Beginn")

        let allDay = try await h.call("calendar.event.update", ["event": .string(id), "allDay": true, "endDate": "2031-03-12"])
        #expect(allDay["allDay"] == true)
        #expect(allDay["time"] == "10.03. – 12.03.")

        try await h.call("calendar.event.delete", ["event": .string(id)])
        #expect(book(calendar)?.events.isEmpty == true)
        try await h.call("writer.edit.undo")
        #expect(book(calendar)?.events.count == 1)
        #expect(await h.errorCode("calendar.event.add", ["calendar": .string(calendar), "title": "Ohne Tag", "date": "32.13.2031"]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("calendar.event.add", ["calendar": .string(calendar), "title": "Ohne Beginn", "date": "2031-03-10", "endTime": "10:00"]) == RPCError.invalidParamsCode)
        #expect(await h.errorCode("calendar.event.read", ["event": "kein-solcher-termin"]) == RPCError.notFoundCode)
    }

    @Test func seriesAreExpandedAndSingleDaysTakenOut() async throws {
        let calendar = try await calendar()
        let title = unique("Lauftreff")
        let made = try await h.call("calendar.event.add", ["calendar": .string(calendar), "title": .string(title), "date": "2031-03-10", "time": "18:30",
                                                           "endTime": "19:30", "repeat": "woechentlich", "weekdays": ["mo", "do"], "count": 6])
        let id = try #require(made["id"]?.stringValue)
        #expect(made["repeats"]?.stringValue?.hasPrefix("Wöchentlich (Mo, Do)") == true)
        let all = try await h.call("calendar.events.list", ["calendar": .string(calendar), "from": "2031-03-01", "to": "2031-04-30"])
        #expect(all["occurrences"]?.arrayValue?.compactMap { $0["day"]?.stringValue } == ["2031-03-10", "2031-03-13", "2031-03-17", "2031-03-20", "2031-03-24", "2031-03-27"])

        // One Thursday later: only that day changes, the series keeps the others.
        let single = try await h.call("calendar.event.update", ["event": .string(id), "occurrence": "2031-03-13", "time": "19:00"])
        #expect(single["start"] == "2031-03-13T19:00")
        #expect(single["repeats"] == nil)
        #expect(single["id"]?.stringValue != id)
        #expect(book(calendar)?.event(UUID(uuidString: id)!)?.recurrence?.exceptions == [CalendarDay("2031-03-13")!])
        #expect(await h.errorCode("calendar.event.update", ["event": .string(id), "occurrence": "2031-03-14", "time": "19:00"]) == RPCError.invalidTargetCode,
                "am Freitag beginnt kein Vorkommen")

        try await h.call("calendar.event.delete", ["event": .string(id), "occurrence": "2031-03-17"])
        let after = try await h.call("calendar.events.list", ["calendar": .string(calendar), "from": "2031-03-01", "to": "2031-04-30"])
        let days = after["occurrences"]?.arrayValue?.compactMap { $0["day"]?.stringValue } ?? []
        #expect(!days.contains("2031-03-17"))
        #expect(days.filter { $0 == "2031-03-13" }.count == 1, "der herausgelöste Donnerstag steht einmal da")

        try await h.call("calendar.event.update", ["event": .string(id), "repeat": "nie"])
        #expect(book(calendar)?.event(UUID(uuidString: id)!)?.recurrence == nil)
        #expect(await h.errorCode("calendar.event.add", ["calendar": .string(calendar), "title": "x", "date": "2031-03-10", "count": 3]) == RPCError.invalidParamsCode,
                "count ohne repeat")
        #expect(await h.errorCode("calendar.event.add", ["calendar": .string(calendar), "title": "x", "date": "2031-03-10", "repeat": "stuendlich"]) == RPCError.invalidParamsCode)
    }

    @Test func freeTimesLieBetweenTheEvents() async throws {
        let calendar = try await calendar()
        try await h.call("calendar.event.add", ["calendar": .string(calendar), "title": "Besprechung", "date": "2031-03-10", "time": "10:00", "endTime": "11:00"])
        try await h.call("calendar.event.add", ["calendar": .string(calendar), "title": "Mittag", "date": "2031-03-10", "time": "11:45", "endTime": "12:30"])
        let free = try await h.call("calendar.free", ["calendar": .string(calendar), "date": "2031-03-10", "days": 1, "dayStart": "09:00", "dayEnd": "13:00", "minutes": 30])
        let slots = free["free"]?.arrayValue?.map { "\($0["from"]?.stringValue ?? "")–\($0["to"]?.stringValue ?? "")" }
        #expect(slots == ["09:00–10:00", "11:00–11:45", "12:30–13:00"])
        let long = try await h.call("calendar.free", ["calendar": .string(calendar), "date": "2031-03-10", "days": 1, "dayStart": "09:00", "dayEnd": "13:00", "minutes": 50])
        #expect(long["free"]?.arrayValue?.count == 1)
        let weekend = try await h.call("calendar.free", ["calendar": .string(calendar), "date": "2031-03-15", "days": 2])
        #expect(weekend["free"]?.arrayValue?.isEmpty == true, "ohne weekends kein Samstag und Sonntag")
        #expect(await h.errorCode("calendar.free", ["dayStart": "18:00", "dayEnd": "08:00"]) == RPCError.invalidParamsCode)
    }

    @Test func iCalendarFilesComeInOnceAndGoOut() async throws {
        let calendar = try await calendar()
        let uid = "beispiel-\(UUID().uuidString)"
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:\(uid)
        DTSTART;VALUE=DATE:20311224
        DTEND;VALUE=DATE:20311227
        SUMMARY:Feiertage
        END:VEVENT
        END:VCALENDAR
        """
        let first = try await h.call("calendar.import.ics", ["text": .string(ics), "calendar": .string(calendar)])
        #expect(first["message"]?.stringValue?.hasPrefix("1 Termin übernommen") == true)
        let again = try await h.call("calendar.import.ics", ["text": .string(ics), "calendar": .string(calendar)])
        #expect(again["message"]?.stringValue?.contains("1 schon vorhanden") == true)
        #expect(book(calendar)?.events.count == 1)
        #expect(book(calendar)?.events.first?.lastDay == CalendarDay("2031-12-26"))
        #expect(await h.errorCode("calendar.import.ics", ["text": "kein Kalender", "calendar": .string(calendar)]) == RPCError.invalidTargetCode)
        // The second import changed nothing and left nothing to take back: one step undoes the first.
        try await h.call("writer.edit.undo")
        #expect(book(calendar)?.events.isEmpty == true)

        try await h.call("calendar.import.ics", ["text": .string(ics), "calendar": .string(calendar)])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Kalender-\(UUID().uuidString.prefix(6)).ics")
        defer { try? FileManager.default.removeItem(at: file) }
        let written = try await h.call("calendar.export.ics", ["calendar": .string(calendar), "path": .string(file.path)])
        #expect(written["events"] == 1)
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("UID:\(uid)"))
        #expect(text.contains("SUMMARY:Feiertage"))
        #expect(await h.errorCode("calendar.export.ics", ["calendar": .string(calendar), "path": .string(file.path)]) == RPCError.invalidTargetCode, "die Datei gibt es schon")
    }

    @Test func filesAreOnlyReadWithConsentAndEventsAreClosedToMCP() async throws {
        let calendar = try await calendar()
        var asked: [ApprovalRequest] = []
        h.registry.approval.presenter = { request in
            asked.append(request)
            return false
        }
        #expect(await h.errorCode("calendar.import.ics", ["file": "/tmp/irgendwas.ics", "calendar": .string(calendar)], channel: .chat) == RPCError.deniedCode)
        h.registry.approval.presenter = { _ in true }
        #expect(asked.first?.action == "calendar.import.ics")
        #expect(asked.first?.target == "/tmp/irgendwas.ics")

        #expect(await h.errorCode("calendar.events.list", channel: .mcp) == RPCError.deniedCode)
        #expect(await h.errorCode("calendar.event.read", ["event": "x"], channel: .mcp) == RPCError.deniedCode)
        #expect(await h.errorCode("calendar.free", channel: .mcp) == RPCError.deniedCode)
        let list = try await h.call("calendar.calendars.list", channel: .mcp)
        #expect(list["calendars"]?.arrayValue?.isEmpty == false, "die Namen der Kalender sind nicht privat")
        for id in ["calendar.events.list", "calendar.event.read", "calendar.free"] {
            #expect(h.registry.descriptor(id)?.security.sensitive == true, "\(id): Termine sind private Daten")
        }
        #expect(h.registry.descriptor("calendar.import.ics")?.security.readsUntrusted == true)
        #expect(h.registry.descriptor("calendar.event.delete")?.kind == .destructive)
        #expect(h.registry.descriptor("calendar.calendars.delete")?.kind == .destructive)
        #expect(h.registry.descriptor("calendar.export.ics")?.security.effect == .outbound)

        // Imported events were written by someone else: reading them marks the run.
        try await h.call("calendar.import.ics", ["text": "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:fremd\nDTSTART:20310310T100000\nSUMMARY:Fremd\nEND:VEVENT\nEND:VCALENDAR",
                                                 "calendar": .string(calendar)], channel: .ui)
        let run = "kalender-\(UUID().uuidString)"
        try await h.call("calendar.events.list", ["calendar": .string(calendar), "from": "2031-03-10", "to": "2031-03-10"], run: run)
        #expect(h.registry.runState(id: run, channel: .cli).hasReadUntrusted)
    }

    @Test func theStudioOpensOnTheAskedDay() async throws {
        let calendar = try await calendar()
        let made = try await h.call("calendar.event.add", ["calendar": .string(calendar), "title": "Konzert", "date": "2031-05-02", "time": "20:00"])
        try await h.call("calendar.studio.open", ["event": .string(try #require(made["id"]?.stringValue)), "mode": "woche"])
        #expect(h.app.calendarStudioOpen)
        #expect(h.app.openCalendarID?.uuidString == calendar)
        #expect(h.app.calendarStudioCommand?.mode == .week)
        #expect(h.app.calendarStudioCommand?.day == CalendarDay("2031-05-02"))
        #expect(await h.errorCode("calendar.studio.open", ["mode": "jahr"]) == RPCError.invalidParamsCode)
        h.app.calendarStudioCommand = nil
        h.app.closeCalendarStudio()
    }
}
}
