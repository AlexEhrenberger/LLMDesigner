import SwiftUI

/// Makes or changes an event. A series opened on one of its days changes as a whole or only on that day.
struct CalendarEventEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    @Environment(\.dismiss) private var dismiss
    let request: CalendarEditorRequest

    private enum EndRule: String, CaseIterable, Identifiable {
        case never, until, count
        var id: String { rawValue }
        var title: String {
            switch self {
            case .never: "nie"
            case .until: "am"
            case .count: "nach"
            }
        }
    }

    private enum Scope: Hashable { case series, occurrence }

    @State private var title: String
    @State private var calendarID: UUID
    @State private var allDay: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var location: String
    @State private var notes: String
    @State private var frequency: CalendarRecurrence.Frequency?
    @State private var interval: Int
    @State private var weekdays: Set<Int>
    @State private var endRule: EndRule
    @State private var until: Date
    @State private var count: Int
    @State private var scope: Scope = .series

    init(request: CalendarEditorRequest) {
        self.request = request
        let event = request.event
        // A series opened on one of its days shows that day, not the first of the series.
        let shift = request.occurrence.map { event.start.days(to: $0) } ?? 0
        let startTime = CalendarTime(day: event.start.adding(days: shift), minute: event.startMinute)
        let endTime = event.isAllDay ? CalendarTime(day: event.lastDay.adding(days: shift)) : CalendarTime(day: event.end.adding(days: shift), minute: event.endMinute)
        _title = State(initialValue: event.title)
        _calendarID = State(initialValue: request.calendarID)
        _allDay = State(initialValue: event.isAllDay)
        _start = State(initialValue: startTime.date)
        _end = State(initialValue: endTime.date)
        _location = State(initialValue: event.location)
        _notes = State(initialValue: event.notes)
        let rule = event.recurrence
        _frequency = State(initialValue: rule?.frequency)
        _interval = State(initialValue: rule?.interval ?? 1)
        _weekdays = State(initialValue: Set(rule?.weekdays ?? []))
        _endRule = State(initialValue: rule?.until != nil ? .until : rule?.count != nil ? .count : .never)
        _until = State(initialValue: (rule?.until ?? startTime.day.adding(months: 3)).date)
        _count = State(initialValue: rule?.count ?? 10)
    }

    private var isSeriesOccurrence: Bool { !request.isNew && request.occurrence != nil && request.event.recurrence != nil }

    private var problem: String? {
        let from = CalendarTime(date: start, allDay: allDay), to = CalendarTime(date: end, allDay: allDay)
        if to < from { return "Das Ende liegt vor dem Beginn." }
        if frequency != nil, endRule == .until, CalendarDay(until) < from.day { return "Die Wiederholung endet vor dem ersten Termin." }
        return nil
    }

    var body: some View {
        let imported = request.event.source == .ics
        StudioSheetFrame(title: request.isNew ? "Neuer Termin" : "Termin bearbeiten",
                         subtitle: imported ? "Aus einer Kalenderdatei übernommen. Ein erneuter Import derselben Datei überschreibt Änderungen hier." : nil,
                         width: 500, canSave: problem == nil, save: save) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Titel", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 14))
                if isSeriesOccurrence {
                    Picker("", selection: $scope) {
                        Text("Ganze Serie").tag(Scope.series)
                        Text("Nur am \(request.occurrence?.german ?? "")").tag(Scope.occurrence)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                StudioFormRow(label: "Kalender") {
                    Picker("", selection: $calendarID) {
                        ForEach(app.calendarList) { book in
                            Label {
                                Text(book.displayName)
                            } icon: {
                                Image(nsImage: book.color.swatch)
                            }
                            .tag(book.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
                StudioFormRow(label: "Ganztägig") {
                    Toggle("", isOn: $allDay).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                StudioFormRow(label: "Beginn") {
                    DatePicker("", selection: $start, displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                        .labelsHidden()
                        .datePickerStyle(.field)
                }
                StudioFormRow(label: "Ende") {
                    DatePicker("", selection: $end, displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                        .labelsHidden()
                        .datePickerStyle(.field)
                }
                StudioFormRow(label: "Ort") {
                    TextField("", text: $location, prompt: Text("Adresse, Raum oder Link"))
                        .textFieldStyle(.roundedBorder)
                }
                if !(isSeriesOccurrence && scope == .occurrence) {
                    recurrenceRows
                }
                StudioFormRow(label: "Notiz") {
                    TextEditor(text: $notes)
                        .font(.system(size: 12.5))
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .frame(height: 70)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.ink.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.border))
                }
                if let problem {
                    Text(problem)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.danger)
                        .padding(.leading, 114)
                }
            }
        } leading: {
            deleteControl
        }
        .onChange(of: start) { old, new in
            // The end moves with the start, so the length stays.
            end = end.addingTimeInterval(new.timeIntervalSince(old))
        }
        .onChange(of: frequency) { _, new in
            if new == .weekly, weekdays.isEmpty { weekdays = [CalendarDay(start).weekday] }
        }
    }

    @ViewBuilder private var recurrenceRows: some View {
        StudioFormRow(label: "Wiederholung") {
            HStack(spacing: 10) {
                Picker("", selection: $frequency) {
                    Text("Nie").tag(CalendarRecurrence.Frequency?.none)
                    ForEach(CalendarRecurrence.Frequency.allCases) { frequency in
                        Text(frequency.title).tag(Optional(frequency))
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                if let frequency {
                    Stepper(value: $interval, in: 1...99) {
                        Text(interval == 1 ? "jede(n) \(unit(frequency, 1))" : "alle \(interval) \(unit(frequency, interval))")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        if frequency == .weekly {
            StudioFormRow(label: "An") {
                HStack(spacing: 3) {
                    ForEach(1...7, id: \.self) { weekday in
                        let on = weekdays.contains(weekday)
                        Button {
                            if on { weekdays.remove(weekday) } else { weekdays.insert(weekday) }
                        } label: {
                            Text(CalendarDay.shortWeekdayNames[weekday - 1])
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(on ? Color.white : Theme.textSecondary)
                                .frame(width: 28, height: 22)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? Theme.accent : Theme.ink.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        if frequency != nil {
            StudioFormRow(label: "Endet") {
                HStack(spacing: 8) {
                    Picker("", selection: $endRule) {
                        ForEach(EndRule.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 80)
                    switch endRule {
                    case .never: EmptyView()
                    case .until:
                        DatePicker("", selection: $until, displayedComponents: [.date])
                            .labelsHidden()
                            .datePickerStyle(.field)
                    case .count:
                        Stepper(value: $count, in: 1...999) {
                            Text("\(count) \(count == 1 ? "Termin" : "Terminen")")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var deleteControl: some View {
        if !request.isNew {
            if isSeriesOccurrence, let day = request.occurrence {
                Menu("Löschen") {
                    Button("Nur am \(day.german)") { delete(occurrence: day) }
                    Button("Ganze Serie", role: .destructive) { delete(occurrence: nil) }
                }
                .menuStyle(.button)
                .fixedSize()
            } else {
                Button("Löschen", role: .destructive) { delete(occurrence: nil) }
            }
        }
    }

    private func unit(_ frequency: CalendarRecurrence.Frequency, _ count: Int) -> String {
        switch frequency {
        case .daily: count == 1 ? "Tag" : "Tage"
        case .weekly: count == 1 ? "Woche" : "Wochen"
        case .monthly: count == 1 ? "Monat" : "Monate"
        case .yearly: count == 1 ? "Jahr" : "Jahre"
        }
    }

    private var recurrence: CalendarRecurrence? {
        guard let frequency else { return nil }
        return CalendarRecurrence(frequency: frequency, interval: interval,
                                  weekdays: frequency == .weekly ? weekdays.sorted() : [],
                                  until: endRule == .until ? CalendarDay(until) : nil,
                                  count: endRule == .count ? count : nil,
                                  exceptions: request.event.recurrence?.exceptions ?? [])
    }

    private func save() {
        let from = CalendarTime(date: start, allDay: allDay), to = CalendarTime(date: end, allDay: allDay)
        var event = request.event
        event.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        event.location = location.trimmingCharacters(in: .whitespacesAndNewlines)
        event.notes = notes
        event.startMinute = from.minute
        event.endMinute = to.minute

        if request.isNew {
            event.start = from.day
            event.end = to.day
            event.recurrence = recurrence
            app.addCalendarEvent(event, to: calendarID, undo: undoManager)
            return
        }
        if isSeriesOccurrence, scope == .occurrence, let day = request.occurrence {
            // The day leaves the series as an event of its own and takes the changes.
            guard var single = app.detachCalendarOccurrence(event.id, in: request.calendarID, day: day, undo: undoManager) else { return }
            single.title = event.title
            single.location = event.location
            single.notes = event.notes
            single.start = from.day
            single.startMinute = from.minute
            single.end = to.day
            single.endMinute = to.minute
            app.updateCalendarEvent(single, in: request.calendarID, moveTo: calendarID, undo: undoManager)
            return
        }
        // The whole event, or the whole series: moving the shown day moves the series by as many days.
        let shown = request.occurrence ?? request.event.start
        let shift = shown.days(to: from.day)
        event.start = request.event.start.adding(days: shift)
        event.end = event.start.adding(days: from.day.days(to: to.day))
        var rule = recurrence
        if shift != 0, var moved = rule {
            moved.exceptions = moved.exceptions.map { $0.adding(days: shift) }
            if let until = moved.until, request.event.recurrence?.until == until { moved.until = until.adding(days: shift) }
            rule = moved
        }
        event.recurrence = rule
        app.updateCalendarEvent(event, in: request.calendarID, moveTo: calendarID, undo: undoManager)
    }

    private func delete(occurrence: CalendarDay?) {
        app.deleteCalendarEvent(request.event.id, in: request.calendarID, occurrence: occurrence, undo: undoManager)
        dismiss()
    }
}
