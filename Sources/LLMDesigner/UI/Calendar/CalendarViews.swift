import SwiftUI

/// The weeks a month view shows: from the Monday of the first week to the Sunday of the last.
struct CalendarMonthGrid {
    let month: CalendarDay

    var days: [CalendarDay] {
        let start = month.firstOfMonth.weekStart
        let count = start.days(to: month.lastOfMonth) + 1
        let weeks = (count + 6) / 7
        return (0..<weeks * 7).map { start.adding(days: $0) }
    }
}

extension CalendarOccurrence {
    var tint: Color { color.color }

    /// Title, time, calendar and place for the tooltip.
    var help: String {
        var lines = [event.displayTitle, "\(day.longGerman) · \(timeText)", calendarName]
        if !event.location.isEmpty { lines.append(event.location) }
        if let rule = event.recurrence { lines.append(rule.summary) }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Month

struct CalendarMonthView: View {
    @Bindable var model: CalendarStudioModel
    let occurrences: [CalendarOccurrence]
    let open: (CalendarOccurrence) -> Void
    let newEvent: (CalendarDay, Int?) -> Void
    @State private var width: CGFloat = 1000

    var body: some View {
        let days = CalendarMonthGrid(month: model.focus).days
        let weeks = max(1, days.count / 7)
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(CalendarDay.shortWeekdayNames, id: \.self) { name in
                        Text(name)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 5)
                GeometryReader { proxy in
                    let rowHeight = proxy.size.height / CGFloat(weeks)
                    // How many chips a cell has room for under its number.
                    let fits = max(0, Int((rowHeight - 30) / 18))
                    VStack(spacing: 0) {
                        ForEach(0..<weeks, id: \.self) { week in
                            HStack(spacing: 0) {
                                ForEach(days[(week * 7)..<(week * 7 + 7)], id: \.self) { day in
                                    CalendarMonthCell(day: day, inMonth: day.month == model.focus.month, isSelected: day == model.selected,
                                                      occurrences: occurrences.filter { $0.covers(day) }, fits: fits,
                                                      select: { model.selected = day }, open: open, newEvent: { newEvent(day, nil) })
                                }
                            }
                            .frame(height: rowHeight)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
            }
            if width > 820 {
                CalendarDayPanel(day: model.selected, occurrences: occurrences.filter { $0.covers(model.selected) }, open: open, newEvent: newEvent)
                    .frame(width: 260)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

private struct CalendarMonthCell: View {
    let day: CalendarDay
    let inMonth: Bool
    let isSelected: Bool
    let occurrences: [CalendarOccurrence]
    let fits: Int
    let select: () -> Void
    let open: (CalendarOccurrence) -> Void
    let newEvent: () -> Void

    var body: some View {
        let isToday = day == .today
        // With too many, the last line says how many more there are.
        let shown = occurrences.count > fits ? max(0, fits - 1) : occurrences.count
        VStack(alignment: .leading, spacing: 2) {
            Text("\(day.day)")
                .font(.system(size: 11.5, weight: isToday ? .bold : .medium).monospacedDigit())
                .foregroundStyle(isToday ? Color.white : inMonth ? Theme.textPrimary : Theme.textTertiary)
                .frame(minWidth: 20, minHeight: 20)
                .background(Circle().fill(isToday ? Theme.accent : .clear))
            ForEach(occurrences.prefix(shown)) { occurrence in
                CalendarChip(occurrence: occurrence, day: day) { open(occurrence) }
            }
            if occurrences.count > shown {
                Button(action: select) {
                    Text(shown == 0 ? "\(occurrences.count) \(occurrences.count == 1 ? "Termin" : "Termine")" : "+\(occurrences.count - shown) weitere")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.leading, 4)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isSelected ? Theme.selection : inMonth ? Color.clear : Theme.ink.opacity(0.025))
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 0.5) }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 0.5) }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: newEvent)
        .onTapGesture(perform: select)
        .contextMenu {
            Button("Neuer Termin am \(day.german)", systemImage: "plus", action: newEvent)
        }
    }
}

/// One line for an occurrence in a month cell or the week's all-day row.
struct CalendarChip: View {
    let occurrence: CalendarOccurrence
    let day: CalendarDay
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if occurrence.isBirthday {
                    Image(systemName: "gift")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(occurrence.tint)
                } else if !occurrence.isAllDay {
                    Circle().fill(occurrence.tint).frame(width: 6, height: 6)
                    if occurrence.startTime.day == day {
                        Text(CalendarClock.text(occurrence.startTime.minute ?? 0))
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                Text(occurrence.event.displayTitle)
                    .font(.system(size: 11, weight: occurrence.isAllDay ? .medium : .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .frame(height: 16)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(occurrence.isAllDay ? occurrence.tint.opacity(hovering ? 0.32 : 0.22) : hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(occurrence.help)
    }
}

/// The chosen day beside the month grid, with everything on it.
private struct CalendarDayPanel: View {
    let day: CalendarDay
    let occurrences: [CalendarOccurrence]
    let open: (CalendarOccurrence) -> Void
    let newEvent: (CalendarDay, Int?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day == .today ? "Heute · \(day.weekdayName)" : day.weekdayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(day == .today ? Theme.accent : Theme.textTertiary)
                    Text("\(day.day). \(CalendarDay.monthNames[day.month - 1]) \(String(day.year))")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer(minLength: 0)
                IconButton(systemName: "plus", help: "Neuer Termin an diesem Tag", size: 12, frameSize: 26) { newEvent(day, nil) }
            }
            .padding(12)
            Divider()
            if occurrences.isEmpty {
                Text("Keine Termine. Ein Doppelklick auf einen Tag legt einen an.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(12)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(occurrences) { occurrence in
                            CalendarOccurrenceRow(occurrence: occurrence) { open(occurrence) }
                        }
                    }
                    .padding(6)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
    }
}

/// An occurrence with its time, place and calendar, for the day panel and the list.
struct CalendarOccurrenceRow: View {
    let occurrence: CalendarOccurrence
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let event = occurrence.event
        Button(action: action) {
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(occurrence.tint)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if occurrence.isBirthday {
                            Image(systemName: "gift").font(.system(size: 10.5)).foregroundStyle(occurrence.tint)
                        }
                        Text(event.displayTitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                        if occurrence.isRecurring {
                            Image(systemName: "repeat").font(.system(size: 9.5)).foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Text("\(occurrence.timeText) · \(occurrence.calendarName)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if !event.location.isEmpty {
                        Label(event.location, systemImage: "mappin.and.ellipse")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(occurrence.isBirthday ? "Kontakt im Adressbuch öffnen" : "Termin bearbeiten")
    }
}

// MARK: - Week

struct CalendarWeekView: View {
    @Bindable var model: CalendarStudioModel
    let occurrences: [CalendarOccurrence]
    let open: (CalendarOccurrence) -> Void
    let newEvent: (CalendarDay, Int?) -> Void
    private let hourHeight: CGFloat = 44
    private let gutter: CGFloat = 46

    var body: some View {
        let days = (0..<7).map { model.focus.weekStart.adding(days: $0) }
        let allDay = days.map { day in occurrences.filter { $0.isAllDay && $0.covers(day) } }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: gutter)
                ForEach(days, id: \.self) { day in
                    let isToday = day == .today
                    Button { model.selected = day } label: {
                        HStack(spacing: 5) {
                            Text(day.shortWeekdayName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                            Text("\(day.day)")
                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(isToday ? Color.white : Theme.textPrimary)
                                .frame(minWidth: 22, minHeight: 22)
                                .background(Circle().fill(isToday ? Theme.accent : .clear))
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { Button("Neuer Termin am \(day.german)", systemImage: "plus") { newEvent(day, nil) } }
                }
            }
            .frame(height: 30)
            if allDay.contains(where: { !$0.isEmpty }) {
                HStack(alignment: .top, spacing: 0) {
                    Text("ganztägig")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(width: gutter - 6, alignment: .trailing)
                        .padding(.trailing, 6)
                        .padding(.top, 3)
                    ForEach(0..<7, id: \.self) { index in
                        VStack(spacing: 2) {
                            ForEach(allDay[index].prefix(3)) { occurrence in
                                CalendarChip(occurrence: occurrence, day: days[index]) { open(occurrence) }
                            }
                            if allDay[index].count > 3 {
                                Text("+\(allDay[index].count - 3) weitere")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                        .padding(2)
                        .frame(maxWidth: .infinity, alignment: .top)
                        .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 0.5) }
                    }
                }
                .padding(.vertical, 2)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(hour == 0 ? "" : String(format: "%02d:00", hour))
                                    .font(.system(size: 10).monospacedDigit())
                                    .foregroundStyle(Theme.textTertiary)
                                    .frame(width: gutter - 6, height: hourHeight, alignment: .topTrailing)
                                    .offset(y: -6)
                                    .id(hour)
                            }
                        }
                        .padding(.trailing, 6)
                        ForEach(days, id: \.self) { day in
                            CalendarWeekDayColumn(day: day, slots: CalendarDayLayout.slots(occurrences, on: day), hourHeight: hourHeight,
                                                  open: open, newEvent: newEvent)
                        }
                    }
                    .frame(height: hourHeight * 24)
                    .padding(.top, 8)
                }
                // The working day in view first; the night stays a scroll away.
                .onAppear { proxy.scrollTo(7, anchor: .top) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }
}

private struct CalendarWeekDayColumn: View {
    let day: CalendarDay
    let slots: [CalendarDayLayout.Slot]
    let hourHeight: CGFloat
    let open: (CalendarOccurrence) -> Void
    let newEvent: (CalendarDay, Int?) -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { _ in
                        Rectangle().fill(Theme.border).frame(height: 0.5).frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                ForEach(slots, id: \.occurrence.id) { slot in
                    let columnWidth = width / CGFloat(max(1, slot.columns))
                    CalendarWeekBlock(slot: slot, hourHeight: hourHeight) { open(slot.occurrence) }
                        .frame(width: max(0, columnWidth - 2), height: max(14, CGFloat(slot.end - slot.start) / 60 * hourHeight - 2))
                        .offset(x: CGFloat(slot.column) * columnWidth + 1, y: CGFloat(slot.start) / 60 * hourHeight + 1)
                }
                if day == .today {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        let minute = CalendarTime(date: context.date).minute ?? 0
                        Rectangle()
                            .fill(Theme.danger)
                            .frame(width: width, height: 1.5)
                            .offset(y: CGFloat(minute) / 60 * hourHeight)
                    }
                }
            }
            .frame(width: width, height: proxy.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            // A double click on an empty hour starts an event at that half hour.
            .onTapGesture(count: 2) { location in
                let minute = Int(location.y / hourHeight * 2) * 30
                newEvent(day, min(23 * 60 + 30, max(0, minute)))
            }
        }
        .background(day == .today ? Theme.accent.opacity(0.04) : Color.clear)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 0.5) }
    }
}

private struct CalendarWeekBlock: View {
    let slot: CalendarDayLayout.Slot
    let hourHeight: CGFloat
    let action: () -> Void

    var body: some View {
        let occurrence = slot.occurrence
        let height = CGFloat(slot.end - slot.start) / 60 * hourHeight
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(occurrence.event.displayTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(height > 40 ? 2 : 1)
                if height > 30 {
                    Text("\(CalendarClock.text(slot.start))–\(CalendarClock.text(slot.end))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                if height > 56, !occurrence.event.location.isEmpty {
                    Text(occurrence.event.location)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.leading, 7)
            .padding(.trailing, 4)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(occurrence.tint.opacity(0.2)))
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(occurrence.tint).frame(width: 3).padding(.vertical, 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(occurrence.help)
    }
}

// MARK: - List

struct CalendarListView: View {
    @Bindable var model: CalendarStudioModel
    let occurrences: [CalendarOccurrence]
    let open: (CalendarOccurrence) -> Void

    private struct DayGroup: Identifiable {
        var day: CalendarDay
        var items: [CalendarOccurrence]
        var id: CalendarDay { day }
    }

    var body: some View {
        let range = model.range
        // An event that began before the period is listed on its first day in it, not on every day it lasts.
        let groups = Dictionary(grouping: occurrences) { max($0.day, range.lower) }
            .map { DayGroup(day: $0.key, items: $0.value.sorted(by: CalendarOccurrence.ordered)) }
            .sorted { $0.day < $1.day }
        if groups.isEmpty {
            StudioEmptyState(symbol: model.isSearching ? "magnifyingglass" : StudioApplication.calendar.symbol,
                             title: model.isSearching ? "Nichts gefunden" : "Keine Termine",
                             text: model.isSearching ? "Kein Termin im letzten Jahr und in den nächsten zwei Jahren passt zu „\(model.query)“."
                                                     : "Im \(model.focus.monthTitle) steht nichts an. Neue Termine legt „+“ oben an.")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(group.day.longGerman)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(group.day == .today ? Theme.accent : Theme.textSecondary)
                                    if group.day == .today {
                                        Text("Heute")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Theme.accent))
                                    }
                                }
                                .padding(.leading, 8)
                                .padding(.bottom, 2)
                                ForEach(group.items) { occurrence in
                                    CalendarOccurrenceRow(occurrence: occurrence) { open(occurrence) }
                                }
                            }
                            .id(group.day)
                        }
                    }
                    .frame(maxWidth: 760, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
                }
                .onAppear {
                    // Today's (or the next) day in view: what is past stays above.
                    if let next = groups.first(where: { $0.day >= .today }), next.day != groups.first?.day {
                        proxy.scrollTo(next.day, anchor: .top)
                    }
                }
            }
        }
    }
}
