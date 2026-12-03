import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What the calendar shows: the view, the period around `focus`, the chosen day and the search.
@MainActor
@Observable
final class CalendarStudioModel {
    var mode: CalendarViewMode = .month
    /// A day in the period shown: its month, its week.
    var focus: CalendarDay = .today
    /// The day whose events the month view lists beside the grid; new events start on it.
    var selected: CalendarDay = .today
    var query = ""
    /// The other calendars' events next to the open one's.
    var showsAll = true
    var showsBirthdays = true
    var editor: CalendarEditorRequest?
    /// What the last import or export did; shown until it is closed.
    var message: String?
    var messageIsError = false

    /// The days the current view covers. A search in the list looks a year back and two ahead.
    var range: (lower: CalendarDay, upper: CalendarDay) {
        switch mode {
        case .month:
            let grid = CalendarMonthGrid(month: focus)
            return (grid.days.first ?? focus, grid.days.last ?? focus)
        case .week:
            return (focus.weekStart, focus.weekStart.adding(days: 6))
        case .list:
            if isSearching { return (CalendarDay.today.adding(days: -365), CalendarDay.today.adding(days: 730)) }
            return (focus.firstOfMonth, focus.lastOfMonth)
        }
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var title: String {
        switch mode {
        case .month: return focus.monthTitle
        case .week:
            let start = focus.weekStart, end = start.adding(days: 6)
            return "KW \(start.weekOfYear) · \(start.short) – \(end.german)"
        case .list: return isSearching ? "Suche" : focus.monthTitle
        }
    }

    /// One month, one week or one month of the list forward or back.
    func step(_ direction: Int) {
        switch mode {
        case .month, .list:
            focus = focus.firstOfMonth.adding(months: direction)
            selected = focus.firstOfMonth <= .today && .today <= focus.lastOfMonth ? .today : focus.firstOfMonth
        case .week:
            focus = focus.adding(days: 7 * direction)
            selected = selected.adding(days: 7 * direction)
        }
    }

    func showToday() {
        focus = .today
        selected = .today
    }
}

/// The event editor's subject: an event of a calendar (a draft for a new one) and, for a series opened on one of
/// its days, that day.
struct CalendarEditorRequest: Identifiable {
    let id = UUID()
    var calendarID: UUID
    var event: CalendarEvent
    var isNew: Bool
    var occurrence: CalendarDay?
}

/// The calendar studio: the open calendar (and, if wanted, all others and the contacts' birthdays) as a month grid,
/// a week with hours or a list of days.
struct CalendarStudioScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    @State private var model = CalendarStudioModel()

    var body: some View {
        let book = app.currentCalendar
        VStack(spacing: 0) {
            StudioTopBar(symbol: book?.symbol ?? StudioApplication.calendar.symbol, title: book?.displayName ?? "Kalender", detail: detail(book),
                         close: { app.closeCalendarStudio() }) {
                StudioTabPicker(tabs: CalendarViewMode.allCases, selection: $model.mode, title: \.title, symbol: \.symbol)
            } trailing: {
                if let book {
                    CalendarShowMenu(model: model)
                    IconButton(systemName: "square.and.arrow.down", help: "Kalenderdatei (.ics) importieren …", size: 13, frameSize: Theme.titleBarControlSize) {
                        importFile(into: book.id)
                    }
                    IconButton(systemName: "square.and.arrow.up", help: "„\(book.displayName)“ als .ics exportieren …", size: 13, frameSize: Theme.titleBarControlSize) {
                        CalendarFiles.export(book.id, app: app) { report($0, $1) }
                    }
                    IconButton(systemName: "plus", help: "Neuer Termin", size: 13, frameSize: Theme.titleBarControlSize) {
                        newEvent(on: model.selected, minute: nil)
                    }
                }
                PowerButton()
            }
            if let book {
                CalendarNavigationBar(model: model, book: book)
                if let message = model.message {
                    CalendarMessageBar(text: message, isError: model.messageIsError) { model.message = nil }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
                let range = model.range
                let occurrences = app.calendarOccurrences(from: range.lower, to: range.upper, calendars: model.showsAll ? nil : [book.id],
                                                          birthdays: model.showsBirthdays, query: model.query)
                Group {
                    switch model.mode {
                    case .month: CalendarMonthView(model: model, occurrences: occurrences, open: open, newEvent: newEvent)
                    case .week: CalendarWeekView(model: model, occurrences: occurrences, open: open, newEvent: newEvent)
                    case .list: CalendarListView(model: model, occurrences: occurrences, open: open)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                StudioEmptyState(symbol: StudioApplication.calendar.symbol, title: "Kein Kalender",
                                 text: "Lege einen Kalender an, etwa „Privat“, „Arbeit“ oder „Uni“. Jeder Kalender erscheint als Collection in der Seitenleiste; Termine aus anderen Programmen kommen über eine .ics-Datei herein.",
                                 actionTitle: "Kalender anlegen") {
                    app.newCalendar()
                }
            }
        }
        .background(Theme.canvas)
        .sheet(item: $model.editor) { request in
            CalendarEventEditor(request: request)
                .environment(app)
        }
        .onAppear {
            let settings = app.settings
            if let mode = settings.string(forKey: CalendarSettings.modeKey).flatMap(CalendarViewMode.init(rawValue:)) { model.mode = mode }
            model.showsAll = settings.object(forKey: CalendarSettings.allKey) as? Bool ?? true
            model.showsBirthdays = settings.object(forKey: CalendarSettings.birthdaysKey) as? Bool ?? true
            take(app.calendarStudioCommand)
        }
        .onChange(of: app.calendarStudioCommand) { _, command in take(command) }
        .onChange(of: model.mode) { _, mode in app.settings.set(mode.rawValue, forKey: CalendarSettings.modeKey) }
        .onChange(of: model.showsAll) { _, value in app.settings.set(value, forKey: CalendarSettings.allKey) }
        .onChange(of: model.showsBirthdays) { _, value in app.settings.set(value, forKey: CalendarSettings.birthdaysKey) }
    }

    private func detail(_ book: CalendarBook?) -> String {
        guard let book else { return "" }
        let count = book.events.count
        var parts = ["\(count) \(count == 1 ? "Termin" : "Termine")"]
        if model.showsAll, app.calendarList.count > 1 { parts.append("alle \(app.calendarList.count) Kalender sichtbar") }
        return parts.joined(separator: " · ")
    }

    private func take(_ command: CalendarStudioCommand?) {
        guard let command else { return }
        if let mode = command.mode { model.mode = mode }
        if let day = command.day {
            model.focus = day
            model.selected = day
        }
        if let id = command.event, let found = app.findCalendarEvent(id) {
            model.focus = found.event.start
            model.selected = found.event.start
            model.editor = CalendarEditorRequest(calendarID: found.calendar.id, event: found.event, isNew: false)
        }
        app.calendarStudioCommand = nil
    }

    /// An event opens in the editor; a birthday opens its contact in the address book.
    private func open(_ occurrence: CalendarOccurrence) {
        switch occurrence.kind {
        case .birthday(let contact, let book, _):
            app.openContactsStudio(ContactsStudioCommand(contact: contact), book: book)
        case .event:
            guard let calendarID = occurrence.calendarID else { return }
            model.editor = CalendarEditorRequest(calendarID: calendarID, event: occurrence.event, isNew: false,
                                                 occurrence: occurrence.isRecurring ? occurrence.day : nil)
        }
    }

    /// A draft on a day: at the given minute, else at nine (today at the next full hour).
    private func newEvent(on day: CalendarDay, minute: Int?) {
        guard let book = app.currentCalendar else { return }
        var start = minute ?? 9 * 60
        if minute == nil, day == .today {
            let now = CalendarTime(date: Date())
            start = min(23 * 60, ((now.minute ?? 0) / 60 + 1) * 60)
        }
        let event = CalendarEvent(title: "", start: CalendarTime(day: day, minute: start))
        model.selected = day
        model.editor = CalendarEditorRequest(calendarID: book.id, event: event, isNew: true)
    }

    private func importFile(into id: UUID) {
        CalendarFiles.importFiles(into: id, app: app, undo: undoManager) { report($0, $1) }
    }

    private func report(_ message: String, _ isError: Bool) {
        model.message = message
        model.messageIsError = isError
    }
}

/// Which calendars and whether the birthdays show.
private struct CalendarShowMenu: View {
    @Bindable var model: CalendarStudioModel

    var body: some View {
        IconMenu(systemName: "line.3.horizontal.decrease.circle", help: "Was der Kalender zeigt", size: 13, frameSize: Theme.titleBarControlSize) {
            Toggle("Termine aller Kalender zeigen", isOn: $model.showsAll)
            Toggle("Geburtstage aus den Adressbüchern zeigen", isOn: $model.showsBirthdays)
        }
    }
}

/// ‹ Heute › with the period's name, the legend of the visible calendars and the search.
private struct CalendarNavigationBar: View {
    @Environment(AppModel.self) private var app
    @Bindable var model: CalendarStudioModel
    let book: CalendarBook
    @State private var width: CGFloat = 900

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                IconButton(systemName: "chevron.left", help: "Zurück", size: 12, frameSize: 26) { withAnimation(.snappy(duration: 0.2)) { model.step(-1) } }
                Button("Heute") { withAnimation(.snappy(duration: 0.2)) { model.showToday() } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                IconButton(systemName: "chevron.right", help: "Weiter", size: 12, frameSize: 26) { withAnimation(.snappy(duration: 0.2)) { model.step(1) } }
            }
            Text(model.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .padding(.leading, 6)
            Spacer(minLength: 8)
            if width > 760, model.showsAll {
                CalendarLegend(current: book.id, showsBirthdays: model.showsBirthdays)
            }
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                TextField("Termine suchen", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .onSubmit { if model.isSearching { model.mode = .list } }
                if model.isSearching {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)) }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: width > 640 ? 200 : 140, height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.ink.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.border))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// The colours of the calendars in view, so a chip can be told apart without opening it.
private struct CalendarLegend: View {
    @Environment(AppModel.self) private var app
    let current: UUID
    let showsBirthdays: Bool

    var body: some View {
        let books = app.calendarList
        if books.count > 1 || showsBirthdays {
            HStack(spacing: 10) {
                ForEach(books) { book in
                    HStack(spacing: 4) {
                        Circle().fill(book.color.color).frame(width: 7, height: 7)
                        Text(book.displayName)
                            .font(.system(size: 11, weight: book.id == current ? .semibold : .regular))
                            .foregroundStyle(book.id == current ? Theme.textPrimary : Theme.textSecondary)
                            .lineLimit(1)
                    }
                    .help(book.id == current ? "Offener Kalender: neue Termine kommen hierhin" : book.displayName)
                }
                if showsBirthdays, !app.addressBookList.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "gift").font(.system(size: 9.5))
                        Text("Geburtstage").font(.system(size: 11))
                    }
                    .foregroundStyle(Theme.textSecondary)
                }
            }
            .fixedSize()
        }
    }
}

struct CalendarMessageBar: View {
    let text: String
    let isError: Bool
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle" : "checkmark.circle")
                .foregroundStyle(isError ? Theme.danger : Theme.success)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.textTertiary)
                .help("Meldung schließen")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill((isError ? Theme.danger : Theme.success).opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border))
    }
}

/// The open and save panels for `.ics` files.
@MainActor
enum CalendarFiles {
    static var contentTypes: [UTType] {
        [UTType(filenameExtension: "ics"), .calendarEvent].compactMap { $0 }
    }

    static func importFiles(into id: UUID?, app: AppModel, undo: UndoManager?, report: @escaping (String, Bool) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Kalenderdatei importieren"
        panel.message = "Wähle eine oder mehrere .ics-Dateien, etwa aus Apple Kalender, Google oder Outlook. Termine, die es schon gibt, werden nicht doppelt angelegt."
        panel.allowedContentTypes = contentTypes
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var messages: [String] = []
        for url in panel.urls {
            do {
                let summary = try app.importCalendarFile(Data(contentsOf: url), into: id, undo: undo)
                messages.append("\(url.lastPathComponent): \(summary.message)")
            } catch {
                report("\(url.lastPathComponent): \(error.localizedDescription)", true)
                return
            }
        }
        report(messages.joined(separator: "\n"), false)
    }

    static func export(_ id: UUID, app: AppModel, report: @escaping (String, Bool) -> Void) {
        guard let file = app.exportCalendarFile(id) else { return }
        let panel = NSSavePanel()
        panel.title = "Kalender exportieren"
        panel.nameFieldStringValue = file.fileName + ".ics"
        panel.allowedContentTypes = contentTypes
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(file.text.utf8).write(to: url, options: .atomic)
            report("Gesichert als \(url.lastPathComponent).", false)
        } catch {
            report("Die Datei ließ sich nicht schreiben: \(error.localizedDescription)", true)
        }
    }
}
