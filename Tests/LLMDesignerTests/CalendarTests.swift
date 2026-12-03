import Testing
import Foundation
@testable import LLMDesigner

/// The calendar without the registry: times, repetitions, the week's columns, iCalendar files and storage. Nothing here
/// touches the shared model.
@Suite("Kalender")
struct CalendarTests {
    private func day(_ text: String) -> CalendarDay { CalendarDay(text)! }

    private func event(_ title: String = "Termin", start: String, time: Int? = nil, end: String? = nil, endTime: Int? = nil,
                       rule: CalendarRecurrence? = nil) -> CalendarEvent {
        CalendarEvent(title: title, start: CalendarTime(day: day(start), minute: time),
                      end: end.map { CalendarTime(day: day($0), minute: endTime) } ?? (time == nil ? CalendarTime(day: day(start)) : nil),
                      recurrence: rule)
    }

    @Test func clockTimesAreReadAsPeopleWriteThem() {
        let cases: [(String, Int?)] = [("9:30", 570), ("09.30", 570), ("9 Uhr", 540), ("930", 570), ("18", 1080), ("24", 1440), ("25:00", nil), ("halb neun", nil)]
        for (text, minute) in cases {
            #expect(CalendarClock.minute(text) == minute, "\(text)")
        }
        #expect(CalendarClock.text(570) == "09:30")
        #expect(CalendarTime("2031-03-10T09:30") == CalendarTime(day: day("2031-03-10"), minute: 570))
        #expect(CalendarTime("2031-03-10")?.minute == nil)
        #expect(day("2031-03-10").weekday == 1, "Montag")
        #expect(day("2032-02-29").weekday == 7, "Sonntag")
        #expect(day("2031-03-10").longGerman == "Montag, 10. März 2031")
    }

    @Test func eventsArePutRight() {
        var late = event(start: "2031-03-10", time: 23 * 60, end: "2031-03-10", endTime: 1440)
        late.normalize()
        #expect(late.end == day("2031-03-11") && late.endMinute == 0, "24:00 ist 00:00 des nächsten Tages")
        #expect(late.lastDay == day("2031-03-10"), "bis Mitternacht reicht nicht in den nächsten Tag")
        #expect(late.duration == 60)

        var backwards = event(start: "2031-03-10", time: 600, end: "2031-03-09", endTime: 540)
        backwards.normalize()
        #expect(backwards.endTime == CalendarTime(day: day("2031-03-10"), minute: 660), "ein Ende vor dem Beginn wird eine Stunde")

        let holiday = event(start: "2031-07-01", end: "2031-07-14")
        #expect(holiday.isAllDay && holiday.span == 13)
        #expect(holiday.timeText == "01.07. – 14.07.")
        #expect(event(start: "2031-03-10", time: 570).timeText == "09:30–10:30", "ohne Ende eine Stunde")
    }

    @Test func weeklySeriesFollowTheirWeekdaysIntervalAndCount() {
        // Every second week on Monday and Wednesday, six times, without the Wednesday of the first week.
        let rule = CalendarRecurrence(frequency: .weekly, interval: 2, weekdays: [1, 3], count: 6, exceptions: [day("2031-03-12")])
        let series = event(start: "2031-03-10", time: 600, rule: rule)
        let days = series.occurrenceStarts(from: day("2031-01-01"), to: day("2031-12-31"))
        #expect(days.map(\.iso) == ["2031-03-10", "2031-03-24", "2031-03-26", "2031-04-07", "2031-04-09"],
                "die Ausnahme zählt mit, erscheint aber nicht")
        #expect(series.occurs(on: day("2031-03-24")))
        #expect(!series.occurs(on: day("2031-03-17")))
        #expect(series.nextOccurrence(from: day("2031-03-25")) == day("2031-03-26"))
        #expect(rule.summary.hasPrefix("Alle 2 Wochen (Mo, Mi)"))
    }

    @Test func monthsWithoutTheDayAndLeapDaysAreSkipped() {
        let monthly = event(start: "2031-01-31", rule: CalendarRecurrence(frequency: .monthly))
        let days = monthly.occurrenceStarts(from: day("2031-01-01"), to: day("2031-06-30")).map(\.iso)
        #expect(days == ["2031-01-31", "2031-03-31", "2031-05-31"])

        let leap = event(start: "2032-02-29", rule: CalendarRecurrence(frequency: .yearly))
        #expect(leap.occurrenceStarts(from: day("2032-01-01"), to: day("2040-12-31")).map(\.year) == [2032, 2036, 2040])

        let until = event(start: "2031-03-10", time: 480, rule: CalendarRecurrence(frequency: .daily, until: day("2031-03-12")))
        #expect(until.occurrenceStarts(from: day("2031-03-01"), to: day("2031-03-31")).count == 3)
    }

    @Test func longSeriesJumpAheadAndLongEventsReachIntoTheRange() {
        // A daily event since 1990 finds its days in 2031 without walking forty years, and keeps its rhythm.
        let old = event(start: "1990-01-01", time: 420, rule: CalendarRecurrence(frequency: .daily, interval: 3))
        let days = old.occurrenceStarts(from: day("2031-03-10"), to: day("2031-03-20"))
        #expect(!days.isEmpty)
        #expect(days.allSatisfy { day("1990-01-01").days(to: $0) % 3 == 0 })
        #expect(days.first.map { day("2031-03-10").days(to: $0) < 3 } == true)

        // A week of holiday that began before the range still shows in it.
        let holiday = event(start: "2031-03-05", end: "2031-03-12")
        #expect(holiday.occurrenceStarts(from: day("2031-03-10"), to: day("2031-03-16")) == [day("2031-03-05")])
        let yearly = event(start: "2030-12-28", end: "2031-01-03", rule: CalendarRecurrence(frequency: .yearly))
        #expect(yearly.occurrenceStarts(from: day("2032-01-01"), to: day("2032-01-31")) == [day("2031-12-28")])
    }

    @Test func overlappingEventsShareTheDayInColumns() {
        let monday = day("2031-03-10")
        func occurrence(_ title: String, _ from: Int, _ to: Int) -> CalendarOccurrence {
            let item = event(title, start: "2031-03-10", time: from, end: "2031-03-10", endTime: to)
            return CalendarOccurrence(event: item, day: monday, calendarID: nil, calendarName: "Test", color: .blue)
        }
        let slots = CalendarDayLayout.slots([occurrence("A", 540, 660), occurrence("B", 600, 690), occurrence("C", 660, 720), occurrence("D", 780, 840)], on: monday)
        let byTitle = Dictionary(uniqueKeysWithValues: slots.map { ($0.occurrence.event.title, $0) })
        #expect(byTitle["A"]?.column == 0 && byTitle["B"]?.column == 1 && byTitle["C"]?.column == 0)
        #expect(byTitle["A"]?.columns == 2 && byTitle["C"]?.columns == 2, "A, B und C überschneiden sich als Gruppe")
        #expect(byTitle["D"]?.columns == 1 && byTitle["D"]?.column == 0)
        let allDay = CalendarOccurrence(event: event(start: "2031-03-10"), day: monday, calendarID: nil, calendarName: "Test", color: .blue)
        #expect(CalendarDayLayout.slots([allDay], on: monday).isEmpty, "ganztägige stehen über dem Raster")
    }

    @Test func iCalendarFilesAreRead() throws {
        let text = """
        BEGIN:VCALENDAR\r
        VERSION:2.0\r
        X-WR-CALNAME:Beispielkalender\r
        BEGIN:VEVENT\r
        UID:serie-1\r
        DTSTART:20310310T093000\r
        DTEND:20310310T101500\r
        SUMMARY:Teamrunde\\, wöchentlich\r
        LOCATION:Raum 2\r
        DESCRIPTION:Erste Zeile\\nzweite Zeile mit einer sehr langen Beschreibung, die über mehrere Zeilen gefaltet \r
         wird\r
        RRULE:FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20310430T235959Z\r
        EXDATE:20310312T093000\r
        BEGIN:VALARM\r
        SUMMARY:Erinnerung\r
        END:VALARM\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:serie-1\r
        RECURRENCE-ID:20310317T093000\r
        DTSTART:20310317T140000\r
        DTEND:20310317T150000\r
        SUMMARY:Teamrunde (verschoben)\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:urlaub\r
        DTSTART;VALUE=DATE:20310701\r
        DTEND;VALUE=DATE:20310715\r
        SUMMARY:Urlaub\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:abgesagt\r
        STATUS:CANCELLED\r
        DTSTART:20310311T080000\r
        SUMMARY:Fällt aus\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:utc\r
        DTSTART:20310311T080000Z\r
        DURATION:PT1H30M\r
        SUMMARY:Anruf\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let parsed = try ICalendar.parse(text)
        #expect(parsed.name == "Beispielkalender")
        #expect(parsed.events.count == 4, "die Absage fehlt, die Erinnerung ist kein Termin")
        let series = try #require(parsed.events.first { $0.uid == "serie-1" })
        #expect(series.title == "Teamrunde, wöchentlich")
        #expect(series.notes == "Erste Zeile\nzweite Zeile mit einer sehr langen Beschreibung, die über mehrere Zeilen gefaltet wird")
        #expect(series.startTime == CalendarTime(day: day("2031-03-10"), minute: 570))
        #expect(series.duration == 45)
        #expect(series.recurrence?.weekdays == [1, 3])
        #expect(series.recurrence?.exceptions == [day("2031-03-12"), day("2031-03-17")], "die verschobene Montagsrunde fehlt in der Serie")
        #expect(series.source == .ics)
        let moved = try #require(parsed.events.first { $0.title == "Teamrunde (verschoben)" })
        #expect(moved.uid == "serie-1/2031-03-17", "eine eigene UID, damit ein erneuter Import sie nicht mit der Serie verwechselt")
        #expect(moved.startMinute == 840)
        let holiday = try #require(parsed.events.first { $0.uid == "urlaub" })
        #expect(holiday.isAllDay && holiday.lastDay == day("2031-07-14"), "DTEND ganztägig ist der Tag danach")
        let call = try #require(parsed.events.first { $0.uid == "utc" })
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let expected = CalendarTime(date: utc.date(from: DateComponents(year: 2031, month: 3, day: 11, hour: 8))!)
        #expect(call.startTime == expected, "UTC wird zur Ortszeit")
        #expect(call.duration == 90)

        #expect(throws: ICalendar.Problem.self) { try ICalendar.parse("BEGIN:VCARD\nFN:Kein Kalender\nEND:VCARD") }
    }

    @Test func iCalendarFilesAreWrittenAndReadBack() throws {
        var book = CalendarBook(name: "Beispiel; mit Komma, und Strichpunkt")
        let series = event("Lauftreff, Park", start: "2031-03-10", time: 1110, end: "2031-03-10", endTime: 1200,
                           rule: CalendarRecurrence(frequency: .weekly, interval: 2, weekdays: [1, 4], until: day("2031-06-30"), exceptions: [day("2031-03-24")]))
        var holiday = event("Urlaub", start: "2031-07-01", end: "2031-07-14")
        holiday.notes = "Zeile 1\nZeile 2"
        book.events = [series, holiday]
        let text = ICalendar.write(book, now: Date(timeIntervalSince1970: 0))
        #expect(text.contains("\r\n"), "Zeilenenden nach RFC 5545")
        #expect(text.contains("DTSTART;VALUE=DATE:20310701"))
        #expect(text.contains("DTEND;VALUE=DATE:20310715"))
        #expect(text.contains("RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH;UNTIL=20310630"))
        #expect(text.split(separator: "\r\n").allSatisfy { $0.utf8.count <= 75 }, "lange Zeilen werden gefaltet")

        let back = try ICalendar.parse(text)
        #expect(back.name == book.name)
        let readSeries = try #require(back.events.first { $0.title == "Lauftreff, Park" })
        #expect(readSeries.startTime == series.startTime && readSeries.endTime == series.endTime)
        #expect(readSeries.recurrence?.frequency == .weekly && readSeries.recurrence?.interval == 2)
        #expect(readSeries.recurrence?.weekdays == [1, 4])
        #expect(readSeries.recurrence?.until == day("2031-06-30"))
        #expect(readSeries.recurrence?.exceptions == [day("2031-03-24")])
        #expect(readSeries.uid == "\(series.id.uuidString)@llmdesigner")
        let readHoliday = try #require(back.events.first { $0.title == "Urlaub" })
        #expect(readHoliday.isAllDay && readHoliday.start == day("2031-07-01") && readHoliday.lastDay == day("2031-07-14"))
        #expect(readHoliday.notes == "Zeile 1\nZeile 2")
    }

    @Test func textIsReadInTheEncodingItCameIn() {
        let latin1 = "SUMMARY:Bäckerei".data(using: .isoLatin1)!
        #expect(ContentLines.text(latin1) == "SUMMARY:Bäckerei")
        let bom = Data([0xEF, 0xBB, 0xBF]) + Data("SUMMARY:Übung".utf8)
        #expect(ContentLines.text(bom) == "SUMMARY:Übung")
        #expect(ContentLines.unfold("A:eins\r\n zwei\r\nB:drei") == ["A:einszwei", "B:drei"])
    }

    @Test func calendarsAreStoredWithGermanKeysAndForgiveBrokenEntries() throws {
        var book = CalendarBook(name: "Privat", color: .green)
        book.events = [event("Zahnarzt", start: "2031-03-10", time: 570, rule: CalendarRecurrence(frequency: .yearly, count: 3))]
        let data = try JSONEncoder().encode(book)
        let json = String(decoding: data, as: UTF8.self)
        for key in ["\"termine\"", "\"titel\"", "\"farbe\"", "\"wiederholung\"", "\"jaehrlich\"", "\"2031-03-10T09:30\""] {
            #expect(json.contains(key), "\(key)")
        }
        let back = try JSONDecoder().decode(CalendarBook.self, from: data)
        #expect(back == book)

        // One broken event costs that event, not the calendar.
        let broken = """
        {"id":"\(UUID().uuidString)","name":"Kaputt","termine":[{"titel":"ohne Start"},{"id":"\(UUID().uuidString)","titel":"Gut","start":"2031-03-10"},42]}
        """
        let read = try JSONDecoder().decode(CalendarBook.self, from: Data(broken.utf8))
        #expect(read.events.map(\.title) == ["Gut"])
        #expect(read.color == .blue, "ohne Farbe die Vorgabe")
    }
}
