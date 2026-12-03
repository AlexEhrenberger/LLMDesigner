import Foundation

/// What an action or another studio wants the calendar to show.
struct CalendarStudioCommand: Equatable {
    var mode: CalendarViewMode?
    var day: CalendarDay?
    /// An event whose editor opens.
    var event: UUID?
}

enum CalendarViewMode: String, CaseIterable, Identifiable {
    case month = "monat", week = "woche", list = "liste"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .month: "Monat"
        case .week: "Woche"
        case .list: "Liste"
        }
    }

    var symbol: String {
        switch self {
        case .month: "calendar"
        case .week: "calendar.day.timeline.left"
        case .list: "list.bullet"
        }
    }
}

/// Keys in the library's settings. Which calendar is open, and how it is shown, belong to the library.
enum CalendarSettings {
    static let openKey = "calendarOpen"
    static let birthdaysKey = "calendarBirthdays"
    static let allKey = "calendarShowsAll"
    static let modeKey = "calendarMode"
}

/// What an `.ics` import did.
struct CalendarImportSummary: Sendable {
    var calendarID: UUID
    var added = 0
    var updated = 0
    var unchanged = 0

    var message: String {
        var parts = ["\(added) \(added == 1 ? "Termin" : "Termine") übernommen"]
        if updated > 0 { parts.append("\(updated) aktualisiert") }
        if unchanged > 0 { parts.append("\(unchanged) schon vorhanden") }
        return parts.joined(separator: " · ")
    }
}

/// "Kalender", "Kalender 2" … a name no other collection of the kind has.
func uniqueCollectionName(_ base: String, taken: [String]) -> String {
    let base = base.trimmingCharacters(in: .whitespacesAndNewlines)
    let names = Set(taken.map { $0.lowercased() })
    guard names.contains(base.lowercased()) else { return base }
    var number = 2
    while names.contains("\(base) \(number)".lowercased()) { number += 1 }
    return "\(base) \(number)"
}

extension AppModel {
    // MARK: Calendars

    /// In the order they were made: the first calendar stays at the top of the sidebar.
    var calendarList: [CalendarBook] {
        calendars.records.sorted { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id.uuidString < $1.id.uuidString }
    }

    func calendarBook(_ id: UUID) -> CalendarBook? {
        calendars.record(id)
    }

    /// The calendar new events and actions without a calendar go to: the one open last, else the first.
    var currentCalendar: CalendarBook? {
        if let id = openCalendarID, let book = calendars.record(id) { return book }
        return calendarList.first
    }

    /// Opens the calendar studio; without any calendar it starts one.
    func openCalendarStudio(_ command: CalendarStudioCommand? = nil, calendar: UUID? = nil) {
        closeDocument()
        showChats()
        calendars.loadIfNeeded()
        addressBooks.loadIfNeeded()
        if let calendar, calendars.record(calendar) != nil {
            openCalendarID = calendar
        } else if let current = currentCalendar {
            openCalendarID = current.id
        } else {
            openCalendarID = newCalendar(open: false).id
        }
        if let command { calendarStudioCommand = command }
        calendarStudioOpen = true
    }

    func closeCalendarStudio() {
        calendars.saveAll()
        calendarStudioOpen = false
    }

    /// From the sidebar: the calendar opens in the calendar studio.
    func selectCalendar(fromSidebar id: UUID) {
        guard !(calendarStudioOpen && openCalendarID == id) else { return }
        openCalendarStudio(calendar: id)
    }

    /// A new calendar in a colour no other one has yet.
    @discardableResult
    func newCalendar(name: String = CalendarBook.defaultName, symbol: String = CalendarBook.defaultSymbol, color: FolderColor? = nil, open: Bool = true) -> CalendarBook {
        calendars.loadIfNeeded()
        let used = Set(calendars.records.map(\.color))
        let book = CalendarBook(name: uniqueCollectionName(name.isEmpty ? CalendarBook.defaultName : name, taken: calendars.records.map(\.displayName)),
                                symbol: symbol, color: color ?? FolderColor.allCases.first { !used.contains($0) } ?? .blue)
        calendars.add(book)
        if open { openCalendarStudio(calendar: book.id) }
        return book
    }

    func renameCalendar(_ id: UUID, to name: String, undo: UndoManager? = nil) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        calendars.change(id, "Kalender umbenennen", undo: undo) { $0.name = name }
    }

    /// The calendar's file goes to the Trash; ⌘Z brings it back.
    func deleteCalendar(_ id: UUID, undo: UndoManager? = nil) {
        guard calendars.record(id) != nil else { return }
        if openCalendarID == id { openCalendarID = calendarList.first { $0.id != id }?.id }
        calendars.delete(id, label: "Kalender löschen", undo: undo)
    }

    // MARK: Events

    @discardableResult
    func addCalendarEvent(_ event: CalendarEvent, to calendarID: UUID, undo: UndoManager? = nil) -> CalendarEvent {
        var event = event
        event.normalize()
        event.createdAt = Date()
        event.updatedAt = event.createdAt
        let made = event
        calendars.change(calendarID, "Termin anlegen", undo: undo) { $0.events.append(made) }
        return made
    }

    /// Writes an event back. With `moveTo` it changes to another calendar as well.
    func updateCalendarEvent(_ event: CalendarEvent, in calendarID: UUID, moveTo target: UUID? = nil, undo: UndoManager? = nil) {
        var event = event
        event.normalize()
        guard let book = calendars.record(calendarID), let old = book.event(event.id) else { return }
        guard old != event || (target != nil && target != calendarID) else { return }
        event.updatedAt = Date()
        let changed = event
        if let target, target != calendarID, calendars.record(target) != nil {
            // Two files change; the undo manager groups both registrations of this one event loop pass.
            calendars.change(calendarID, "Termin verschieben", undo: undo) { $0.events.removeAll { $0.id == changed.id } }
            calendars.change(target, "Termin verschieben", undo: undo) { $0.events.append(changed) }
        } else {
            calendars.change(calendarID, "Termin ändern", undo: undo) { book in
                if let index = book.events.firstIndex(where: { $0.id == changed.id }) { book.events[index] = changed }
            }
        }
    }

    /// Removes an event, or with `occurrence` only that day of a series.
    func deleteCalendarEvent(_ id: UUID, in calendarID: UUID, occurrence: CalendarDay? = nil, undo: UndoManager? = nil) {
        guard let event = calendarBook(calendarID)?.event(id) else { return }
        let single = occurrence != nil && event.recurrence != nil
        calendars.change(calendarID, single ? "Vorkommen löschen" : "Termin löschen", undo: undo) { book in
            guard let index = book.events.firstIndex(where: { $0.id == id }) else { return }
            if single, let occurrence, var rule = book.events[index].recurrence {
                rule.exceptions = Array(Set(rule.exceptions + [occurrence])).sorted()
                book.events[index].recurrence = rule
                book.events[index].updatedAt = Date()
            } else {
                book.events.remove(at: index)
            }
        }
    }

    /// Takes one occurrence out of its series as an event of its own, so it can be changed alone. Returns the new event.
    @discardableResult
    func detachCalendarOccurrence(_ id: UUID, in calendarID: UUID, day: CalendarDay, undo: UndoManager? = nil) -> CalendarEvent? {
        guard let event = calendarBook(calendarID)?.event(id), event.recurrence != nil else { return nil }
        var single = event
        single.id = UUID()
        single.recurrence = nil
        let shift = event.start.days(to: day)
        single.start = day
        single.end = event.end.adding(days: shift)
        single.uid = nil
        single.createdAt = Date()
        single.updatedAt = single.createdAt
        let made = single
        calendars.change(calendarID, "Vorkommen ändern", undo: undo) { book in
            guard let index = book.events.firstIndex(where: { $0.id == id }), var rule = book.events[index].recurrence else { return }
            rule.exceptions = Array(Set(rule.exceptions + [day])).sorted()
            book.events[index].recurrence = rule
            book.events.append(made)
        }
        return made
    }

    /// Finds an event in any calendar.
    func findCalendarEvent(_ id: UUID) -> (calendar: CalendarBook, event: CalendarEvent)? {
        for book in calendarList {
            if let event = book.event(id) { return (book, event) }
        }
        return nil
    }

    // MARK: Occurrences

    /// The occurrences in a range: of the given calendars (all when nil) and, if asked, the birthdays from the
    /// address books.
    func calendarOccurrences(from lower: CalendarDay, to upper: CalendarDay, calendars ids: Set<UUID>? = nil, birthdays: Bool = false,
                             query: String = "") -> [CalendarOccurrence] {
        var result: [CalendarOccurrence] = []
        for book in calendarList where ids?.contains(book.id) ?? true {
            for event in book.events where event.matches(query) {
                for day in event.occurrenceStarts(from: lower, to: upper) {
                    result.append(CalendarOccurrence(event: event, day: day, calendarID: book.id, calendarName: book.displayName, color: book.color))
                }
            }
        }
        if birthdays {
            result += birthdayOccurrences(from: lower, to: upper).filter { $0.event.matches(query) }
        }
        return result.sorted(by: CalendarOccurrence.ordered)
    }

    /// Birthdays of all contacts as all-day occurrences; they live in the address books, not in a calendar.
    func birthdayOccurrences(from lower: CalendarDay, to upper: CalendarDay) -> [CalendarOccurrence] {
        guard lower <= upper else { return [] }
        addressBooks.loadIfNeeded()
        var result: [CalendarOccurrence] = []
        for book in addressBookList {
            for contact in book.contacts {
                guard let birthday = contact.birthday else { continue }
                for year in lower.year...upper.year {
                    if let born = birthday.year, year < born { continue }
                    let day = birthday.day(in: year)
                    guard lower <= day, day <= upper else { continue }
                    let age = birthday.age(on: day)
                    let title = "Geburtstag " + contact.displayName + (age.map { $0 > 0 ? " (\($0))" : "" } ?? "")
                    // The contact's id keeps the occurrence the same from one drawing to the next.
                    let event = CalendarEvent(id: contact.id, title: title, start: CalendarTime(day: day))
                    result.append(CalendarOccurrence(event: event, day: day, calendarID: nil, calendarName: book.displayName, color: book.color,
                                                     kind: .birthday(contact: contact.id, book: book.id, age: age)))
                }
            }
        }
        return result
    }

    // MARK: Import and export

    /// Reads an `.ics` file into a calendar (the open one, or a new one named after the file's calendar). Events with
    /// a UID already there are updated, not doubled.
    @discardableResult
    func importCalendarFile(_ data: Data, into calendarID: UUID? = nil, undo: UndoManager? = nil) throws -> CalendarImportSummary {
        guard let text = ContentLines.text(data) else { throw ICalendar.Problem.noCalendar }
        let parsed = try ICalendar.parse(text)
        calendars.loadIfNeeded()
        let target = calendarID.flatMap { calendars.record($0)?.id } ?? currentCalendar?.id ?? newCalendar(name: parsed.name ?? CalendarBook.defaultName, open: false).id
        var summary = CalendarImportSummary(calendarID: target)
        calendars.change(target, "Kalender importieren", undo: undo) { book in
            for incoming in parsed.events {
                let index = book.events.firstIndex { existing in
                    if let uid = incoming.uid { return existing.uid == uid }
                    return existing.uid == nil && existing.title == incoming.title && existing.startTime == incoming.startTime
                }
                guard let index else {
                    var event = incoming
                    event.createdAt = Date()
                    event.updatedAt = event.createdAt
                    book.events.append(event)
                    summary.added += 1
                    continue
                }
                var event = incoming
                event.id = book.events[index].id
                event.createdAt = book.events[index].createdAt
                event.updatedAt = book.events[index].updatedAt
                if event == book.events[index] {
                    summary.unchanged += 1
                } else {
                    event.updatedAt = Date()
                    book.events[index] = event
                    summary.updated += 1
                }
            }
        }
        return summary
    }

    /// A calendar as an `.ics` file and a file name for it.
    func exportCalendarFile(_ id: UUID) -> (text: String, fileName: String)? {
        guard let book = calendarBook(id) else { return nil }
        return (ICalendar.write(book), book.displayName)
    }
}
