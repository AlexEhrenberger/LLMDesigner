import Foundation
import LLMDProtocol

// The calendar's actions. Appointments say where the person will be and with whom: every action that shows an event
// reads private data (B), so MCP refuses them. Events from an imported .ics were written by someone else, so reading
// a calendar that has some counts as foreign too (A), and a run that did can't quietly go on to send anything.

extension ActionRegistry {
    func registerCalendarActions() {
        register(CalendarListAction.self)
        register(CalendarCreateAction.self)
        register(CalendarUpdateAction.self)
        register(CalendarDeleteAction.self)
        register(CalendarEventsListAction.self)
        register(CalendarEventReadAction.self)
        register(CalendarEventAddAction.self)
        register(CalendarEventUpdateAction.self)
        register(CalendarEventDeleteAction.self)
        register(CalendarFreeAction.self)
        register(CalendarImportAction.self)
        register(CalendarExportAction.self)
        register(CalendarStudioOpenAction.self)
    }
}

let calendarProperty: JSONSchema = .string("Kalender (ID oder Name); ohne Angabe der zuletzt geöffnete")
let calendarEventProperty: JSONSchema = .string("Termin (ID aus calendar.events.list oder eindeutiger Titel)")
let calendarDayProperty: JSONSchema = .string("Tag: 2026-12-04, 04.12.2026, heute, morgen oder übermorgen")
let calendarRangeProperties: [String: JSONSchema] = [
    "from": .string("Erster Tag (Vorgabe heute)"),
    "to": .string("Letzter Tag"),
    "days": .integer("Statt to: so viele Tage ab from (Vorgabe 14)", minimum: 1, maximum: 3_660),
    "period": .choice(["tag", "woche", "monat", "jahr"], "Statt from/to: der Tag, die Woche, der Monat oder das Jahr um date"),
    "date": .string("Ein Tag im Zeitraum von period; ohne period der erste Tag (Vorgabe heute)"),
]
let calendarEventProperties: [String: JSONSchema] = [
    "title": .string("Titel"),
    "date": calendarDayProperty,
    "time": .string("Beginn, z. B. 09:30; ohne Uhrzeit ganztägig"),
    "endTime": .string("Ende, z. B. 10:15"),
    "duration": .integer("Statt endTime: Dauer in Minuten", minimum: 0, maximum: 60 * 24 * 60),
    "endDate": .string("Letzter Tag (mehrtägig) oder Tag des Endes"),
    "allDay": .boolean("Ganztägig (ohne Uhrzeit)"),
    "location": .string("Ort"),
    "notes": .string("Notiz"),
    "repeat": .choice(["nie"] + CalendarRecurrence.Frequency.allCases.map(\.rawValue), "Wiederholung"),
    "interval": .integer("Alle wie viele Tage, Wochen, Monate oder Jahre (Vorgabe 1)", minimum: 1, maximum: 999),
    "weekdays": .array(of: .string(), "Wöchentlich an diesen Tagen: mo, di, mi, do, fr, sa, so"),
    "until": .string("Wiederholen bis zu diesem Tag"),
    "count": .integer("Statt until: so viele Male", minimum: 1, maximum: 10_000),
]

extension AppModel {
    /// A calendar by id or name; without one the calendar open last.
    func actionCalendar(_ reference: String?) throws -> CalendarBook {
        calendars.loadIfNeeded()
        guard let reference = reference?.trimmingCharacters(in: .whitespacesAndNewlines), !reference.isEmpty else {
            guard let current = currentCalendar else { throw RPCError.notFound("Es gibt noch keinen Kalender. Lege einen mit calendar.calendars.create an.") }
            return current
        }
        let list = calendarList
        if let id = UUID(uuidString: reference) {
            guard let book = calendars.record(id) else { throw RPCError.notFound("Kalender \(reference) gibt es nicht.") }
            return book
        }
        let found = list.filter { $0.displayName.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        if found.count == 1 { return found[0] }
        let partial = list.filter { $0.displayName.localizedCaseInsensitiveContains(reference) }
        if found.isEmpty, partial.count == 1 { return partial[0] }
        if found.count + partial.count > 1 {
            throw RPCError.ambiguous("„\(reference)“ passt auf mehrere Kalender; bitte die ID angeben.", candidates: (found.isEmpty ? partial : found).map(\.id.uuidString))
        }
        throw RPCError.notFound("Kein Kalender heißt „\(reference)“.")
    }

    /// The calendar a new event goes to: the one named, the one open last, or a new "Kalender" for the first event.
    func actionCalendarForWriting(_ reference: String?) throws -> CalendarBook {
        if reference?.trimmingCharacters(in: .whitespaces).isEmpty ?? true, currentCalendar == nil {
            return newCalendar(open: false)
        }
        return try actionCalendar(reference)
    }

    /// An event by id or title, in the named calendar or in all of them.
    func actionCalendarEvent(_ reference: String, calendar: String?) throws -> (calendar: CalendarBook, event: CalendarEvent) {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let books = try calendar.map { [try actionCalendar($0)] } ?? calendarList
        if let id = UUID(uuidString: reference) {
            for book in books { if let event = book.event(id) { return (book, event) } }
            throw RPCError.notFound("Termin \(reference) gibt es nicht.")
        }
        let all = books.flatMap { book in book.events.map { (calendar: book, event: $0) } }
        let found = all.filter { $0.event.title.localizedCaseInsensitiveCompare(reference) == .orderedSame }
        if found.count == 1 { return found[0] }
        let partial = all.filter { $0.event.title.localizedCaseInsensitiveContains(reference) }
        if found.isEmpty, partial.count == 1 { return partial[0] }
        if found.count + partial.count > 1 {
            throw RPCError.ambiguous("Mehrere Termine passen zu „\(reference)“. Bitte die ID aus calendar.events.list verwenden.",
                                     candidates: (found.isEmpty ? partial : found).prefix(20).map(\.event.id.uuidString))
        }
        throw RPCError.notFound("Kein Termin heißt „\(reference)“.")
    }
}

enum CalendarArgs {
    static func day(_ text: String?, _ name: String) throws -> CalendarDay? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if ["übermorgen", "uebermorgen"].contains(text.lowercased()) { return CalendarDay.today.adding(days: 2) }
        return try FinanceArgs.day(text, name)
    }

    static func minute(_ text: String?, _ name: String) throws -> Int? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        guard let minute = CalendarClock.minute(text) else { throw RPCError.invalidParams("„\(text)“ ist keine Uhrzeit für \(name). Erwartet: 09:30.") }
        return minute
    }

    static func weekdays(_ list: [String]?) throws -> [Int] {
        let names = ["mo": 1, "di": 2, "mi": 3, "do": 4, "fr": 5, "sa": 6, "so": 7, "mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6, "sun": 7]
        return try (list ?? []).flatMap { $0.split(separator: ",") }.map { item in
            let key = item.trimmingCharacters(in: .whitespaces).lowercased()
            if let number = Int(key), (1...7).contains(number) { return number }
            if let day = names[String(key.prefix(2))] ?? names[String(key.prefix(3))] { return day }
            throw RPCError.invalidParams("„\(item)“ ist kein Wochentag. Erwartet: mo, di, mi, do, fr, sa, so.")
        }
    }

    static func range(from: String?, to: String?, days: Int?, period: String?, date: String?) throws -> ClosedRange<CalendarDay> {
        if let period {
            let anchor = try day(date, "date") ?? .today
            switch period {
            case "tag": return anchor...anchor
            case "woche": return anchor.weekStart...anchor.weekStart.adding(days: 6)
            case "monat": return anchor.firstOfMonth...anchor.lastOfMonth
            case "jahr": return anchor.firstOfYear...anchor.lastOfYear
            default: throw RPCError.invalidParams("Zeitraum „\(period)“ gibt es nicht. Möglich: tag, woche, monat, jahr.")
            }
        }
        // Without a period, a date alone is where the days begin ("frei am Montag").
        let start = try day(from, "from") ?? day(date, "date") ?? .today
        let end = try day(to, "to") ?? start.adding(days: max(1, days ?? 14) - 1)
        guard start <= end else { throw RPCError.invalidParams("from liegt nach to.") }
        guard start.days(to: end) <= 3_660 else { throw RPCError.invalidParams("Der Zeitraum ist länger als zehn Jahre.") }
        return start...end
    }

    static func recurrence(_ kind: String?, interval: Int?, weekdays: [String]?, until: String?, count: Int?) throws -> CalendarRecurrence?? {
        guard let kind else {
            // Only the details of an existing rule may change; the caller merges them.
            return nil
        }
        if kind == "nie" || kind.isEmpty { return .some(nil) }
        guard let frequency = CalendarRecurrence.Frequency(rawValue: kind) else {
            throw RPCError.invalidParams("Wiederholung „\(kind)“ gibt es nicht. Möglich: nie, \(CalendarRecurrence.Frequency.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        return .some(CalendarRecurrence(frequency: frequency, interval: interval ?? 1, weekdays: try Self.weekdays(weekdays), until: try day(until, "until"), count: count))
    }
}

extension ActionContext {
    /// Runs a change of the app on some records and records how to take it back, as one call.
    @discardableResult
    func recording<R: StoredRecord, T>(_ library: RecordLibrary<R>, _ ids: [UUID], label: String, _ change: () throws -> T) rethrows -> T {
        let before = ids.map { library.record($0) }
        let result = try change()
        let after = ids.map { library.record($0) }
        guard before != after else { return result }
        undoGroup.add(UndoStep(label: label, undo: { [weak library] in
            for (id, record) in zip(ids, before) {
                if let record { library?.restore(record) } else { library?.remove(id) }
            }
        }, redo: { [weak library] in
            for (id, record) in zip(ids, after) {
                if let record { library?.restore(record) } else { library?.remove(id) }
            }
        }))
        return result
    }
}

// MARK: - Output

struct CalendarSummaryOutput: Encodable, Sendable {
    var id: String
    var name: String
    var symbol: String
    var color: String
    var events: Int
    var open: Bool
}

struct CalendarOccurrenceOutput: Encodable, Sendable {
    var event: String
    var calendar: String
    var title: String
    var day: String
    var weekday: String
    var start: String
    var end: String
    var allDay: Bool
    var time: String
    var location: String?
    var notes: String?
    var repeats: String?
    var birthdayOf: String?

    init(_ occurrence: CalendarOccurrence, notes: Bool = true) {
        let event = occurrence.event
        if case .birthday(let contact, _, _) = occurrence.kind {
            self.event = "geburtstag-\(contact.uuidString)"
            birthdayOf = contact.uuidString
        } else {
            self.event = event.id.uuidString
        }
        calendar = occurrence.calendarName
        title = event.displayTitle
        day = occurrence.day.iso
        weekday = occurrence.day.weekdayName
        start = occurrence.startTime.iso
        end = occurrence.endTime.iso
        allDay = event.isAllDay
        time = occurrence.timeText
        location = event.location.isEmpty ? nil : event.location
        self.notes = notes && !event.notes.isEmpty ? event.notes : nil
        repeats = event.recurrence?.summary
    }
}

struct CalendarEventOutput: Encodable, Sendable {
    var id: String
    var calendar: String
    var calendarID: String
    var title: String
    var start: String
    var end: String
    var allDay: Bool
    var time: String
    var location: String?
    var notes: String?
    var repeats: String?
    var repeatRule: CalendarRecurrence?
    var next: String?
    var source: String

    init(_ event: CalendarEvent, in book: CalendarBook) {
        id = event.id.uuidString
        calendar = book.displayName
        calendarID = book.id.uuidString
        title = event.displayTitle
        start = event.startTime.iso
        end = event.isAllDay ? event.end.iso : event.endTime.iso
        allDay = event.isAllDay
        time = event.timeText
        location = event.location.isEmpty ? nil : event.location
        notes = event.notes.isEmpty ? nil : event.notes
        repeats = event.recurrence?.summary
        repeatRule = event.recurrence
        next = event.recurrence == nil ? nil : event.nextOccurrence(from: .today)?.iso
        source = event.source.rawValue
    }
}

// MARK: - Calendars

struct CalendarListAction: LLMDAction {
    struct Output: Encodable, Sendable {
        var calendars: [CalendarSummaryOutput]
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.calendars.list", summary: "Listet die Kalender (Name, Farbe, Zahl der Termine); open ist der, den Actions ohne calendar nehmen",
        kind: .read, security: .plainRead, output: .freeObject(), example: "llmd calendar calendars list", groups: ["calendar.core"]
    )
    static func run(_ args: NoArgs, context: ActionContext) async throws -> Output {
        let app = context.app
        app.calendars.loadIfNeeded()
        let open = app.currentCalendar?.id
        return Output(calendars: app.calendarList.map {
            CalendarSummaryOutput(id: $0.id.uuidString, name: $0.displayName, symbol: $0.symbol, color: $0.color.rawValue, events: $0.events.count, open: $0.id == open)
        })
    }
}

struct CalendarCreateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var name: String
        var color: String?
        var symbol: String?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.calendars.create", summary: "Legt einen weiteren Kalender an (z. B. Arbeit, Uni); er steht in den Collections der Seitenleiste",
        kind: .write, security: .localWrite,
        input: .object(["name": .string("Name, z. B. Arbeit"), "color": ProjectArgs.colorSchema, "symbol": .choice(CalendarBook.symbols, "Symbol in der Seitenleiste")],
                       required: ["name"]),
        output: .freeObject(), example: "llmd calendar calendars create --name Arbeit --color orange", groups: ["calendar.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw RPCError.invalidParams("Der Name fehlt.") }
        if let symbol = args.symbol, !CalendarBook.symbols.contains(symbol) { throw RPCError.invalidParams("Unbekanntes Symbol „\(symbol)“.") }
        let color = try ProjectArgs.color(args.color) ?? nil
        let app = context.app
        let made = app.newCalendar(name: name, symbol: args.symbol ?? CalendarBook.defaultSymbol, color: color, open: context.channel == .ui)
        let library = app.calendars
        context.undoGroup.add(UndoStep(label: "Kalender anlegen", undo: { [weak library] in library?.remove(made.id) },
                                       redo: { [weak library] in library?.restore(made) }))
        return OKOutput(id: made.id.uuidString, message: made.displayName)
    }
}

struct CalendarUpdateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var calendar: String
        var name: String?
        var color: String?
        var symbol: String?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.calendars.update", summary: "Benennt einen Kalender um oder ändert Farbe und Symbol",
        kind: .write, security: .localWrite,
        input: .object(["calendar": calendarProperty, "name": .string("Neuer Name"), "color": ProjectArgs.colorSchema,
                        "symbol": .choice(CalendarBook.symbols, "Symbol")], required: ["calendar"]),
        output: .freeObject(), example: "llmd calendar calendars update --calendar Arbeit --color blue"
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let book = try app.actionCalendar(args.calendar)
        if let symbol = args.symbol, !CalendarBook.symbols.contains(symbol) { throw RPCError.invalidParams("Unbekanntes Symbol „\(symbol)“.") }
        let color = try ProjectArgs.color(args.color)
        let name = args.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name, name.isEmpty { throw RPCError.invalidParams("Der Name darf nicht leer sein.") }
        context.recording(app.calendars, [book.id], label: "Kalender ändern") {
            if let name { app.renameCalendar(book.id, to: name) }
            app.calendars.update(book.id) { book in
                if let color { book.color = color ?? .blue }
                if let symbol = args.symbol { book.symbol = symbol }
            }
        }
        return OKOutput(id: book.id.uuidString, message: app.calendarBook(book.id)?.displayName)
    }
}

struct CalendarDeleteAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var calendar: String
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.calendars.delete", summary: "Legt einen Kalender mit allen Terminen in den Papierkorb",
        kind: .destructive, security: .destructive,
        input: .object(["calendar": calendarProperty], required: ["calendar"]), output: .freeObject(),
        example: "llmd calendar calendars delete --calendar Alt"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let book = try context.app.actionCalendar(args.calendar)
        return ActionPreflight(target: book.displayName, detail: "\(book.events.count) Termine")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let book = try app.actionCalendar(args.calendar)
        context.recording(app.calendars, [book.id], label: "Kalender löschen") { app.deleteCalendar(book.id) }
        return OKOutput(id: book.id.uuidString, message: book.displayName)
    }
}

// MARK: - Events

struct CalendarEventsListAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var calendar: String?
        var from: String?
        var to: String?
        var days: Int?
        var period: String?
        var date: String?
        var query: String?
        var birthdays: Bool?
        var limit: Int?
    }
    struct Output: Encodable, Sendable {
        var from: String
        var to: String
        var count: Int
        var occurrences: [CalendarOccurrenceOutput]
        var truncated: Bool?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.events.list",
        summary: "Zeigt die Termine eines Zeitraums (Vorgabe: die nächsten 14 Tage) aus allen Kalendern oder einem, Wiederholungen aufgelöst, auf Wunsch mit Geburtstagen (private Daten)",
        kind: .read, security: .sensitiveRead,
        input: .object(calendarRangeProperties.merging([
            "calendar": .string("Nur dieser Kalender (ID oder Name); ohne Angabe alle"),
            "query": .string("Nur Termine mit diesem Text in Titel, Ort oder Notiz"),
            "birthdays": .boolean("Geburtstage aus den Adressbüchern mitzeigen"),
            "limit": .integer("Höchstens so viele (Vorgabe 200)", minimum: 1, maximum: 2_000),
        ]) { first, _ in first }),
        output: .freeObject(), example: "llmd calendar events list --period woche", groups: ["calendar.core"]
    )
    static func books(_ args: Args, app: AppModel) throws -> [CalendarBook] {
        try args.calendar.map { [try app.actionCalendar($0)] } ?? app.calendarList
    }
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let books = try books(args, app: context.app)
        // Imported events were written by others; birthdays come from contacts, which may come from a vCard someone sent.
        let foreign = books.contains(where: \.hasImportedEvents) || (args.birthdays == true && context.app.addressBookList.contains(where: \.hasImportedContacts))
        return ActionPreflight(readsUntrusted: foreign, target: args.calendar ?? "alle Kalender")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let range = try CalendarArgs.range(from: args.from, to: args.to, days: args.days, period: args.period, date: args.date)
        let ids = Set(try books(args, app: app).map(\.id))
        let all = app.calendarOccurrences(from: range.lowerBound, to: range.upperBound, calendars: ids, birthdays: args.birthdays == true, query: args.query ?? "")
        let limit = args.limit ?? 200
        return Output(from: range.lowerBound.iso, to: range.upperBound.iso, count: all.count, occurrences: all.prefix(limit).map { CalendarOccurrenceOutput($0) },
                      truncated: all.count > limit ? true : nil)
    }
}

struct CalendarEventReadAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var event: String
        var calendar: String?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.event.read", summary: "Liest einen Termin mit Ort, Notiz und Wiederholung (private Daten)",
        kind: .read, security: .sensitiveRead,
        input: .object(["event": calendarEventProperty, "calendar": calendarProperty], required: ["event"]),
        output: .freeObject(), example: "llmd calendar event read --event Zahnarzt", groups: ["calendar.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let found = try context.app.actionCalendarEvent(args.event, calendar: args.calendar)
        return ActionPreflight(readsUntrusted: found.event.source != .manual, target: found.event.displayTitle)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> CalendarEventOutput {
        let found = try context.app.actionCalendarEvent(args.event, calendar: args.calendar)
        return CalendarEventOutput(found.event, in: found.calendar)
    }
}

/// The fields `calendar.event.add` and `calendar.event.update` share.
struct CalendarEventFields: Decodable, Sendable {
    var title: String?
    var date: String?
    var time: String?
    var endTime: String?
    var duration: Int?
    var endDate: String?
    var allDay: Bool?
    var location: String?
    var notes: String?
    var `repeat`: String?
    var interval: Int?
    var weekdays: [String]?
    var until: String?
    var count: Int?

    /// Applies what was given to an event; the times are put together from what is new and what was there.
    func apply(to event: inout CalendarEvent) throws {
        if let title { event.title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let location { event.location = location.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let notes { event.notes = notes }
        let oldDuration = event.isAllDay ? nil : event.duration
        let oldSpan = event.span
        let newDay = try CalendarArgs.day(date, "date")
        let startMinute = try CalendarArgs.minute(time, "time")
        let endMinute = try CalendarArgs.minute(endTime, "endTime")
        let endDay = try CalendarArgs.day(endDate, "endDate")
        if let newDay { event.start = newDay }
        if allDay == true {
            event.startMinute = nil
            event.endMinute = nil
            event.end = endDay ?? event.start.adding(days: oldSpan)
        } else if let startMinute {
            event.startMinute = startMinute
            let length = duration ?? (endMinute == nil && endDay == nil ? (oldDuration ?? 60) : nil)
            if let length {
                let end = CalendarTime(day: event.start, minute: startMinute).adding(minutes: length)
                event.end = end.day
                event.endMinute = end.minute
            } else {
                event.end = endDay ?? event.start
                event.endMinute = endMinute ?? min(1440, startMinute + 60)
            }
        } else if allDay == false, event.isAllDay {
            throw RPCError.invalidParams("Für einen Termin mit Uhrzeit fehlt time.")
        } else {
            // Only the day, the end or the length changed: the event keeps its times and moves.
            if event.isAllDay {
                event.end = endDay ?? event.start.adding(days: oldSpan)
            } else if let endMinute {
                event.end = endDay ?? event.start
                event.endMinute = endMinute
            } else if let length = duration ?? oldDuration {
                let end = event.startTime.adding(minutes: length)
                event.end = end.day
                event.endMinute = end.minute
            }
        }
        if let rule = try CalendarArgs.recurrence(self.repeat, interval: interval, weekdays: weekdays, until: until, count: count) {
            // A new rule keeps the days that were taken out of the old one.
            var rule = rule
            rule?.exceptions = event.recurrence?.exceptions ?? []
            event.recurrence = rule
        } else if var rule = event.recurrence {
            if let interval { rule.interval = max(1, interval) }
            if weekdays != nil { rule.weekdays = try CalendarArgs.weekdays(weekdays) }
            if let until { rule.until = try CalendarArgs.day(until, "until"); rule.count = nil }
            if let count { rule.count = count; rule.until = nil }
            event.recurrence = rule
        } else if interval != nil || weekdays != nil || until != nil || count != nil {
            throw RPCError.invalidParams("Für interval, weekdays, until oder count fehlt repeat.")
        }
        // Checked before `normalize`, which would quietly put a wrong end right.
        if event.end < event.start || (!event.isAllDay && event.end == event.start && (event.endMinute ?? 0) < (event.startMinute ?? 0)) {
            throw RPCError.invalidParams("Das Ende liegt vor dem Beginn.")
        }
        event.normalize()
    }
}

struct CalendarEventAddAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var calendar: String?
        var title: String
        var date: String
        var time: String?
        var endTime: String?
        var duration: Int?
        var endDate: String?
        var allDay: Bool?
        var location: String?
        var notes: String?
        var `repeat`: String?
        var interval: Int?
        var weekdays: [String]?
        var until: String?
        var count: Int?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.event.add",
        summary: "Trägt einen Termin ein: Tag, Uhrzeit (ohne: ganztägig), Ende oder Dauer (Vorgabe eine Stunde), Ort, Notiz, Wiederholung",
        kind: .write, security: .localWrite,
        input: .object(calendarEventProperties.merging(["calendar": calendarProperty]) { first, _ in first }, required: ["title", "date"]),
        output: .freeObject(), example: "llmd calendar event add --title Zahnarzt --date 2026-12-04 --time 09:30 --duration 45 --location Praxis",
        groups: ["calendar.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> CalendarEventOutput {
        let title = args.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw RPCError.invalidParams("Der Titel fehlt.") }
        guard let day = try CalendarArgs.day(args.date, "date") else { throw RPCError.invalidParams("Der Tag fehlt.") }
        if args.allDay != true, args.time == nil, args.endTime != nil { throw RPCError.invalidParams("Für endTime fehlt time.") }
        let fields = CalendarEventFields(title: title, date: nil, time: args.allDay == true ? nil : args.time, endTime: args.endTime, duration: args.duration,
                                         endDate: args.endDate, allDay: args.time == nil ? true : args.allDay, location: args.location, notes: args.notes,
                                         repeat: args.repeat, interval: args.interval, weekdays: args.weekdays, until: args.until, count: args.count)
        var event = CalendarEvent(title: title, start: CalendarTime(day: day))
        try fields.apply(to: &event)
        let app = context.app
        app.calendars.loadIfNeeded()
        let existed = Set(app.calendars.records.map(\.id))
        let book = try app.actionCalendarForWriting(args.calendar)
        if !existed.contains(book.id) {
            let library = app.calendars
            let made = book
            context.undoGroup.add(UndoStep(label: "Kalender anlegen", undo: { [weak library] in library?.remove(made.id) }, redo: { [weak library] in library?.restore(made) }))
        }
        let added = context.recording(app.calendars, [book.id], label: "Termin anlegen") { app.addCalendarEvent(event, to: book.id) }
        return CalendarEventOutput(added, in: app.calendarBook(book.id) ?? book)
    }
}

struct CalendarEventUpdateAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var event: String
        var calendar: String?
        var moveTo: String?
        var occurrence: String?
        var title: String?
        var date: String?
        var time: String?
        var endTime: String?
        var duration: Int?
        var endDate: String?
        var allDay: Bool?
        var location: String?
        var notes: String?
        var `repeat`: String?
        var interval: Int?
        var weekdays: [String]?
        var until: String?
        var count: Int?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.event.update",
        summary: "Ändert einen Termin: nur was angegeben ist; mit occurrence nur dieses Vorkommen einer Serie, mit moveTo in einen anderen Kalender",
        kind: .write, security: .localWrite,
        input: .object(calendarEventProperties.merging([
            "event": calendarEventProperty, "calendar": calendarProperty,
            "moveTo": .string("In diesen Kalender verschieben (ID oder Name)"),
            "occurrence": .string("Tag eines Vorkommens: nur dieses ändern, die Serie bleibt"),
        ]) { first, _ in first }, required: ["event"]),
        output: .freeObject(), example: "llmd calendar event update --event Zahnarzt --time 10:00", groups: ["calendar.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let found = try context.app.actionCalendarEvent(args.event, calendar: args.calendar)
        return ActionPreflight(target: found.event.displayTitle)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> CalendarEventOutput {
        let app = context.app
        let found = try app.actionCalendarEvent(args.event, calendar: args.calendar)
        let target = try args.moveTo.map { try app.actionCalendar($0) }
        var calendarID = found.calendar.id
        var event = found.event
        let fields = CalendarEventFields(title: args.title, date: args.date, time: args.time, endTime: args.endTime, duration: args.duration,
                                         endDate: args.endDate, allDay: args.allDay, location: args.location, notes: args.notes, repeat: args.repeat,
                                         interval: args.interval, weekdays: args.weekdays, until: args.until, count: args.count)
        if let text = args.occurrence {
            guard let day = try CalendarArgs.day(text, "occurrence") else { throw RPCError.invalidParams("occurrence ist leer.") }
            guard event.recurrence != nil else { throw RPCError.invalidParams("„\(event.displayTitle)“ wiederholt sich nicht; occurrence passt nur zu Serien.") }
            guard event.occurrenceStarts(from: day, to: day).contains(day) else {
                throw RPCError.invalidTarget("„\(event.displayTitle)“ beginnt am \(day.german) kein Vorkommen.")
            }
            // Checked on a copy first, so a mistake doesn't leave a detached occurrence behind.
            var trial = event
            trial.recurrence = nil
            trial.end = event.end.adding(days: event.start.days(to: day))
            trial.start = day
            try fields.apply(to: &trial)
            guard let single = context.recording(app.calendars, [calendarID], label: "Vorkommen ändern", {
                app.detachCalendarOccurrence(event.id, in: calendarID, day: day)
            }) else { throw RPCError.internal("Das Vorkommen ließ sich nicht herauslösen.") }
            trial.id = single.id
            trial.createdAt = single.createdAt
            event = trial
        } else {
            try fields.apply(to: &event)
        }
        let ids = [calendarID] + (target.map { [$0.id] } ?? [])
        let changed = event
        context.recording(app.calendars, ids, label: "Termin ändern") {
            app.updateCalendarEvent(changed, in: calendarID, moveTo: target?.id)
        }
        if let target { calendarID = target.id }
        guard let book = app.calendarBook(calendarID), let stored = book.event(event.id) else { throw RPCError.internal("Der Termin ist nicht mehr da.") }
        return CalendarEventOutput(stored, in: book)
    }
}

struct CalendarEventDeleteAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var event: String
        var calendar: String?
        var occurrence: String?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.event.delete", summary: "Löscht einen Termin; mit occurrence nur dieses Vorkommen einer Serie",
        kind: .destructive, security: .destructive,
        input: .object(["event": calendarEventProperty, "calendar": calendarProperty, "occurrence": .string("Tag eines Vorkommens: nur dieses löschen")],
                       required: ["event"]),
        output: .freeObject(), example: "llmd calendar event delete --event Zahnarzt", groups: ["calendar.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let found = try context.app.actionCalendarEvent(args.event, calendar: args.calendar)
        return ActionPreflight(target: found.event.displayTitle, detail: args.occurrence.map { "nur am \($0)" } ?? found.event.recurrence?.summary)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let found = try app.actionCalendarEvent(args.event, calendar: args.calendar)
        let day = try CalendarArgs.day(args.occurrence, "occurrence")
        if day != nil, found.event.recurrence == nil { throw RPCError.invalidParams("„\(found.event.displayTitle)“ wiederholt sich nicht; occurrence passt nur zu Serien.") }
        context.recording(app.calendars, [found.calendar.id], label: "Termin löschen") {
            app.deleteCalendarEvent(found.event.id, in: found.calendar.id, occurrence: day)
        }
        return OKOutput(id: found.event.id.uuidString, message: day.map { "Vorkommen am \($0.german) gelöscht" } ?? "Termin gelöscht")
    }
}

struct CalendarFreeAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var from: String?
        var to: String?
        var days: Int?
        var period: String?
        var date: String?
        var calendar: String?
        var dayStart: String?
        var dayEnd: String?
        var minutes: Int?
        var weekends: Bool?
    }
    struct Slot: Encodable, Sendable {
        var day: String
        var weekday: String
        var from: String
        var to: String
        var minutes: Int
    }
    struct Output: Encodable, Sendable {
        var free: [Slot]
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.free", summary: "Findet freie Zeiten zwischen den Terminen (Vorgabe: die nächsten 7 Tage, 08:00–18:00, mindestens 30 Minuten, ohne Wochenende)",
        kind: .read, security: .sensitiveRead,
        input: .object(calendarRangeProperties.merging([
            "calendar": .string("Nur Termine dieses Kalenders zählen; ohne Angabe alle"),
            "dayStart": .string("Frühester Beginn (Vorgabe 08:00)"), "dayEnd": .string("Spätestes Ende (Vorgabe 18:00)"),
            "minutes": .integer("Mindestens so lange frei (Vorgabe 30)", minimum: 5, maximum: 1_440),
            "weekends": .boolean("Samstag und Sonntag mitzählen"),
        ]) { first, _ in first }),
        output: .freeObject(), example: "llmd calendar free --days 5 --minutes 60", groups: ["calendar.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let app = context.app
        let range = try CalendarArgs.range(from: args.from, to: args.to, days: args.days ?? (args.to == nil && args.period == nil ? 7 : nil), period: args.period, date: args.date)
        let ids = try args.calendar.map { Set([try app.actionCalendar($0).id]) }
        let first = try CalendarArgs.minute(args.dayStart, "dayStart") ?? 8 * 60
        let last = try CalendarArgs.minute(args.dayEnd, "dayEnd") ?? 18 * 60
        guard first < last else { throw RPCError.invalidParams("dayStart liegt nach dayEnd.") }
        let wanted = args.minutes ?? 30
        let occurrences = app.calendarOccurrences(from: range.lowerBound, to: range.upperBound, calendars: ids)
        var slots: [Slot] = []
        var day = range.lowerBound
        while day <= range.upperBound {
            defer { day = day.adding(days: 1) }
            if args.weekends != true, day.weekday >= 6 { continue }
            let busy = occurrences.filter { $0.covers(day) || $0.endTime.day == day }
            // An all-day event (holiday, trip) blocks the day; a birthday wouldn't, and isn't in the list.
            if busy.contains(where: { $0.isAllDay && $0.covers(day) }) { continue }
            let blocks = busy.compactMap { $0.minutes(on: day) }.sorted { $0.start < $1.start }
            var cursor = first
            if day == .today {
                let now = CalendarTime(date: Date()).minute ?? 0
                cursor = max(cursor, (now + 14) / 15 * 15)
            }
            for block in blocks + [(start: last, end: last)] {
                let end = min(block.start, last)
                if end - cursor >= wanted {
                    slots.append(Slot(day: day.iso, weekday: day.weekdayName, from: CalendarClock.text(cursor), to: CalendarClock.text(end), minutes: end - cursor))
                }
                cursor = max(cursor, block.end)
                if cursor >= last { break }
            }
        }
        return Output(free: slots)
    }
}

// MARK: - Files

struct CalendarImportAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var file: String?
        var text: String?
        var calendar: String?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.import.ics", summary: "Liest eine iCalendar-Datei (.ics aus Apple Kalender, Google, Outlook) in einen Kalender; schon vorhandene Termine werden aktualisiert",
        kind: .write, security: ActionSecurity(readsUntrusted: true, sensitive: false, effect: .local),
        input: .object(["file": .string("Pfad der .ics-Datei"), "text": .string("Inhalt statt einer Datei (z. B. mit --stdin)"),
                        "calendar": .string("Ziel-Kalender (ID oder Name); ohne Angabe der zuletzt geöffnete")]),
        output: .freeObject(), example: "llmd calendar import ics --file ~/Downloads/Feiertage.ics --calendar Privat"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        var check = ActionPreflight(target: args.file ?? "iCalendar-Text")
        // Only the person names an arbitrary file: a chat, an agent or an MCP client could otherwise read any file into the app.
        if args.file != nil, context.channel.asksBeforeReadingFiles {
            check.needsConsent = "Eine Datei von dieser Stelle der Festplatte würde gelesen und als Termine übernommen."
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
        app.calendars.loadIfNeeded()
        let existed = Set(app.calendars.records.map(\.id))
        let target = try args.calendar.map { try app.actionCalendar($0).id }
        do {
            let summary = try context.recording(app.calendars, target.map { [$0] } ?? app.currentCalendar.map { [$0.id] } ?? [], label: "Kalender importieren") {
                try app.importCalendarFile(data, into: target)
            }
            if !existed.contains(summary.calendarID), let made = app.calendarBook(summary.calendarID) {
                let library = app.calendars
                context.undoGroup.add(UndoStep(label: "Kalender anlegen", undo: { [weak library] in library?.remove(made.id) }, redo: { [weak library] in library?.restore(made) }))
            }
            return OKOutput(id: summary.calendarID.uuidString, message: summary.message)
        } catch let problem as ICalendar.Problem {
            throw RPCError.invalidTarget(problem.localizedDescription)
        }
    }
}

struct CalendarExportAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var calendar: String?
        var path: String?
        var overwrite: Bool?
    }
    struct Output: Encodable, Sendable {
        var path: String
        var events: Int
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.export.ics", summary: "Schreibt einen Kalender als iCalendar-Datei (.ics), die Apple Kalender, Google und Outlook lesen",
        kind: .destructive, security: .outbound,
        input: .object(["calendar": calendarProperty, "path": .string("Zieldatei; ohne Angabe im Exportordner"), "overwrite": .boolean("Eine vorhandene Datei ersetzen")]),
        output: .freeObject(), example: "llmd calendar export ics --calendar Arbeit"
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        let book = try context.app.actionCalendar(args.calendar)
        return context.exportPreflight(path: args.path, readsUntrusted: book.hasImportedEvents, readsSensitive: true, detail: "Kalender „\(book.displayName)“, \(book.events.count) Termine")
    }
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let book = try context.app.actionCalendar(args.calendar)
        guard let made = context.app.exportCalendarFile(book.id) else { throw RPCError.notFound("Den Kalender gibt es nicht mehr.") }
        let url = try context.exportURL(named: made.fileName, extension: "ics", path: args.path, overwrite: args.overwrite)
        try Data(made.text.utf8).write(to: url, options: .atomic)
        return Output(path: url.path, events: book.events.count)
    }
}

struct CalendarStudioOpenAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var calendar: String?
        var mode: String?
        var date: String?
        var event: String?
    }
    static let descriptor = ActionDescriptor(
        id: "calendar.studio.open", summary: "Zeigt einen Kalender in der App: Monat, Woche oder Liste um einen Tag, auf Wunsch mit einem Termin",
        kind: .read, security: .plainRead,
        input: .object(["calendar": calendarProperty, "mode": .choice(CalendarViewMode.allCases.map(\.rawValue), "monat, woche oder liste"),
                        "date": calendarDayProperty, "event": calendarEventProperty]),
        output: .freeObject(), example: "llmd calendar studio open --mode woche --date morgen", groups: ["calendar.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let app = context.app
        let mode = try args.mode.map { text -> CalendarViewMode in
            guard let mode = CalendarViewMode(rawValue: text) else { throw RPCError.invalidParams("Ansicht „\(text)“ gibt es nicht. Möglich: monat, woche, liste.") }
            return mode
        }
        let found = try args.event.map { try app.actionCalendarEvent($0, calendar: args.calendar) }
        let book = try found?.calendar ?? (args.calendar == nil && app.currentCalendar == nil ? nil : app.actionCalendar(args.calendar))
        var day = try CalendarArgs.day(args.date, "date")
        if let event = found?.event, day == nil { day = event.nextOccurrence(from: .today) ?? event.start }
        app.openCalendarStudio(CalendarStudioCommand(mode: mode, day: day, event: found?.event.id), calendar: book?.id)
        return OKOutput(id: app.openCalendarID?.uuidString, message: app.currentCalendar?.displayName)
    }
}
