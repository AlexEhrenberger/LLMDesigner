import AppKit
import SwiftUI

/// The inbox: accounts and folders, the mails of one of them, and the chosen mail or the one being written. It shows
/// what lies in the library; opening it and every few minutes after that, the app fetches what is new.
struct EmailStudioScreen: View {
    @Environment(AppModel.self) private var app
    @State private var width: CGFloat = 1000
    @State private var keyMonitor: Any?
    @State private var adding: EmailProvider?
    @State private var signingIn: EmailSheetTarget?
    @State private var showsAccounts = false

    /// Mails no older than this need no look at the server when the inbox opens.
    private static let freshness: TimeInterval = 120
    private static let interval: Duration = .seconds(300)

    var body: some View {
        let center = app.email
        let studio = app.emailStudio
        let accounts = center.accountList
        VStack(spacing: 0) {
            StudioTopBar(symbol: StudioApplication.email.symbol, title: "E-Mail", detail: detail(accounts), close: { app.closeEmailStudio() }) {
                EmptyView()
            } trailing: {
                if !accounts.isEmpty {
                    refreshButton
                    IconButton(systemName: "person.crop.circle", help: "Konten: hinzufügen, anmelden, Signatur", size: 13, frameSize: Theme.titleBarControlSize) { showsAccounts = true }
                    IconButton(systemName: "square.and.pencil", help: "Neue Mail (⇧⌘N)", size: 13, frameSize: Theme.titleBarControlSize) { app.composeEmail() }
                }
                PowerButton()
            }
            if let message = studio.message {
                CalendarMessageBar(text: message, isError: studio.messageIsError) { studio.report(nil) }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            if accounts.isEmpty { welcome } else { columns }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Theme.canvas)
        .task { await keepFetching() }
        .onAppear(perform: installKeyMonitor)
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .sheet(item: $adding) { provider in
            EmailAccountSheet(provider: provider) { id in
                adding = nil
                afterSheet { added(id) }
            }
            .environment(app)
        }
        .sheet(item: $signingIn, onDismiss: { Task { await app.fetchEmail() } }) { target in
            EmailSignInSheet(accountID: target.id).environment(app)
        }
        .sheet(isPresented: $showsAccounts, onDismiss: { Task { await app.fetchEmail() } }) {
            EmailAccountsSheet().environment(app)
        }
    }

    private func detail(_ accounts: [EmailAccount]) -> String {
        guard !accounts.isEmpty else { return "" }
        let unread = app.email.unreadCount()
        var parts = [unread == 0 ? "nichts ungelesen" : "\(unread) ungelesen"]
        if let last = accounts.compactMap(\.lastFetch).max() { parts.append("Stand \(last.formatted(date: Calendar.current.isDateInToday(last) ? .omitted : .abbreviated, time: .shortened))") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var refreshButton: some View {
        if app.email.busy.isEmpty {
            IconButton(systemName: "arrow.clockwise", help: "Neue Mails abholen", size: 13, frameSize: Theme.titleBarControlSize) { Task { await app.fetchEmail() } }
        } else {
            ProgressView()
                .controlSize(.small)
                .frame(width: Theme.titleBarControlSize, height: Theme.titleBarControlSize)
                .help("Spricht mit dem Server …")
        }
    }

    /// ⌘R, ⇧⌘R and ⇧⌘N are also shortcuts in the menu bar ("Modelle aktualisieren", …). The menu shows the mailbox's
    /// items as soon as it is opened, but a shortcut alone would still reach the old ones; so the keys are taken here.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [app] event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .function, .numericPad])
            guard event.window === MainWindow.window, app.emailHasShortcuts else { return event }
            switch (event.charactersIgnoringModifiers?.lowercased(), modifiers) {
            case ("r", .command): app.emailStudioReply(all: false)
            case ("r", [.command, .shift]): app.emailStudioReply(all: true)
            case ("n", [.command, .shift]): app.composeEmail()
            default: return event
            }
            return nil
        }
    }

    // MARK: Fetching

    private func keepFetching() async {
        if app.email.accountList.contains(where: { Date().timeIntervalSince($0.lastFetch ?? .distantPast) > Self.freshness }) { await app.fetchEmail() }
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.interval)
            guard !Task.isCancelled else { return }
            // Whoever quit Apple Mail doesn't want it back every five minutes.
            for account in app.email.accountList where !account.provider.usesAppleMail || AppleMailBridge.isRunning { await app.fetchEmail(account: account.id) }
        }
    }

    private func added(_ id: UUID) {
        if app.email.isSignedIn(id) { Task { await app.fetchEmail(account: id) } } else { signingIn = EmailSheetTarget(id: id) }
    }

    /// One sheet after the other: the second waits until the first has gone.
    private func afterSheet(_ body: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: body)
    }

    // MARK: Parts

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(systemName: StudioApplication.email.symbol).font(.system(size: 36, weight: .light)).foregroundStyle(Theme.accent)
            Text("Dein Postfach").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.textPrimary)
            Text("Verbinde ein Konto. Die Mails des Posteingangs kommen in deine Bibliothek; beim Anbieter bleibt alles, wie es ist.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            VStack(spacing: 8) {
                ForEach(EmailProvider.allCases) { provider in
                    Button { adding = provider } label: {
                        HStack(spacing: 12) {
                            Image(systemName: provider.symbol).font(.system(size: 15)).foregroundStyle(Theme.accent).frame(width: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(provider.label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                                Text(provider.summary).font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 460)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Wide: folders, list, mail. Narrower: the folders become a menu over the list. Narrowest: the list or the mail.
    @ViewBuilder
    private var columns: some View {
        let studio = app.emailStudio
        let single = width < 640
        let showsMail = studio.composer != nil || studio.selection.flatMap(app.email.message) != nil
        HStack(alignment: .top, spacing: 12) {
            if width >= 1000 {
                ScrollView { EmailFolderList() }
                    .frame(width: 190)
            }
            if !single || !showsMail {
                EmailListPane(showsFolderMenu: width < 1000)
                    .frame(minWidth: 0, maxWidth: single ? .infinity : width < 800 ? 250 : 310)
            }
            if !single || showsMail {
                VStack(alignment: .leading, spacing: 8) {
                    if single {
                        Button { back() } label: { Label("Zur Liste", systemImage: "chevron.left").font(.system(size: 12, weight: .medium)) }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.accent)
                    }
                    EmailDetailPane()
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private func back() {
        app.keepEmailComposer(close: true)
        app.emailStudio.selection = nil
    }
}

extension EmailProvider {
    /// One line for choosing.
    var summary: String {
        switch self {
        case .gmail: "Google Mail, mit einem App-Passwort"
        case .appleMail: "Postfächer, die in Apple Mail eingerichtet sind – auch Exchange von Hochschule oder Firma"
        case .outlook: "Microsoft-Konto, Anmeldung im Browser"
        case .icloud: "Apple-Konto, mit einem App-Passwort"
        }
    }
}

// MARK: - Folders

/// The accounts and the folders, with what is unread.
private struct EmailFolderList: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let studio = app.emailStudio
        let center = app.email
        VStack(alignment: .leading, spacing: 1) {
            ForEach(EmailFolder.allCases) { folder in
                let count = count(folder)
                StudioListRow(symbol: folder.symbol, title: folder.title, trailing: count > 0 ? "\(count)" : nil, isSelected: studio.folder == folder) {
                    app.showEmailFolder(folder)
                }
            }
            StudioSectionHeader(title: "Konten")
            if center.accountList.count > 1 {
                StudioListRow(symbol: "tray.2", color: Theme.textSecondary, title: "Alle Konten", isSelected: studio.accountID == nil) { app.showEmailAccount(nil) }
            }
            ForEach(center.accountList) { account in
                let unread = center.unreadCount(account: account.id)
                StudioListRow(symbol: account.provider.symbol, color: Theme.textSecondary, title: account.displayName, subtitle: subtitle(account),
                              trailing: unread > 0 ? "\(unread)" : nil, isSelected: studio.accountID == account.id) { app.showEmailAccount(account.id) }
            }
        }
    }

    private func subtitle(_ account: EmailAccount) -> String {
        guard app.email.isSignedIn(account.id) else { return "Anmeldung fehlt" }
        return app.email.lastError(account.id) == nil ? account.provider.label : "Zuletzt fehlgeschlagen"
    }

    /// Unread mails in the inbox, all of them among the drafts; the other folders need no number.
    private func count(_ folder: EmailFolder) -> Int {
        switch folder {
        case .inbox: app.email.unreadCount(account: app.emailStudio.accountID)
        case .drafts: app.email.allMessages(account: app.emailStudio.accountID).count { $0.direction == .draft }
        case .done, .sent: 0
        }
    }
}

// MARK: - List

private struct EmailListPane: View {
    @Environment(AppModel.self) private var app
    let showsFolderMenu: Bool
    @FocusState private var isFocused: Bool
    @State private var loadsOlder = false

    var body: some View {
        @Bindable var studio = app.emailStudio
        let messages = studio.messages(app.email)
        VStack(spacing: 0) {
            if showsFolderMenu { folderMenu }
            search($studio.query)
            if studio.folder == .inbox {
                HStack(spacing: 6) {
                    filter("Alle", active: !studio.unreadOnly) { studio.unreadOnly = false }
                    filter("Ungelesen", active: studio.unreadOnly) { studio.unreadOnly = true }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(messages) { message in
                            EmailListRow(message: message, account: studio.accountID == nil && app.email.accountList.count > 1 ? app.email.account(message.accountID)?.displayName : nil,
                                         isSelected: studio.selection == message.id) {
                                isFocused = true
                                app.selectEmail(message)
                            }
                            .contextMenu { menu(message) }
                            .id(message.id)
                        }
                        if messages.isEmpty { empty }
                        older
                    }
                    .padding(6)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($isFocused)
                .onKeyPress(.downArrow) { step(1, in: messages) }
                .onKeyPress(.upArrow) { step(-1, in: messages) }
                .onAppear { if let id = studio.selection { proxy.scrollTo(id, anchor: .center) } }
                .onChange(of: studio.selection) { _, id in if let id { proxy.scrollTo(id) } }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border))
    }

    private var folderMenu: some View {
        let studio = app.emailStudio
        return Menu {
            ForEach(EmailFolder.allCases) { folder in
                Button { app.showEmailFolder(folder) } label: { Label(folder.title, systemImage: folder.symbol) }
            }
            Divider()
            if app.email.accountList.count > 1 { Button("Alle Konten") { app.showEmailAccount(nil) } }
            ForEach(app.email.accountList) { account in
                Button(account.displayName) { app.showEmailAccount(account.id) }
            }
        } label: {
            Label(studio.folder.title + (studio.accountID.flatMap(app.email.account).map { " · \($0.displayName)" } ?? ""), systemImage: studio.folder.symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func search(_ query: Binding<String>) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
            TextField("Absender, Betreff, Text", text: query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
            if !query.wrappedValue.isEmpty {
                Button { query.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textTertiary)
                    .help("Suche leeren")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.ink.opacity(0.05)))
        .padding(8)
    }

    private func filter(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? Theme.textPrimary : Theme.textTertiary)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Capsule().fill(active ? Theme.selection : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var empty: some View {
        let studio = app.emailStudio
        let text: String
        if !studio.query.isEmpty {
            text = "Keine Mail passt zur Suche."
        } else {
            switch studio.folder {
            case .inbox: text = studio.unreadOnly ? "Alles gelesen." : "Der Eingang ist leer."
            case .done: text = "Noch nichts erledigt. Das Häkchen über einer Mail nimmt sie aus dem Eingang."
            case .drafts: text = "Keine Entwürfe. Angefangene Mails und die Entwürfe deiner Agenten liegen hier."
            case .sent: text = "Noch nichts gesendet. Hier stehen die Mails, die aus LLM Designer hinausgingen."
            }
        }
        return Text(text).font(.system(size: 12)).foregroundStyle(Theme.textTertiary).padding(10)
    }

    @ViewBuilder
    private var older: some View {
        let studio = app.emailStudio
        let ids = (studio.accountID.map { [$0] } ?? app.email.accountList.map(\.id)).filter(app.email.isSignedIn)
        if studio.folder == .inbox || studio.folder == .done, !ids.isEmpty, !ids.allSatisfy(studio.reachedOldest.contains) {
            Button {
                loadsOlder = true
                Task {
                    await app.fetchOlderEmail()
                    loadsOlder = false
                }
            } label: {
                HStack(spacing: 6) {
                    if loadsOlder { ProgressView().controlSize(.mini) }
                    Text(loadsOlder ? "Holt ältere Mails …" : "Ältere Mails laden")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(loadsOlder)
        }
    }

    private func step(_ step: Int, in messages: [EmailMessage]) -> KeyPress.Result {
        guard !messages.isEmpty else { return .ignored }
        let current = messages.firstIndex { $0.id == app.emailStudio.selection }
        let next = current.map { min(max($0 + step, 0), messages.count - 1) } ?? 0
        if next != current { app.selectEmail(messages[next]) }
        return .handled
    }

    @ViewBuilder
    private func menu(_ message: EmailMessage) -> some View {
        switch message.direction {
        case .draft:
            Button("Entwurf löschen", role: .destructive) { app.deleteEmailDraft(message) }
        case .incoming:
            Button("Antworten") { app.replyToEmail(message, all: false) }
            Button("Allen antworten") { app.replyToEmail(message, all: true) }
            Button("Weiterleiten") { Task { await app.forwardEmail(message) } }
            Divider()
            Button(message.isDone ? "Zurück in den Eingang" : "Erledigt") { app.markEmail(message, done: !message.isDone) }
            if message.isRead {
                Button("Als ungelesen markieren") { app.markEmailUnread(message) }
            } else {
                Button("Als gelesen markieren") { app.email.change(message) { $0.isRead = true } }
            }
        case .outgoing:
            Button("Weiterleiten") { Task { await app.forwardEmail(message) } }
        }
    }
}

struct EmailListRow: View {
    let message: EmailMessage
    /// Named when the list mixes accounts.
    let account: String?
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let unread = !message.isRead
        Button(action: action) {
            HStack(alignment: .top, spacing: 7) {
                Circle()
                    .fill(unread ? Theme.accent : .clear)
                    .frame(width: 7, height: 7)
                    .padding(.top, 5)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(person)
                            .font(.system(size: 12.5, weight: unread ? .bold : .medium))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 4)
                        Text(Self.when(message.date))
                            .font(.system(size: 10.5).monospacedDigit())
                            .foregroundStyle(unread ? Theme.accent : Theme.textTertiary)
                            .fixedSize()
                    }
                    HStack(spacing: 4) {
                        Text(message.subjectOrPlaceholder)
                            .font(.system(size: 12, weight: unread ? .semibold : .regular))
                            .foregroundStyle(Theme.textPrimary.opacity(0.9))
                        Spacer(minLength: 0)
                        if message.isFromAgent { Image(systemName: "sparkles").help("Von einem Agenten geschrieben") }
                        if message.answeredBy != nil { Image(systemName: "arrowshape.turn.up.left.fill").help("Beantwortet") }
                        if !message.attachments.isEmpty { Image(systemName: "paperclip").help("Mit Anhang") }
                    }
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                    Text(preview)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let account {
                        Text(account).font(.system(size: 10)).foregroundStyle(Theme.textTertiary)
                    }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Theme.selection : hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((unread ? "Ungelesen, " : "") + "\(person), \(message.subjectOrPlaceholder), \(Self.when(message.date))")
    }

    private var person: String {
        func name(_ address: EmailAddress) -> String { address.name.isEmpty ? address.address : address.name }
        if message.direction == .incoming { return message.from.map(name) ?? "Unbekannt" }
        return "An " + (message.to.isEmpty ? "–" : message.to.map(name).joined(separator: ", "))
    }

    /// The beginning of the text in one line.
    private var preview: String {
        message.text.prefix(400).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func when(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let german = Locale(identifier: "de_DE")
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(Date.FormatStyle(locale: german).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Gestern" }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(Date.FormatStyle(locale: german).day().month(.abbreviated)) }
        return date.formatted(Date.FormatStyle(locale: german).day(.twoDigits).month(.twoDigits).year(.twoDigits))
    }
}

// MARK: - The mail

private struct EmailDetailPane: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let studio = app.emailStudio
        if let composer = studio.composer {
            EmailComposerView(composer: composer).id(composer.id)
        } else if let message = studio.selection.flatMap(app.email.message), message.direction != .draft {
            EmailReaderView(message: message).id(message.id)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "envelope").font(.system(size: 30, weight: .light)).foregroundStyle(Theme.textTertiary)
                Text(studio.folder == .drafts ? "Wähle einen Entwurf oder schreibe eine neue Mail." : "Wähle eine Mail aus der Liste.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
