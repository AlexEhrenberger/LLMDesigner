import SwiftUI

/// The calendar in small: what is on in the next two weeks across all calendars, with the birthdays. Each entry
/// drags into a document or the chat as a line of text; a click opens it in the calendar. A quick line adds an event.
struct PowerCalendar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    @State private var title = ""
    @State private var start = Self.nextHour

    var body: some View {
        let query = app.power.query.trimmingCharacters(in: .whitespaces)
        let _ = app.calendars.loadIfNeeded()
        // The search looks a year back and two ahead; without one, the next fourteen days.
        let lower = query.isEmpty ? CalendarDay.today : CalendarDay.today.adding(days: -365)
        let upper = query.isEmpty ? CalendarDay.today.adding(days: 13) : CalendarDay.today.adding(days: 730)
        let occurrences = app.calendarOccurrences(from: lower, to: upper, birthdays: true, query: query)
        let days = Dictionary(grouping: occurrences) { max($0.day, lower) }.sorted { $0.key < $1.key }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                if query.isEmpty { quickAdd }
                ForEach(days, id: \.key) { day, items in
                    StudioSectionHeader(title: day == .today ? "Heute · \(day.weekdayName)" : day.longGerman, symbol: day == .today ? "sun.max" : nil, count: items.count)
                    ForEach(items.sorted(by: CalendarOccurrence.ordered)) { occurrence in row(occurrence) }
                }
                if occurrences.isEmpty {
                    PowerEmpty(text: query.isEmpty ? (app.calendarList.isEmpty ? "Noch kein Kalender. Lege oben einen Termin an oder öffne den Kalender." : "In den nächsten zwei Wochen steht nichts an.")
                                                   : "Kein Termin passt zur Suche.")
                }
                Button {
                    app.openCalendarStudio()
                } label: {
                    Label("Kalender", systemImage: "arrow.up.forward.app").font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .padding(10)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
    }

    private static var nextHour: Date {
        let now = CalendarTime(date: Date())
        return CalendarTime(day: now.day, minute: min(23 * 60, ((now.minute ?? 0) / 60 + 1) * 60)).date
    }

    private var quickAdd: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Neuer Termin" + (app.currentCalendar.map { " in „\($0.displayName)“" } ?? ""))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField("Titel", text: $title)
                .textFieldStyle(.roundedBorder)
                .onSubmit(add)
            HStack {
                DatePicker("", selection: $start, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.field)
                Spacer(minLength: 0)
                Button("Anlegen", action: add)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.035)))
        .padding(.bottom, 6)
    }

    private func add() {
        let text = title.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let book = app.currentCalendar ?? app.newCalendar(open: false)
        let made = app.addCalendarEvent(CalendarEvent(title: text, start: CalendarTime(date: start)), to: book.id, undo: undoManager)
        app.power.lastChange = PowerAccess.Change(label: "Termin angelegt") { [weak app] in
            app?.deleteCalendarEvent(made.id, in: book.id)
        }
        title = ""
    }

    private func row(_ occurrence: CalendarOccurrence) -> some View {
        let line = Self.line(occurrence)
        return Button {
            switch occurrence.kind {
            case .birthday(let contact, let book, _):
                app.openContactsStudio(ContactsStudioCommand(contact: contact), book: book)
            case .event:
                app.openCalendarStudio(CalendarStudioCommand(day: occurrence.day, event: occurrence.isRecurring ? nil : occurrence.event.id), calendar: occurrence.calendarID)
            }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(occurrence.tint)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(occurrence.event.displayTitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(occurrence.timeText + (occurrence.event.location.isEmpty ? "" : " · \(occurrence.event.location)"))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .powerDrag(markdown: line, plain: line)
        .help("Klicken: im Kalender öffnen · Ziehen: als Text")
    }

    /// "Fr, 04.12.2026, 09:30–10:15: Zahnarzt (Praxis Dr. Weber)"
    static func line(_ occurrence: CalendarOccurrence) -> String {
        let place = occurrence.event.location.isEmpty ? "" : " (\(occurrence.event.location))"
        return "\(occurrence.day.shortWeekdayName), \(occurrence.day.german), \(occurrence.timeText): \(occurrence.event.displayTitle)\(place)"
    }
}
