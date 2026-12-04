import SwiftUI

/// What the Notes studio shows besides the note chosen in the sidebar (`AppModel.selectedNoteID`).
@MainActor
@Observable
final class NotesStudioModel {
    var query = ""
    var focusTodo: UUID?
}

/// The groups of the overview: notes of their own first, then those that belong to documents or novel worlds.
enum NoteGroup: CaseIterable {
    case general, documents, stories

    var title: String {
        switch self {
        case .general: "Allgemein"
        case .documents: "Zu Dokumenten"
        case .stories: "Zu Romanwelten"
        }
    }

    var symbol: String {
        switch self {
        case .general: "tray"
        case .documents: StudioApplication.writer.symbol
        case .stories: StudioApplication.stories.symbol
        }
    }

    static func of(_ note: Note) -> NoteGroup {
        if note.owners.contains(where: { $0.documentID != nil }) { return .documents }
        if !note.owners.isEmpty { return .stories }
        return .general
    }
}

/// Notes: to-do lists with a picture of their progress. Every note of the library is an entry of the sidebar, next to
/// chats and documents; those that belong to a document or a novel world say so, and appear in that document's panel
/// as well. Without a note chosen, the studio shows all of them.
struct NotesStudioScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model = NotesStudioModel()

    var body: some View {
        let library = app.notes
        VStack(spacing: 0) {
            NotesTopBar(model: model)
            if library.notes.isEmpty {
                emptyState
            } else if let id = app.selectedNoteID, library.note(id) != nil {
                NotesPage(noteID: id, model: model)
                    .id(id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                NotesOverview(model: model)
            }
        }
        .background(Theme.canvas)
        .onAppear {
            library.loadIfNeeded()
            take(app.notesStudioCommand)
        }
        .onChange(of: app.selectedNoteID) { _, id in
            if let id { app.settings.set(id.uuidString, forKey: AppModel.notesLastNoteKey) }
        }
        .onChange(of: app.notesStudioCommand) { _, command in take(command) }
    }

    private func take(_ command: NotesStudioCommand?) {
        guard let command else { return }
        if let note = command.note { app.selectedNoteID = note }
        model.focusTodo = command.focusTodo
        app.notesStudioCommand = nil
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "checklist")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Theme.accent)
            Text("Noch kein Note")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text("Ein Note ist eine ToDo-Liste mit Unter-ToDos und einer Anzeige, wie weit du bist – als Balken, Glas, Pflanze, Rakete …\nNotes stehen in der Seitenleiste neben Chats und Dokumenten und können zu einem Dokument, einer Präsentation oder einem Kapitel deiner Romanwelt gehören.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                app.newNoteInSidebar()
            } label: {
                Label("Note anlegen", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Top bar

private struct NotesTopBar: View {
    @Environment(AppModel.self) private var app
    let model: NotesStudioModel
    @State private var width: CGFloat = 1200

    var body: some View {
        let notes = app.notes.notes
        let open = notes.reduce(0) { $0 + $1.progress.open }
        HStack(spacing: 10) {
            if !app.isSidebarDocked {
                SidebarToggleButton()
                NewItemMenu()
                    .padding(.trailing, 4)
            }
            if app.selectedNoteID != nil {
                IconButton(systemName: "square.grid.2x2", help: "Alle Notes", size: 12.5, frameSize: Theme.titleBarControlSize) {
                    app.selectedNoteID = nil
                }
            }
            Image(systemName: StudioApplication.notes.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.accent)
            Text("Notes")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
            if width >= 700, !notes.isEmpty {
                Text("\(notes.count) \(notes.count == 1 ? "Note" : "Notes") · \(open) \(open == 1 ? "offenes ToDo" : "offene ToDos")")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer(minLength: 16)
            if let id = app.selectedNoteID, app.notes.note(id) != nil {
                ProjectMembershipButton(ref: .note(id), label: "dieses Note")
            }
            IconButton(systemName: "plus", help: "Neues Note", size: 13, frameSize: Theme.titleBarControlSize) {
                model.query = ""
                app.newNoteInSidebar()
            }
            PowerButton()
            IconButton(systemName: "xmark", help: "Notes schließen und zur Startseite", size: 12.5, frameSize: Theme.titleBarControlSize) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    app.closeNotesStudio()
                    app.goHome()
                }
            }
        }
        .padding(.leading, app.isSidebarDocked ? 16 : Theme.trafficLightInset)
        .padding(.trailing, 12)
        .frame(height: Theme.titleBarHeight)
        // Measures the room offered, not the content: a bar wider than the window kept its wide layout for good.
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.bottom, Theme.topBarBottomPadding + 4)
        .background(WindowDragArea())
    }
}

// MARK: - Overview

/// All notes, in their groups, when none is chosen in the sidebar.
private struct NotesOverview: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    @Bindable var model: NotesStudioModel

    var body: some View {
        let shown = app.notes.notes.filter { $0.matches(model.query) }
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Alle Notes")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 12)
                    SearchField(text: $model.query, prompt: "Notes und ToDos durchsuchen")
                        .frame(maxWidth: 260)
                }
                .padding(.bottom, 6)
                ForEach(NoteGroup.allCases, id: \.self) { group in
                    let notes = shown.filter { NoteGroup.of($0) == group }
                    if !notes.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: group.symbol)
                                .font(.system(size: 10, weight: .semibold))
                            Text(group.title.uppercased())
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.4)
                            Text("\(notes.count)")
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        }
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 10)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 8)], alignment: .leading, spacing: 2) {
                            ForEach(notes) { note in
                                NoteListRow(note: note) { app.selectNote(note.id) }
                                    .contextMenu {
                                        Button("Note löschen", systemImage: "trash", role: .destructive) {
                                            app.deleteNote(note.id, undo: undoManager)
                                        }
                                    }
                            }
                        }
                    }
                }
                if shown.isEmpty {
                    Text("Kein Note passt zur Suche.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 8)
                }
            }
            .padding(24)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

/// One note in a list: its ring, its title, how far it is and to what it belongs.
struct NoteListRow: View {
    @Environment(AppModel.self) private var app
    let note: Note
    var isSelected = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                NoteMiniRing(progress: note.progress, size: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.displayTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(note.title.isEmpty ? Theme.textTertiary : Theme.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if let owner = note.owners.first {
                            Image(systemName: app.noteOwnerSymbol(owner))
                                .font(.system(size: 9.5))
                        }
                        Text(app.noteSubtitle(note))
                            .lineLimit(1)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Theme.selection : (hovering ? Theme.hover : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Page

private struct NotesPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    let noteID: UUID
    let model: NotesStudioModel
    @State private var confirmsDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                NoteEditor(noteID: noteID, showsOwners: true, focusTodo: model.focusTodo)
                if let note = app.notes.note(noteID) {
                    HStack(spacing: 10) {
                        Text("Angelegt \(note.createdAt.formatted(date: .abbreviated, time: .shortened)) · geändert \(note.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                        Spacer(minLength: 0)
                        Button(role: .destructive) {
                            confirmsDelete = true
                        } label: {
                            Label("Note löschen", systemImage: "trash")
                                .font(.system(size: 11.5))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.top, 26)
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear { DispatchQueue.main.async { model.focusTodo = nil } }
        .confirmationDialog("„\(app.notes.note(noteID)?.displayTitle ?? "")“ löschen?", isPresented: $confirmsDelete) {
            Button("Note löschen", role: .destructive) {
                app.deleteNote(noteID, undo: undoManager)
            }
        } message: {
            Text("Das Note kommt in den Papierkorb; ⌘Z holt es zurück. Dokumente, zu denen es gehört, bleiben, wie sie sind.")
        }
    }
}
