import Foundation

/// The content lines iCalendar (RFC 5545) and vCard (RFC 6350) share: `NAME;PARAM=VALUE:value`, folded at 75 octets
/// with a leading space on the next line, `\n`, `\,`, `\;` and `\\` escaped in text.
enum ContentLines {
    struct Line {
        var name: String
        var parameters: [String: [String]]
        var value: String

        func parameter(_ name: String) -> [String] { parameters[name.uppercased()] ?? [] }

        /// `TYPE=HOME,WORK` and `TYPE=HOME;TYPE=WORK` alike, upper case; vCard 2.1 writes types bare (`TEL;CELL:`).
        var types: Set<String> {
            Set((parameter("TYPE") + parameter("")).flatMap { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).uppercased() } })
        }
    }

    /// The text of a file: UTF-8, UTF-16 (Outlook), else Windows-1252 (old exports), with or without a byte order mark.
    static func text(_ data: Data) -> String? {
        func dropMark(_ text: String) -> String { text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text }
        if let text = String(data: data, encoding: .utf8) { return dropMark(text) }
        // UTF-16 only with its mark or the zero bytes of mostly ASCII text: any even number of Latin-1 bytes would
        // otherwise "decode" as UTF-16 into nonsense.
        let bytes = [UInt8](data.prefix(400))
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            if let text = String(data: data, encoding: .utf16) { return dropMark(text) }
        } else if bytes.contains(0) {
            // The zero byte of an ASCII letter comes second in little endian, first in big endian.
            let little = bytes.count > 1 && bytes[1] == 0
            if let text = String(data: data, encoding: little ? .utf16LittleEndian : .utf16BigEndian) { return text }
        }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }

    /// Lines with their folds undone. vCard 2.1's quoted-printable soft breaks (`=` at the end) are joined too.
    static func unfold(_ text: String) -> [String] {
        let raw = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var lines: [String] = []
        for line in raw {
            if let first = line.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += line.dropFirst()
            } else if let last = lines.last, last.hasSuffix("="), last.uppercased().contains("QUOTED-PRINTABLE") {
                lines[lines.count - 1] = String(last.dropLast()) + line
            } else {
                lines.append(line)
            }
        }
        return lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    static func parse(_ line: String) -> Line? {
        // The name and parameters end at the first colon outside quotes.
        var inQuotes = false
        var colon: String.Index?
        for index in line.indices {
            let character = line[index]
            if character == "\"" { inQuotes.toggle() }
            if character == ":", !inQuotes { colon = index; break }
        }
        guard let colon else { return nil }
        let head = line[..<colon]
        var value = String(line[line.index(after: colon)...])
        var parts = splitParameters(String(head))
        guard !parts.isEmpty else { return nil }
        var name = parts.removeFirst().uppercased()
        // "item1.EMAIL" (Apple's groups) is EMAIL.
        if let dot = name.lastIndex(of: ".") { name = String(name[name.index(after: dot)...]) }
        var parameters: [String: [String]] = [:]
        for part in parts {
            if let equals = part.firstIndex(of: "=") {
                let key = part[..<equals].uppercased()
                let values = part[part.index(after: equals)...].split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
                parameters[key, default: []] += values
            } else {
                parameters["", default: []].append(part.uppercased())
            }
        }
        if (parameters["ENCODING"] ?? []).contains(where: { $0.uppercased() == "QUOTED-PRINTABLE" }) || parameters[""]?.contains("QUOTED-PRINTABLE") == true {
            value = quotedPrintable(value, charset: parameters["CHARSET"]?.first)
        }
        return Line(name: name, parameters: parameters, value: value)
    }

    private static func splitParameters(_ head: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        for character in head {
            if character == "\"" { inQuotes.toggle() }
            if character == ";", !inQuotes {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        return parts
    }

    static func quotedPrintable(_ text: String, charset: String?) -> String {
        var bytes: [UInt8] = []
        let utf8 = Array(text.utf8)
        var index = 0
        while index < utf8.count {
            if utf8[index] == UInt8(ascii: "="), index + 2 < utf8.count,
               let byte = UInt8(String(decoding: utf8[(index + 1)...(index + 2)], as: UTF8.self), radix: 16) {
                bytes.append(byte)
                index += 3
            } else {
                bytes.append(utf8[index])
                index += 1
            }
        }
        let data = Data(bytes)
        if charset?.uppercased().contains("8859") == true || charset?.uppercased().contains("1252") == true {
            return String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    /// A text value with its escapes undone.
    static func unescape(_ text: String) -> String {
        var result = ""
        var escaped = false
        for character in text {
            if escaped {
                switch character {
                case "n", "N": result.append("\n")
                default: result.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                result.append(character)
            }
        }
        return result
    }

    /// The parts of a structured value (`N`, `ADR`), split at unescaped semicolons, each unescaped.
    static func components(_ text: String, separator: Character = ";") -> [String] {
        var parts: [String] = []
        var current = ""
        var escaped = false
        for character in text {
            if escaped {
                current.append("\\")
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == separator {
                parts.append(unescape(current))
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(unescape(current))
        return parts
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n").replacingOccurrences(of: "\n", with: "\\n")
    }

    /// A line folded at 75 octets, never inside a character.
    static func fold(_ line: String) -> String {
        guard line.utf8.count > 75 else { return line }
        var result = ""
        var count = 0
        var limit = 75
        for character in line {
            let size = String(character).utf8.count
            if count + size > limit {
                result += "\r\n "
                count = 0
                // The space that starts a continued line counts.
                limit = 74
            }
            result.append(character)
            count += size
        }
        return result
    }

    static func join(_ lines: [String]) -> String {
        lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }
}

/// Reads and writes iCalendar files (`.ics`): what Apple Calendar, Google, Outlook and Thunderbird export.
enum ICalendar {
    enum Problem: LocalizedError {
        case noCalendar

        var errorDescription: String? {
            switch self {
            case .noCalendar: "Die Datei ist kein Kalender im iCalendar-Format (.ics)."
            }
        }
    }

    /// The events of a file, with their times in the Mac's zone. Cancelled events are left out; a changed single
    /// occurrence of a series becomes an event of its own and an exception of the series.
    static func parse(_ text: String) throws -> (events: [CalendarEvent], name: String?) {
        let lines = ContentLines.unfold(text).compactMap(ContentLines.parse)
        guard lines.contains(where: { $0.name == "BEGIN" && $0.value.uppercased() == "VCALENDAR" }) || lines.contains(where: { $0.name == "BEGIN" && $0.value.uppercased() == "VEVENT" }) else {
            throw Problem.noCalendar
        }
        var name: String?
        var events: [CalendarEvent] = []
        var overrides: [(uid: String, day: CalendarDay)] = []
        var current: [ContentLines.Line]?
        var depth = 0
        for line in lines {
            if line.name == "BEGIN" {
                if line.value.uppercased() == "VEVENT", current == nil { current = []; depth = 0; continue }
                if current != nil { depth += 1 }
            }
            if line.name == "END" {
                if line.value.uppercased() == "VEVENT", current != nil, depth == 0 {
                    if var made = event(from: current ?? []) {
                        if let recurrenceID = made.recurrenceID, let uid = made.event.uid {
                            overrides.append((uid, recurrenceID))
                            // The app keeps a changed occurrence as an event of its own, so it needs a UID of its own:
                            // two events with one UID and no RECURRENCE-ID would be one event to other programs.
                            made.event.uid = "\(uid)/\(recurrenceID.iso)"
                        }
                        events.append(made.event)
                    }
                    current = nil
                    continue
                }
                if current != nil { depth -= 1 }
            }
            if current != nil {
                // Alarms and other nested parts have properties of the same names; only the event's own count.
                if depth == 0 { current?.append(line) }
            } else if line.name == "X-WR-CALNAME" {
                name = ContentLines.unescape(line.value)
            }
        }
        // A moved or changed occurrence replaces that day of its series.
        for override in overrides {
            guard let index = events.firstIndex(where: { $0.uid == override.uid && $0.recurrence != nil }) else { continue }
            let exceptions = events[index].recurrence?.exceptions ?? []
            events[index].recurrence?.exceptions = Array(Set(exceptions + [override.day])).sorted()
        }
        return (events, name)
    }

    private static func event(from lines: [ContentLines.Line]) -> (event: CalendarEvent, recurrenceID: CalendarDay?)? {
        func first(_ name: String) -> ContentLines.Line? { lines.first { $0.name == name } }
        if first("STATUS")?.value.uppercased() == "CANCELLED" { return nil }
        guard let startLine = first("DTSTART"), let start = time(startLine) else { return nil }
        var end: CalendarTime?
        if let endLine = first("DTEND"), var value = time(endLine) {
            // DTEND of an all-day event is the day after the last one.
            if value.minute == nil, start.minute == nil, value.day > start.day { value.day = value.day.adding(days: -1) }
            end = value
        } else if let duration = first("DURATION").flatMap({ minutes(ofDuration: $0.value) }) {
            if start.minute == nil {
                end = CalendarTime(day: start.day.adding(days: max(0, duration / 1440 - 1)))
            } else {
                end = start.adding(minutes: duration)
            }
        } else if start.minute == nil {
            end = start
        } else {
            // A timed event without an end is a moment (RFC 5545 3.6.1).
            end = start
        }
        var recurrence = first("RRULE").flatMap { rule($0.value, start: start.day) }
        if recurrence != nil {
            let exceptions = lines.filter { $0.name == "EXDATE" }.flatMap { line in
                line.value.split(separator: ",").compactMap { part -> CalendarDay? in
                    time(ContentLines.Line(name: "EXDATE", parameters: line.parameters, value: String(part)))?.day
                }
            }
            recurrence?.exceptions = Array(Set(exceptions)).sorted()
        }
        let uid = first("UID").map { ContentLines.unescape($0.value) }
        let event = CalendarEvent(title: first("SUMMARY").map { ContentLines.unescape($0.value) } ?? "", start: start, end: end,
                                  location: first("LOCATION").map { ContentLines.unescape($0.value) } ?? "",
                                  notes: first("DESCRIPTION").map { ContentLines.unescape($0.value) } ?? "",
                                  recurrence: recurrence, source: .ics, uid: uid)
        let recurrenceID = first("RECURRENCE-ID").flatMap(time)?.day
        return (event, recurrenceID)
    }

    /// `20261204`, `20261204T093000`, `20261204T083000Z`, with `TZID=Europe/Berlin` or `VALUE=DATE`.
    static func time(_ line: ContentLines.Line) -> CalendarTime? {
        let value = line.value.trimmingCharacters(in: .whitespaces)
        let digits = value.filter(\.isNumber)
        guard digits.count >= 8, let year = Int(digits.prefix(4)), let month = Int(digits.dropFirst(4).prefix(2)), let day = Int(digits.dropFirst(6).prefix(2)),
              (1...12).contains(month), day >= 1, day <= FinanceDay.daysIn(year: year, month: month) else { return nil }
        let isDate = line.parameter("VALUE").contains { $0.uppercased() == "DATE" } || !value.contains("T")
        if isDate { return CalendarTime(day: CalendarDay(year: year, month: month, day: day)) }
        let clock = digits.dropFirst(8)
        let hour = Int(clock.prefix(2)) ?? 0
        let minute = Int(clock.dropFirst(2).prefix(2)) ?? 0
        let second = Int(clock.dropFirst(4).prefix(2)) ?? 0
        let zone: TimeZone?
        if value.uppercased().hasSuffix("Z") {
            zone = TimeZone(identifier: "UTC")
        } else if let id = line.parameter("TZID").first {
            // Outlook writes Windows names ("W. Europe Standard Time"); those it can't name stay in local time.
            zone = TimeZone(identifier: id) ?? windowsZones[id]
        } else {
            zone = nil
        }
        guard let zone, zone != FinanceDay.calendar.timeZone else {
            return CalendarTime(day: CalendarDay(year: year, month: month, day: day), minute: hour * 60 + minute)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)) else { return nil }
        return CalendarTime(date: date)
    }

    private static let windowsZones: [String: TimeZone] = [
        "W. Europe Standard Time": TimeZone(identifier: "Europe/Berlin")!,
        "Central Europe Standard Time": TimeZone(identifier: "Europe/Budapest")!,
        "Romance Standard Time": TimeZone(identifier: "Europe/Paris")!,
        "GMT Standard Time": TimeZone(identifier: "Europe/London")!,
        "UTC": TimeZone(identifier: "UTC")!,
    ]

    /// `PT1H30M`, `P1D`, `P2W`, `-PT15M` in minutes.
    static func minutes(ofDuration text: String) -> Int? {
        var text = text.uppercased().trimmingCharacters(in: .whitespaces)
        var sign = 1
        if text.hasPrefix("-") { sign = -1; text.removeFirst() } else if text.hasPrefix("+") { text.removeFirst() }
        guard text.hasPrefix("P") else { return nil }
        var total = 0
        var number = ""
        for character in text.dropFirst() {
            if character.isNumber { number.append(character); continue }
            let value = Int(number) ?? 0
            number = ""
            switch character {
            case "W": total += value * 7 * 1440
            case "D": total += value * 1440
            case "H": total += value * 60
            case "M": total += value
            case "S": total += value / 60
            default: break
            }
        }
        return sign * total
    }

    /// `FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;UNTIL=20270331T235959Z`. Rules beyond the four frequencies (by set position,
    /// the second Tuesday …) are read as far as they go: the frequency and interval stay.
    static func rule(_ text: String, start: CalendarDay) -> CalendarRecurrence? {
        var parts: [String: String] = [:]
        for part in text.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { parts[pair[0].uppercased()] = pair[1] }
        }
        let frequency: CalendarRecurrence.Frequency
        switch parts["FREQ"]?.uppercased() {
        case "DAILY": frequency = .daily
        case "WEEKLY": frequency = .weekly
        case "MONTHLY": frequency = .monthly
        case "YEARLY": frequency = .yearly
        default: return nil
        }
        let codes = ["MO": 1, "TU": 2, "WE": 3, "TH": 4, "FR": 5, "SA": 6, "SU": 7]
        let weekdays = frequency == .weekly ? (parts["BYDAY"] ?? "").split(separator: ",").compactMap { codes[String($0.suffix(2)).uppercased()] } : []
        let until = parts["UNTIL"].flatMap { time(ContentLines.Line(name: "UNTIL", parameters: [:], value: $0))?.day }
        return CalendarRecurrence(frequency: frequency, interval: Int(parts["INTERVAL"] ?? "") ?? 1, weekdays: weekdays, until: until,
                                  count: parts["COUNT"].flatMap { Int($0) })
    }

    // MARK: Writing

    /// A whole calendar as an `.ics` file. Times are floating (local wall-clock time), as the app keeps them.
    static func write(_ book: CalendarBook, now: Date = Date()) -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//LLM Designer//Kalender//DE", "CALSCALE:GREGORIAN",
                     "X-WR-CALNAME:" + ContentLines.escape(book.displayName)]
        let stamp = utcStamp(now)
        for event in book.events.sorted(by: { $0.startTime < $1.startTime }) {
            lines.append("BEGIN:VEVENT")
            lines.append("UID:" + ContentLines.escape(event.uid ?? "\(event.id.uuidString)@llmdesigner"))
            lines.append("DTSTAMP:" + stamp)
            if event.isAllDay {
                lines.append("DTSTART;VALUE=DATE:" + compact(event.start))
                lines.append("DTEND;VALUE=DATE:" + compact(event.end.adding(days: 1)))
            } else {
                lines.append("DTSTART:" + compact(event.startTime))
                lines.append("DTEND:" + compact(event.endTime))
            }
            lines.append("SUMMARY:" + ContentLines.escape(event.title))
            if !event.location.isEmpty { lines.append("LOCATION:" + ContentLines.escape(event.location)) }
            if !event.notes.isEmpty { lines.append("DESCRIPTION:" + ContentLines.escape(event.notes)) }
            if let rule = event.recurrence {
                lines.append("RRULE:" + ruleText(rule))
                if !rule.exceptions.isEmpty {
                    if event.isAllDay {
                        lines.append("EXDATE;VALUE=DATE:" + rule.exceptions.map { compact($0) }.joined(separator: ","))
                    } else {
                        lines.append("EXDATE:" + rule.exceptions.map { compact(CalendarTime(day: $0, minute: event.startMinute)) }.joined(separator: ","))
                    }
                }
            }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return ContentLines.join(lines)
    }

    static func ruleText(_ rule: CalendarRecurrence) -> String {
        let codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
        let frequency = switch rule.frequency {
        case .daily: "DAILY"
        case .weekly: "WEEKLY"
        case .monthly: "MONTHLY"
        case .yearly: "YEARLY"
        }
        var parts = ["FREQ=" + frequency]
        if rule.interval > 1 { parts.append("INTERVAL=\(rule.interval)") }
        if rule.frequency == .weekly, !rule.weekdays.isEmpty { parts.append("BYDAY=" + rule.weekdays.map { codes[$0 - 1] }.joined(separator: ",")) }
        if let until = rule.until {
            parts.append("UNTIL=" + compact(until))
        } else if let count = rule.count {
            parts.append("COUNT=\(count)")
        }
        return parts.joined(separator: ";")
    }

    static func compact(_ day: CalendarDay) -> String {
        String(format: "%04d%02d%02d", day.year, day.month, day.day)
    }

    static func compact(_ time: CalendarTime) -> String {
        guard let minute = time.minute else { return compact(time.day) }
        return compact(time.day) + String(format: "T%02d%02d00", minute / 60, minute % 60)
    }

    private static func utcStamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", parts.year ?? 2000, parts.month ?? 1, parts.day ?? 1, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}
