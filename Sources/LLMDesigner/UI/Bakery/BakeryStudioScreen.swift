import SwiftUI

/// CodeBakery: containers with a web project each. The files of the open one stand as tabs over the editor, at the
/// very bottom the person tells the model what to build; the sidebar lists the containers and their files.
struct BakeryStudioScreen: View {
    @Environment(AppModel.self) private var app
    @State private var controller = BakeryEditorController()

    var body: some View {
        let library = app.bakeries
        let selected = app.selectedBakeryID.flatMap { library.bakery($0) }
        VStack(spacing: 0) {
            StudioTopBar(symbol: StudioApplication.bakery.symbol, title: selected?.displayTitle.shortened(to: 34) ?? "CodeBakery",
                         detail: detail(selected), close: { app.closeBakeryStudio() }) {
                EmptyView()
            } trailing: {
                if let selected {
                    Button { app.playBakery(selected.id) } label: { Label("Starten", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(app.bakeryPage(selected.id) == nil)
                        .help("Im Browser öffnen (⌘↩)")
                    IconMenu(systemName: "text.alignleft", help: "Code formatieren", size: 12.5, frameSize: Theme.titleBarControlSize) {
                        Button("Diese Datei formatieren") {
                            if !controller.format() { app.showNotice("Die Datei ist schon ordentlich formatiert, oder ihr Code hat einen Fehler (z. B. eine fehlende Klammer).") }
                        }
                        .disabled(app.shownBakeryFile(selected.id)?.language == nil)
                        Button("Alle Dateien formatieren") {
                            let changed = app.formatBakery(selected.id)
                            app.showNotice(changed.isEmpty ? "Alle Dateien sind schon ordentlich formatiert." : "Formatiert: \(changed.joined(separator: ", "))")
                        }
                    }
                    IconButton(systemName: "square.grid.2x2", help: "Alle CodeBakerys", size: 12.5, frameSize: Theme.titleBarControlSize) {
                        app.selectedBakeryID = nil
                    }
                }
                IconButton(systemName: "plus", help: "Neue CodeBakery", size: 13, frameSize: Theme.titleBarControlSize) { app.openBakeryStudio(new: true) }
                PowerButton()
            }
            if let selected {
                BakeryPage(bakeryID: selected.id, controller: controller)
                    .id(selected.id)
            } else if library.records.records.isEmpty {
                StudioEmptyState(symbol: StudioApplication.bakery.symbol, title: "CodeBakery",
                                 text: "Eine CodeBakery hält die Dateien eines Web-Projekts zusammen: HTML, CSS, JavaScript und Grafiken, ohne fremde Pakete. Sag der KI, was entstehen soll, oder schreib den Code selbst. Der Play-Knopf öffnet die Seite im Browser.",
                                 actionTitle: "CodeBakery anlegen") { app.openBakeryStudio(new: true) }
            } else {
                BakeryOverview()
            }
        }
        .background(Theme.canvas)
    }

    private func detail(_ bakery: CodeBakery?) -> String {
        guard let bakery else { return app.bakeries.records.records.count == 1 ? "1 Projekt" : "\(app.bakeries.records.records.count) Projekte" }
        let count = app.bakeries.files(of: bakery.id).count
        return count == 1 ? "1 Datei" : "\(count) Dateien"
    }
}

private extension String {
    func shortened(to limit: Int) -> String { count > limit ? prefix(limit - 1) + "…" : self }
}

/// All containers, when none is chosen.
private struct BakeryOverview: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""

    var body: some View {
        let shown = app.bakeries.records.records.filter { app.bakeryMatches($0, query) }.sorted { $0.updatedAt > $1.updatedAt }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Alle CodeBakerys")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 12)
                    SearchField(text: $query, prompt: "Projekte durchsuchen")
                        .frame(maxWidth: 260)
                }
                ForEach(shown) { bakery in
                    StudioListRow(symbol: StudioApplication.bakery.symbol, title: bakery.displayTitle,
                                  subtitle: app.bakeries.files(of: bakery.id).map(\.path).joined(separator: " · "),
                                  trailing: bakery.updatedAt.formatted(date: .abbreviated, time: .omitted), isSelected: false) {
                        app.openBakeryStudio(showing: bakery.id)
                    }
                }
                if shown.isEmpty { Text("Nichts gefunden.").font(.system(size: 12.5)).foregroundStyle(Theme.textTertiary) }
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct BakeryPage: View {
    @Environment(AppModel.self) private var app
    let bakeryID: UUID
    let controller: BakeryEditorController
    @State private var request: BakeryFileRequest?
    @State private var isTargeted = false
    @State private var height: CGFloat = 700

    var body: some View {
        let files = app.bakeries.files(of: bakeryID)
        let shown = app.shownBakeryFile(bakeryID)
        VStack(spacing: 0) {
            if !files.isEmpty { tabs(files, shown: shown) }
            Group {
                if let shown {
                    if let text = shown.text {
                        BakeryEditor(text: text, language: shown.language, controller: controller) { [path = shown.path] in
                            app.bakeries.type($0, into: path, in: bakeryID)
                        }
                        // Every file has its own text view, so ⌘Z never reaches into another file.
                        .id(shown.path)
                    } else {
                        BakeryPictureView(bakeryID: bakeryID, file: shown)
                    }
                } else {
                    empty
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
            BakeryTalk(bakeryID: bakeryID, available: height)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.7), lineWidth: 2).padding(6).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let pictures = urls.filter { $0.isFileURL }
            return !pictures.isEmpty && app.addBakeryPictures(pictures, to: bakeryID) > 0
        } isTargeted: { isTargeted = $0 }
        .bakeryFileDialogs($request)
        .onAppear { app.bakeries.refresh(bakeryID) }
        // Another editor or Git may have changed the files meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in app.bakeries.refresh(bakeryID) }
    }

    private func tabs(_ files: [BakeryFile], shown: BakeryFile?) -> some View {
        HStack(spacing: 4) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(files) { file in
                            BakeryFileTab(file: file, isSelected: file.path == shown?.path) { app.openBakeryFile(file.path, in: bakeryID) }
                                .contextMenu {
                                    if file.kind == .picture, let shown, shown.isCode {
                                        Button("In „\(shown.name)“ einfügen", systemImage: "text.insert") { controller.insert(AppModel.bakeryReference(to: file.path, from: shown)) }
                                        Divider()
                                    }
                                    BakeryFileMenu(bakeryID: bakeryID, file: file, request: $request)
                                }
                                .id(file.path)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .onChange(of: shown?.path) { _, path in if let path { withAnimation { proxy.scrollTo(path) } } }
            }
            IconMenu(systemName: "plus", help: "Datei oder Grafik hinzufügen", size: 12, frameSize: 26) { BakeryAddMenu(bakeryID: bakeryID) }
                .padding(.trailing, 12)
        }
        .frame(height: 34)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: StudioApplication.bakery.symbol)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Theme.accent)
            Text("Was soll hier entstehen?")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Beschreibe es der KI ganz unten, zum Beispiel: „Ein Memory-Spiel mit acht Paaren und einem Zähler für die Züge.“ Oder fang selbst an.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            Button("Leeres Web-Projekt anlegen") {
                do {
                    for kind in [BakeryFileKind.css, .javascript, .html] { try app.addBakeryFile(kind, to: bakeryID) }
                } catch { app.showNotice(error.localizedDescription) }
            }
            .controlSize(.small)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BakeryFileTab: View {
    let file: BakeryFile
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: file.kind.symbol)
                    .font(.system(size: 10))
                    .foregroundStyle(file.kind.color)
                Text(file.path)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? Theme.selection : hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering = $0 }
    }
}

// MARK: - The talk with the model

/// The talk about the project and, at the very bottom, the input.
private struct BakeryTalk: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    let bakeryID: UUID
    /// The height of the page: the talk never takes the editor's last lines.
    let available: CGFloat
    @State private var dragStart: CGFloat?
    /// A change whose files were worked on since; the person decides.
    @State private var conflict: (message: UUID, text: String)?

    var body: some View {
        let messages = app.bakeries.bakery(bakeryID)?.messages ?? []
        let work = app.bakeries.work[bakeryID]
        let hasTalk = !messages.isEmpty || work != nil
        VStack(spacing: 0) {
            if hasTalk { header }
            if hasTalk, app.bakeries.isTalkShown { talk(messages, work: work) }
            composer(isWorking: work != nil)
        }
        .glassPanel()
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
        .alert("Trotzdem zurücknehmen?", isPresented: Binding { conflict != nil } set: { if !$0 { conflict = nil } }) {
            Button("Überschreiben", role: .destructive) { if let conflict { toggle(conflict.message, overwriting: true) } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("\(conflict?.text ?? "") Diese Arbeit ginge verloren.")
        }
    }

    private var talkHeight: CGFloat { min(max(90, app.bakeries.talkHeight), max(90, available - 240)) }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { app.bakeries.isTalkShown.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(app.bakeries.isTalkShown ? 90 : 0))
                    Text("Gespräch mit der KI").font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(Theme.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            if app.bakeries.isTalkShown {
                Capsule().fill(Theme.ink.opacity(0.18)).frame(width: 34, height: 4)
                Spacer(minLength: 0)
            }
            IconButton(systemName: "arrow.counterclockwise", help: "Gespräch leeren (die Dateien bleiben)", size: 11, frameSize: 22) {
                app.clearBakeryTalk(bakeryID, undo: undoManager)
            }
            .disabled(app.bakeries.work[bakeryID] != nil)
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { value in
                    guard app.bakeries.isTalkShown else { return }
                    let start = dragStart ?? talkHeight
                    dragStart = start
                    app.bakeries.talkHeight = min(max(90, start - value.translation.height), max(90, available - 240))
                }
                .onEnded { _ in dragStart = nil }
        )
        .help("Ziehen ändert die Höhe")
    }

    private func talk(_ messages: [BakeryMessage], work: BakeryWork?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(messages) { message in
                        if message.role == .person { personBubble(message) } else { answer(message) }
                    }
                    if let work { progress(work) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .frame(height: talkHeight)
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: messages.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: work) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private func personBubble(_ message: BakeryMessage) -> some View {
        HStack {
            Spacer(minLength: 40)
            Text(message.text)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.userBubble))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func answer(_ message: BakeryMessage) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if !message.text.isEmpty { MarkdownView(text: message.text) }
            if !message.changes.isEmpty {
                let undo = app.bakeries.undo[message.id]
                ToolbarFlow(spacing: 5, rowSpacing: 5, leading: true) {
                    ForEach(message.changes, id: \.path) { change in
                        BakeryChangeChip(change: change, isUndone: undo?.isUndone == true) { app.openBakeryFile(change.path, in: bakeryID) }
                    }
                    if let undo {
                        Button(undo.isUndone ? "Wiederherstellen" : "Zurücknehmen", systemImage: undo.isUndone ? "arrow.uturn.forward" : "arrow.uturn.backward") { toggle(message.id) }
                            .controlSize(.small)
                            .disabled(app.bakeries.work[bakeryID] != nil)
                            .help(undo.isUndone ? "Die Änderungen dieser Antwort wieder eintragen" : "Alle Dateien wie vor dieser Antwort")
                    }
                }
            }
            if let problem = message.problem {
                Label {
                    Text(problem).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.warning)
                .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func progress(_ work: BakeryWork) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if !work.words.isEmpty { MarkdownView(text: work.words, isStreaming: true) }
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(work.writing.map { "Schreibt \($0), Zeile \(work.writtenLines) …" } ?? (work.isRepairing ? "Verbessert, was nicht passte …" : work.words.isEmpty ? "Liest das Projekt …" : "Antwortet …"))
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                if !work.ready.isEmpty {
                    Text("Fertig: \(work.ready.joined(separator: ", "))").font(.system(size: 12)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                }
            }
        }
    }

    private func toggle(_ message: UUID, overwriting: Bool = false) {
        do {
            try app.toggleBakeryChange(message, in: bakeryID, overwriting: overwriting)
        } catch let error as BakeryError {
            if case .changedSince = error { conflict = (message, error.localizedDescription) } else { app.showNotice(error.localizedDescription) }
        } catch { app.showNotice(error.localizedDescription) }
    }

    private func composer(isWorking: Bool) -> some View {
        let draft = Binding { app.bakeries.drafts[bakeryID] ?? "" } set: { app.bakeries.drafts[bakeryID] = $0 }
        let isEmpty = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 8) {
            TextField(app.bakeries.files(of: bakeryID).isEmpty ? "Was soll die KI bauen?" : "Was soll die KI ändern oder erklären?", text: draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .lineLimit(1...8)
                .onSubmit { app.askBakery(bakeryID) }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.elevated))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.strongBorder))
            if isWorking {
                IconButton(systemName: "stop.circle.fill", help: "Anhalten", size: 20, frameSize: 34) { app.stopBaking(bakeryID) }
            } else {
                IconButton(systemName: "arrow.up.circle.fill", help: "Senden (↩)", size: 20, frameSize: 34) { app.askBakery(bakeryID) }
                    .disabled(isEmpty)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
    }
}

private struct BakeryChangeChip: View {
    let change: BakeryChange
    let isUndone: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: BakeryFileKind(path: change.path)?.symbol ?? "doc").font(.system(size: 10))
                Text(change.path).font(.system(size: 11.5, weight: .medium)).strikethrough(isUndone || change.kind == .geloescht)
                Text(change.kind.label).font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
            }
            .foregroundStyle(isUndone ? Theme.textTertiary : Theme.textSecondary)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.ink.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(change.kind == .geloescht)
    }
}
