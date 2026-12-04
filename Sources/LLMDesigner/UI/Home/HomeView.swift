import SwiftUI

/// The start page: on top the same greeting and composer as the empty chat page, below them the agents' terminal,
/// the applications as panels and what was open lately. Writing in the composer begins a chat; a panel opens its application.
struct HomeView: View {
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    NewChatStart()
                        // The composer stays about where the empty chat page has it, a little higher, so the
                        // panels show below it.
                        .padding(.top, max(28, geometry.size.height * 0.16))
                    // What the models do for the app, between the composer and the applications.
                    HomeAgentsSection()
                        .padding(.top, 34)
                    HomeApplicationsSection()
                        .padding(.top, 30)
                    HomeRecentSection()
                        .padding(.top, 30)
                }
                .frame(maxWidth: 720)
                .padding(.horizontal, 28)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.automatic)
        }
    }
}

/// A section's small heading, as in the studios.
struct HomeSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Theme.textTertiary)
            .textCase(.uppercase)
    }
}

// MARK: Applications

/// Every application as a panel: symbol, name and what it is for. A click does what the "Neu" menu does.
private struct HomeApplicationsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HomeSectionTitle(title: "Applikationen")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 10)], spacing: 10) {
                ForEach(StudioApplication.allCases.filter(\.isAvailable)) { application in
                    ApplicationPanel(application: application)
                }
            }
        }
    }
}

private struct ApplicationPanel: View {
    @Environment(AppModel.self) private var app
    let application: StudioApplication
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { app.openApplication(application) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: application.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent.opacity(hovering ? 0.2 : 0.13)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(application.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(application.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            // One height for all, so the rows line up whatever the length of the line below the name.
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: 68, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(hovering ? Theme.hover : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
        .help(application.menuTitle)
    }
}

// MARK: Recently opened

/// What was open lately: documents, presentations, notes, calendars, address books, accounts and the like, newest
/// first. A click opens it where it was.
private struct HomeRecentSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let entries = app.recentHomeEntries(limit: 8)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HomeSectionTitle(title: "Zuletzt geöffnet")
                Spacer()
                if !entries.isEmpty {
                    Button("Liste leeren") { clear() }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                        .help("Leert die Liste; die Dokumente und alles andere bleiben. ⌘Z holt die Liste zurück.")
                }
            }
            if entries.isEmpty {
                Text("Hier erscheint, was du in den Applikationen öffnest: Dokumente, Präsentationen, Notes, Kalender und mehr.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 1) {
                    ForEach(entries) { entry in
                        RecentRow(entry: entry)
                    }
                }
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border))
            }
        }
    }

    private func clear() {
        let before = app.clearRecentItems()
        guard let undoManager = MainWindow.window?.undoManager else { return }
        undoManager.registerUndo(withTarget: app) { app in app.setRecentItems(before) }
        undoManager.setActionName("Liste leeren")
    }
}

struct RecentRow: View {
    @Environment(AppModel.self) private var app
    let entry: HomeRecentEntry
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { _ = app.openRecent(entry.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: entry.isLocked ? "lock.fill" : entry.symbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(entry.color?.color ?? Theme.accent)
                    .frame(width: 22)
                Text(entry.title)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .layoutPriority(1)
                // A calendar called "Kalender" would read "Kalender Kalender".
                if entry.detail != entry.title {
                    Text(entry.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                // Redrawn every minute, so "vor 2 Minuten" doesn't stay while the page stays open.
                TimelineView(.everyMinute) { context in
                    Text(Self.openedText(entry.item.openedAt, now: context.date))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering && !entry.isLocked ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(entry.isLocked)
        .opacity(entry.isLocked ? 0.6 : 1)
        .onHover { hovering = $0 }
        .help(entry.isLocked ? FinanceFirewall.reason : "\(entry.title) öffnen")
    }

    /// German whatever the Mac's language: the page is German. Seconds would only count up.
    static func openedText(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return "gerade eben" }
        return date.formatted(.relative(presentation: .named).locale(Locale(identifier: "de_DE")))
    }
}
