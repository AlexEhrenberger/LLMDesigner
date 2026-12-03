import Foundation

// Kalender: one file per calendar, `Kalender/<id>.json` as `{"format": 1, "kalender": {…}}`. Times are wall-clock
// times without a time zone ("floating" in iCalendar terms): an appointment at 9:30 stays at 9:30 wherever the Mac
// is, as on a paper calendar. An import converts zoned times to the Mac's zone once.

/// A day without a time: the same type FinanceStudio uses (weeks start on Monday, German formats), so both parse
/// `2026-12-04` and `04.12.2026` alike.
typealias CalendarDay = FinanceDay

extension FinanceDay {
    /// 1 = Monday … 7 = Sunday, as AgentSteps counts weekdays.
    var weekday: Int {
        // `weekday` counts Sunday as 1 whatever the first day of the week is.
        (FinanceDay.calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    static let weekdayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static let shortWeekdayNames = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    var weekdayName: String { FinanceDay.weekdayNames[weekday - 1] }
    var shortWeekdayName: String { FinanceDay.shortWeekdayNames[weekday - 1] }

    /// "Freitag, 4. Dezember 2026"
    var longGerman: String { "\(weekdayName), \(day). \(FinanceDay.monthNames[month - 1]) \(year)" }

}

/// Minutes after midnight, read and written as people do: `9:30`, `09.30`, `9 Uhr`, `14`.
enum CalendarClock {
    static func text(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    static func minute(_ text: String) -> Int? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        text = text.replacingOccurrences(of: "uhr", with: "").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == "." || $0 == "h" }).map { $0.trimmingCharacters(in: .whitespaces) }
        let hour: Int
        var minute = 0
        if parts.count == 1, let whole = Int(parts[0]) {
            // "930" and "1415" as hours and minutes, "9" and "14" as whole hours.
            if parts[0].count >= 3 {
                hour = whole / 100
                minute = whole % 100
            } else {
                hour = whole
            }
        } else if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
            hour = h
            minute = m
        } else {
            return nil
        }
        // 24:00 is the end of a day, which an end time may be.
        guard (0...24).contains(hour), (0..<60).contains(minute), hour * 60 + minute <= 1440 else { return nil }
        return hour * 60 + minute
    }
}

/// A day and, unless the event lasts all day, the minutes after midnight: `2026-12-04T09:30` or `2026-12-04`.
struct CalendarTime: Hashable, Comparable, Sendable, CustomStringConvertible {
    var day: CalendarDay
    var minute: Int?

    init(day: CalendarDay, minute: Int? = nil) {
        self.day = day
        self.minute = minute
    }

    /// `2026-12-04T09:30`, `2026-12-04 9:30`, `04.12.2026 09:30`, or a day alone.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let split = text.firstIndex(where: { $0 == "T" || $0 == " " })
        let dayPart = split.map { String(text[..<$0]) } ?? text
        guard let day = CalendarDay(dayPart) else { return nil }
        self.day = day
        if let split {
            let rest = text[text.index(after: split)...].trimmingCharacters(in: .whitespaces)
            guard let minute = CalendarClock.minute(String(rest.prefix(5))) else { return nil }
            self.minute = minute
        } else {
            minute = nil
        }
    }

    /// The local date at this time (midnight for a day alone).
    var date: Date {
        let minute = minute ?? 0
        return FinanceDay.calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: minute / 60, minute: minute % 60)) ?? day.date
    }

    init(date: Date, allDay: Bool = false) {
        let parts = FinanceDay.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        day = CalendarDay(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
        minute = allDay ? nil : (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    var iso: String { minute.map { "\(day.iso)T\(CalendarClock.text($0))" } ?? day.iso }
    var description: String { iso }

    /// The same time some minutes later; it may move to another day.
    func adding(minutes: Int) -> CalendarTime {
        let total = (minute ?? 0) + minutes
        let days = Int((Double(total) / 1440).rounded(.down))
        return CalendarTime(day: day.adding(days: days), minute: total - days * 1440)
    }

    /// Minutes from this time to another one.
    func minutes(to other: CalendarTime) -> Int {
        day.days(to: other.day) * 1440 + (other.minute ?? 0) - (minute ?? 0)
    }

    static func < (lhs: CalendarTime, rhs: CalendarTime) -> Bool {
        lhs.day != rhs.day ? lhs.day < rhs.day : (lhs.minute ?? -1) < (rhs.minute ?? -1)
    }
}

/// Where an event or a contact came from: the person typed it, or a file brought it. Imported text is foreign: an
/// action that reads it says so (A in the safety rule).
enum CalendarSource: String, Codable, Sendable {
    case manual = "manuell", ics
}

/// How an event repeats. `exceptions` are the days of single occurrences that were taken out.
struct CalendarRecurrence: Hashable, Sendable {
    enum Frequency: String, CaseIterable, Codable, Sendable, Identifiable {
        case daily = "taeglich", weekly = "woechentlich", monthly = "monatlich", yearly = "jaehrlich"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .daily: "Täglich"
            case .weekly: "Wöchentlich"
            case .monthly: "Monatlich"
            case .yearly: "Jährlich"
            }
        }

        /// "alle 2 Wochen"
        func every(_ interval: Int) -> String {
            guard interval > 1 else { return title }
            switch self {
            case .daily: return "Alle \(interval) Tage"
            case .weekly: return "Alle \(interval) Wochen"
            case .monthly: return "Alle \(interval) Monate"
            case .yearly: return "Alle \(interval) Jahre"
            }
        }
    }

    var frequency: Frequency
    var interval = 1
    /// Weekly only: 1 = Monday … 7 = Sunday. Empty: the weekday of the first occurrence.
    var weekdays: [Int] = []
    /// The last day an occurrence may start on.
    var until: CalendarDay?
    /// How many occurrences there are at most (from an import; the app itself sets `until`).
    var count: Int?
    var exceptions: [CalendarDay] = []

    init(frequency: Frequency, interval: Int = 1, weekdays: [Int] = [], until: CalendarDay? = nil, count: Int? = nil, exceptions: [CalendarDay] = []) {
        self.frequency = frequency
        self.interval = max(1, interval)
        self.weekdays = Array(Set(weekdays.filter { (1...7).contains($0) })).sorted()
        self.until = until
        self.count = count.map { max(1, $0) }
        self.exceptions = Array(Set(exceptions)).sorted()
    }

    /// "Wöchentlich (Mo, Mi) bis 31.03.2027"
    var summary: String {
        var text = frequency.every(interval)
        if frequency == .weekly, !weekdays.isEmpty {
            text += " (" + weekdays.map { FinanceDay.shortWeekdayNames[$0 - 1] }.joined(separator: ", ") + ")"
        }
        if let until { text += " bis \(until.german)" } else if let count { text += ", \(count)×" }
        return text
    }
}

extension CalendarRecurrence: Codable {
    private enum CodingKeys: String, CodingKey { case art, intervall, wochentage, bis, anzahl, ausnahmen }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let frequency = try c.decode(Frequency.self, forKey: .art)
        self.init(frequency: frequency, interval: c.soft(.intervall, 1), weekdays: c.soft(.wochentage, [Int]()),
                  until: c.soft(.bis, CalendarDay?.none), count: c.soft(.anzahl, Int?.none), exceptions: c.softItems(.ausnahmen))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(frequency, forKey: .art)
        if interval != 1 { try c.encode(interval, forKey: .intervall) }
        if !weekdays.isEmpty { try c.encode(weekdays, forKey: .wochentage) }
        try c.encodeIfPresent(until, forKey: .bis)
        try c.encodeIfPresent(count, forKey: .anzahl)
        if !exceptions.isEmpty { try c.encode(exceptions, forKey: .ausnahmen) }
    }
}

/// An appointment. An all-day event has days only; `end` is then its last day (inclusive), as people say it: "24. bis
/// 26. Dezember". A timed event ends at `end` + `endMinute`, which may be on a later day.
struct CalendarEvent: Identifiable, Hashable, Sendable {
    var id = UUID()
    var title = ""
    var start: CalendarDay
    var startMinute: Int?
    var end: CalendarDay
    var endMinute: Int?
    var location = ""
    var notes = ""
    var recurrence: CalendarRecurrence?
    var source: CalendarSource = .manual
    /// The UID of an imported event; an export writes it back, a second import of the same file finds it.
    var uid: String?
    var createdAt = Date()
    var updatedAt = Date()

    init(id: UUID = UUID(), title: String, start: CalendarTime, end: CalendarTime? = nil, location: String = "", notes: String = "",
         recurrence: CalendarRecurrence? = nil, source: CalendarSource = .manual, uid: String? = nil) {
        self.id = id
        self.title = title
        self.start = start.day
        startMinute = start.minute
        let end = end ?? (start.minute == nil ? start : start.adding(minutes: 60))
        self.end = end.day
        endMinute = start.minute == nil ? nil : (end.minute ?? min(1440, (start.minute ?? 0) + 60))
        self.location = location
        self.notes = notes
        self.recurrence = recurrence
        self.source = source
        self.uid = uid
        normalize()
    }

    var isAllDay: Bool { startMinute == nil }

    var startTime: CalendarTime { CalendarTime(day: start, minute: startMinute) }
    var endTime: CalendarTime { CalendarTime(day: end, minute: endMinute) }

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Neuer Termin" : trimmed
    }

    /// The last day the event touches: a timed event that ends at midnight doesn't reach into the next day.
    var lastDay: CalendarDay {
        if !isAllDay, endMinute == 0, end > start { return end.adding(days: -1) }
        return end
    }

    /// Days from the first to the last day it touches (0 for one day).
    var span: Int { max(0, start.days(to: lastDay)) }

    /// Minutes it lasts (timed events only).
    var duration: Int { isAllDay ? 0 : max(0, startTime.minutes(to: endTime)) }

    /// An end before the start, a timed end on an all-day event and the like are put right, so every view can rely on
    /// `start <= end`.
    mutating func normalize() {
        if isAllDay {
            endMinute = nil
            if end < start { end = start }
        } else {
            let startMinute = min(1439, max(0, startMinute ?? 0))
            self.startMinute = startMinute
            var endMinute = min(1440, max(0, endMinute ?? startMinute + 60))
            if end < start || (end == start && endMinute < startMinute) {
                end = start
                endMinute = min(1440, startMinute + 60)
            }
            // 24:00 is written as 00:00 of the next day.
            if endMinute == 1440 {
                end = end.adding(days: 1)
                endMinute = 0
            }
            self.endMinute = endMinute
        }
        title = title.trimmingCharacters(in: .newlines)
    }

    /// "09:30–10:15", "ganztägig", "24.12. – 26.12." for longer ones.
    var timeText: String {
        if isAllDay {
            return span == 0 ? "ganztägig" : "\(start.short) – \(lastDay.short)"
        }
        let from = CalendarClock.text(startMinute ?? 0)
        let to = CalendarClock.text(endMinute ?? 0)
        return span == 0 ? "\(from)–\(to)" : "\(start.short) \(from) – \(end.short) \(to)"
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        return [title, location, notes].contains { $0.localizedCaseInsensitiveContains(query) }
    }

    // MARK: Occurrences

    /// The first days of all occurrences that touch the days from `lower` to `upper`. An occurrence that began
    /// before `lower` and still lasts counts too. `limit` keeps a daily event without an end from filling a year.
    func occurrenceStarts(from lower: CalendarDay, to upper: CalendarDay, limit: Int = 2_000) -> [CalendarDay] {
        guard lower <= upper else { return [] }
        let span = self.span
        guard let rule = recurrence else {
            return start <= upper && lastDay >= lower ? [start] : []
        }
        // An occurrence that starts on or after this day may still reach into the range.
        let earliest = lower.adding(days: -span)
        let stop = rule.until.map { min($0, upper) } ?? upper
        guard start <= stop else { return [] }
        let excluded = Set(rule.exceptions)
        var result: [CalendarDay] = []
        // Counting occurrences needs every one from the start; without a count, whole periods before the range are skipped.
        let mayJump = rule.count == nil && earliest > start
        var counted = 0

        func take(_ day: CalendarDay) -> Bool {
            if let count = rule.count, counted >= count { return false }
            counted += 1
            if day >= earliest, !excluded.contains(day) { result.append(day) }
            return result.count < limit
        }

        switch rule.frequency {
        case .daily:
            var index = mayJump ? start.days(to: earliest) / rule.interval : 0
            while true {
                let day = start.adding(days: index * rule.interval)
                if day > stop || !take(day) { break }
                index += 1
            }
        case .weekly:
            let weekdays = rule.weekdays.isEmpty ? [start.weekday] : rule.weekdays
            let firstWeek = start.weekStart
            var week = mayJump ? (firstWeek.days(to: earliest) / 7) / rule.interval : 0
            weeks: while true {
                let monday = firstWeek.adding(days: week * rule.interval * 7)
                if monday > stop { break }
                for weekday in weekdays {
                    let day = monday.adding(days: weekday - 1)
                    if day < start { continue }
                    if day > stop || !take(day) { break weeks }
                }
                week += 1
            }
        case .monthly:
            let first = start.firstOfMonth
            var index = mayJump ? max(0, first.months(to: earliest) - 1) / rule.interval : 0
            while true {
                let month = first.adding(months: index * rule.interval)
                if month > stop { break }
                // A month without that day has no occurrence (iCalendar does the same): the 31st skips April.
                if start.day <= FinanceDay.daysIn(year: month.year, month: month.month) {
                    let day = CalendarDay(year: month.year, month: month.month, day: start.day)
                    if day > stop || !take(day) { break }
                }
                index += 1
            }
        case .yearly:
            var index = mayJump ? max(0, earliest.year - start.year - 1) / rule.interval : 0
            while true {
                let year = start.year + index * rule.interval
                if year > stop.year { break }
                // The 29th of February only in leap years.
                if start.day <= FinanceDay.daysIn(year: year, month: start.month) {
                    let day = CalendarDay(year: year, month: start.month, day: start.day)
                    if day > stop { break }
                    if !take(day) { break }
                }
                index += 1
            }
        }
        return result
    }

    /// Whether an occurrence touches the day.
    func occurs(on day: CalendarDay) -> Bool {
        !occurrenceStarts(from: day, to: day, limit: 1).isEmpty
    }

    /// The first occurrence that touches `day` or comes after it, within about ten years.
    func nextOccurrence(from day: CalendarDay) -> CalendarDay? {
        guard recurrence != nil else { return lastDay >= day ? start : nil }
        var lower = day
        for _ in 0..<10 {
            let upper = lower.adding(months: 12)
            if let first = occurrenceStarts(from: lower, to: upper, limit: 1).first { return first }
            lower = upper.adding(days: 1)
        }
        return nil
    }
}

extension CalendarEvent: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, titel, start, ende, ort, notiz, wiederholung, quelle, uid, erstellt, geaendert
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let start = CalendarTime(c.soft(.start, "")) else {
            throw DecodingError.dataCorruptedError(forKey: .start, in: c, debugDescription: "Termin ohne Beginn")
        }
        id = c.soft(.id, UUID())
        title = c.soft(.titel, "")
        self.start = start.day
        startMinute = start.minute
        let end = CalendarTime(c.soft(.ende, "")) ?? start
        self.end = end.day
        // A timed start with an end that is only a day: the end is that day at the start's time plus an hour.
        endMinute = start.minute == nil ? nil : (end.minute ?? min(1440, (start.minute ?? 0) + 60))
        location = c.soft(.ort, "")
        notes = c.soft(.notiz, "")
        recurrence = c.soft(.wiederholung, CalendarRecurrence?.none)
        source = c.soft(.quelle, CalendarSource.manual)
        uid = c.soft(.uid, String?.none)
        createdAt = c.soft(.erstellt, Date())
        updatedAt = c.soft(.geaendert, createdAt)
        normalize()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .titel)
        try c.encode(startTime.iso, forKey: .start)
        try c.encode(endTime.iso, forKey: .ende)
        if !location.isEmpty { try c.encode(location, forKey: .ort) }
        if !notes.isEmpty { try c.encode(notes, forKey: .notiz) }
        try c.encodeIfPresent(recurrence, forKey: .wiederholung)
        try c.encode(source, forKey: .quelle)
        try c.encodeIfPresent(uid, forKey: .uid)
        try c.encode(createdAt, forKey: .erstellt)
        try c.encode(updatedAt, forKey: .geaendert)
    }
}

/// One calendar: "Privat", "Arbeit", "Uni". Each is a collection of its own in the sidebar.
struct CalendarBook: StoredRecord {
    var id = UUID()
    var name = ""
    var symbol = CalendarBook.defaultSymbol
    var color: FolderColor = .blue
    var events: [CalendarEvent] = []
    var createdAt = Date()
    var updatedAt = Date()

    static let defaultSymbol = "calendar"
    static let defaultName = "Kalender"
    static let symbols = ["calendar", "briefcase", "house", "graduationcap", "person.2", "heart", "star", "figure.run", "airplane", "music.note",
                          "leaf", "gift", "cross.case", "sportscourt", "book"]

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? CalendarBook.defaultName : trimmed
    }

    func event(_ id: UUID) -> CalendarEvent? {
        events.first { $0.id == id }
    }

    var hasImportedEvents: Bool { events.contains { $0.source != .manual } }
}

extension CalendarBook: Codable {
    private enum CodingKeys: String, CodingKey { case id, name, symbol, farbe, termine, erstellt, geaendert }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.soft(.id, UUID())
        name = c.soft(.name, "")
        symbol = c.soft(.symbol, CalendarBook.defaultSymbol)
        color = c.soft(.farbe, FolderColor.blue)
        // One broken event must not take the others with it.
        events = c.softItems(.termine)
        createdAt = c.soft(.erstellt, Date())
        updatedAt = c.soft(.geaendert, createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(color, forKey: .farbe)
        // In time order, so a diff of two versions shows what moved.
        try c.encode(events.sorted { ($0.startTime, $0.title, $0.id.uuidString) < ($1.startTime, $1.title, $1.id.uuidString) }, forKey: .termine)
        try c.encode(createdAt, forKey: .erstellt)
        try c.encode(updatedAt, forKey: .geaendert)
    }
}

/// One occurrence as the views and actions show it: an event on one of its days, or a birthday from an address book.
struct CalendarOccurrence: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case event
        /// Not stored in a calendar; it comes from a contact's birthday and opens the contact.
        case birthday(contact: UUID, book: UUID, age: Int?)
    }

    var event: CalendarEvent
    /// The first day of this occurrence.
    var day: CalendarDay
    var calendarID: UUID?
    var calendarName: String
    var color: FolderColor
    var kind: Kind = .event

    var id: String { "\(event.id.uuidString)|\(day.iso)" }
    var lastDay: CalendarDay { day.adding(days: event.span) }
    var isAllDay: Bool { event.isAllDay }
    var isBirthday: Bool { if case .birthday = kind { true } else { false } }
    var isRecurring: Bool { event.recurrence != nil }

    var startTime: CalendarTime { CalendarTime(day: day, minute: event.startMinute) }
    var endTime: CalendarTime {
        event.isAllDay ? CalendarTime(day: lastDay) : startTime.adding(minutes: event.duration)
    }

    func covers(_ day: CalendarDay) -> Bool { self.day <= day && day <= lastDay }

    /// "09:30–10:15", "ganztägig", "24.12.2026 – 26.12.2026": said from this occurrence, not from the first of its series.
    var timeText: String {
        let from = startTime, to = endTime
        if event.isAllDay {
            return lastDay == day ? "ganztägig" : "\(day.german) – \(lastDay.german)"
        }
        if lastDay == day {
            return "\(CalendarClock.text(from.minute ?? 0))–\(CalendarClock.text(to.minute ?? 0))"
        }
        return "\(from.day.german) \(CalendarClock.text(from.minute ?? 0)) – \(to.day.german) \(CalendarClock.text(to.minute ?? 0))"
    }

    /// Minutes of this occurrence on a day: from the start (or midnight) to the end (or midnight). Nil all day.
    func minutes(on day: CalendarDay) -> (start: Int, end: Int)? {
        guard !event.isAllDay, covers(day) else { return nil }
        let start = startTime.day == day ? (startTime.minute ?? 0) : 0
        let end = endTime.day == day ? (endTime.minute ?? 1440) : 1440
        return (start, max(start + 15, end))
    }

    /// All-day ones first, then by time, then by title.
    static func ordered(_ lhs: CalendarOccurrence, _ rhs: CalendarOccurrence) -> Bool {
        if lhs.day != rhs.day { return lhs.day < rhs.day }
        if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
        let left = lhs.event.startMinute ?? 0, right = rhs.event.startMinute ?? 0
        if left != right { return left < right }
        return lhs.event.displayTitle.localizedStandardCompare(rhs.event.displayTitle) == .orderedAscending
    }
}

/// Places the timed occurrences of one day side by side where they overlap, as columns of a cluster.
enum CalendarDayLayout {
    struct Slot: Hashable {
        var occurrence: CalendarOccurrence
        var start: Int
        var end: Int
        var column: Int
        var columns: Int
    }

    static func slots(_ occurrences: [CalendarOccurrence], on day: CalendarDay) -> [Slot] {
        let timed = occurrences.compactMap { occurrence -> Slot? in
            guard let minutes = occurrence.minutes(on: day) else { return nil }
            return Slot(occurrence: occurrence, start: minutes.start, end: minutes.end, column: 0, columns: 1)
        }.sorted { $0.start != $1.start ? $0.start < $1.start : $0.end > $1.end }
        var result: [Slot] = []
        var cluster: [Slot] = []
        var clusterEnd = -1
        func close() {
            let columns = (cluster.map(\.column).max() ?? 0) + 1
            result += cluster.map { var slot = $0; slot.columns = columns; return slot }
            cluster = []
        }
        for var slot in timed {
            if slot.start >= clusterEnd, !cluster.isEmpty { close() }
            // The first column whose last slot has ended.
            var column = 0
            while cluster.contains(where: { $0.column == column && $0.end > slot.start }) { column += 1 }
            slot.column = column
            cluster.append(slot)
            clusterEnd = max(clusterEnd, slot.end)
        }
        if !cluster.isEmpty { close() }
        return result
    }
}

extension KeyedDecodingContainer {
    /// A list whose broken entries are left out instead of losing the whole list.
    func softItems<T: Decodable>(_ key: Key) -> [T] {
        guard var list = try? nestedUnkeyedContainer(forKey: key) else { return [] }
        var items: [T] = []
        while !list.isAtEnd {
            if let item = try? list.decode(T.self) {
                items.append(item)
            } else {
                // Skips the broken entry; without this the container would stay on it for ever.
                _ = try? list.decode(SkippedValue.self)
            }
        }
        return items
    }
}

/// Decodes anything without reading it, to step over an entry that doesn't fit.
private struct SkippedValue: Decodable {
    init(from decoder: Decoder) throws {}
}
