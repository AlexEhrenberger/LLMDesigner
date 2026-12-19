import SwiftUI
import UniformTypeIdentifiers

/// A file the person wants to rename or delete; the sidebar and the studio ask with the same dialogs.
struct BakeryFileRequest: Identifiable, Equatable {
    enum Kind { case rename, delete }
    var kind: Kind
    var bakery: UUID
    var path: String
    var id: String { "\(bakery)|\(path)" }
}

private struct BakeryFileDialogs: ViewModifier {
    @Environment(AppModel.self) private var app
    @Binding var request: BakeryFileRequest?
    @State private var name = ""

    private func isShown(_ kind: BakeryFileRequest.Kind) -> Binding<Bool> {
        Binding { request?.kind == kind } set: { if !$0, request?.kind == kind { request = nil } }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, request in name = request?.path ?? "" }
            .alert("Datei umbenennen", isPresented: isShown(.rename), presenting: request) { request in
                TextField("Name", text: $name)
                Button("Umbenennen") {
                    do { try app.bakeries.rename(request.path, to: name, in: request.bakery) } catch { app.showNotice(error.localizedDescription) }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in
                Text("Ordner mit Schrägstrich, z. B. „css/style.css“. Verweise in den anderen Dateien bleiben, wie sie sind.")
            }
            .alert("Datei löschen?", isPresented: isShown(.delete), presenting: request) { request in
                Button("Löschen", role: .destructive) {
                    do { try app.bakeries.delete(request.path, in: request.bakery) } catch { app.showNotice(error.localizedDescription) }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: { request in
                Text("„\(request.path)“ kommt in den Papierkorb.")
            }
    }
}

extension View {
    func bakeryFileDialogs(_ request: Binding<BakeryFileRequest?>) -> some View { modifier(BakeryFileDialogs(request: request)) }
}

/// What can be done with a file, in the sidebar and on its tab.
struct BakeryFileMenu: View {
    @Environment(AppModel.self) private var app
    let bakeryID: UUID
    let file: BakeryFile
    @Binding var request: BakeryFileRequest?

    var body: some View {
        Button("Umbenennen …", systemImage: "pencil") { request = BakeryFileRequest(kind: .rename, bakery: bakeryID, path: file.path) }
        if file.language != nil {
            Button("Formatieren", systemImage: "text.alignleft") { app.formatBakery(bakeryID, file: file.path) }
        }
        Button("Pfad kopieren", systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(file.path, forType: .string)
        }
        Button("Im Finder zeigen", systemImage: "magnifyingglass") {
            app.bakeries.saveFiles(of: bakeryID)
            NSWorkspace.shared.activateFileViewerSelecting([app.bakeries.url(file.path, in: bakeryID)])
        }
        Divider()
        Button("Löschen …", systemImage: "trash", role: .destructive) { request = BakeryFileRequest(kind: .delete, bakery: bakeryID, path: file.path) }
    }
}

/// New files and pictures for a container.
struct BakeryAddMenu: View {
    @Environment(AppModel.self) private var app
    let bakeryID: UUID

    var body: some View {
        Button("HTML-Datei", systemImage: BakeryFileKind.html.symbol) { add(.html, app.bakeries.file("index.html", in: bakeryID) == nil ? nil : "seite.html") }
        Button("CSS-Datei", systemImage: BakeryFileKind.css.symbol) { add(.css) }
        Button("JavaScript-Datei", systemImage: BakeryFileKind.javascript.symbol) { add(.javascript) }
        Button("JSON-Datei", systemImage: BakeryFileKind.text.symbol) { add(.text, "daten.json") }
        Divider()
        Button("Grafik hinzufügen …", systemImage: BakeryFileKind.picture.symbol) { app.chooseBakeryPictures(for: bakeryID) }
    }

    private func add(_ kind: BakeryFileKind, _ name: String? = nil) {
        do { try app.addBakeryFile(kind, named: name, to: bakeryID) } catch { app.showNotice(error.localizedDescription) }
    }
}

extension AppModel {
    func chooseBakeryPictures(for id: UUID) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.png, .jpeg, .gif, .webP, .svg, .ico] + [UTType("public.avif")].compactMap { $0 }
        panel.prompt = "Hinzufügen"
        panel.message = "Die Grafiken werden in die CodeBakery kopiert."
        guard panel.runModal() == .OK else { return }
        addBakeryPictures(panel.urls, to: id)
    }

    /// Copies pictures into the project; returns how many fit.
    @discardableResult
    func addBakeryPictures(_ urls: [URL], to id: UUID) -> Int {
        var added: [String] = []
        for url in urls {
            do { added.append(try bakeries.addPicture(from: url, in: id)) } catch { showNotice(error.localizedDescription) }
        }
        if let last = added.last { openBakeryFile(last, in: id) }
        return added.count
    }

    /// How a file refers to a picture, seen from its own folder.
    static func bakeryReference(to picture: String, from file: BakeryFile) -> String {
        let up = String(repeating: "../", count: file.path.filter { $0 == "/" }.count)
        let path = up + picture.replacingOccurrences(of: " ", with: "%20")
        switch file.kind {
        case .html: return "<img src=\"\(path)\" alt=\"\">"
        case .css: return "url(\"\(path)\")"
        case .javascript, .text: return "\"\(picture.replacingOccurrences(of: " ", with: "%20"))\""
        case .picture: return path
        }
    }
}

/// The files of a container in the sidebar, under its row.
struct BakerySidebarFiles: View {
    @Environment(AppModel.self) private var app
    let bakeryID: UUID
    let indent: CGFloat
    @Binding var request: BakeryFileRequest?

    var body: some View {
        let files = app.bakeries.files(of: bakeryID)
        let shown = app.bakeryStudioOpen && app.selectedBakeryID == bakeryID ? app.shownBakeryFile(bakeryID)?.path : nil
        VStack(alignment: .leading, spacing: 1) {
            if files.isEmpty {
                Text("Noch keine Dateien")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.leading, 43 + indent)
                    .frame(height: 24)
            }
            ForEach(files) { file in
                BakerySidebarFileRow(file: file, isSelected: file.path == shown, indent: indent) {
                    app.selectBakery(bakeryID, file: file.path)
                }
                .contextMenu { BakeryFileMenu(bakeryID: bakeryID, file: file, request: $request) }
            }
        }
    }
}

private struct BakerySidebarFileRow: View {
    let file: BakeryFile
    let isSelected: Bool
    let indent: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: file.kind.symbol)
                    .font(.system(size: 10.5))
                    .foregroundStyle(file.kind.color)
                    .frame(width: 16)
                Text(file.path)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.leading, 43 + indent)
            .padding(.trailing, 6)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(isSelected ? Theme.selection : hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(file.path) · \(file.kind.label)")
    }
}

extension BakeryFileKind {
    var color: Color {
        switch self {
        case .html: Theme.warning
        case .css: Theme.accent
        case .javascript: Theme.success
        case .text, .picture: Theme.textTertiary
        }
    }
}

/// A picture of the project, and how to refer to it.
struct BakeryPictureView: View {
    @Environment(AppModel.self) private var app
    let bakeryID: UUID
    let file: BakeryFile
    @State private var image: NSImage?
    @State private var copied: String?

    var body: some View {
        VStack(spacing: 14) {
            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: max(image.size.width, 64), maxHeight: max(image.size.height, 64))
                } else {
                    Image(systemName: "photo").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text([file.path, image.map { "\(Int($0.size.width)) × \(Int($0.size.height))" }, ByteCountFormatter.string(fromByteCount: Int64(file.bytes), countStyle: .file)]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                copyButton("HTML-Verweis kopieren", for: .html)
                copyButton("CSS-Verweis kopieren", for: .css)
            }
            .controlSize(.small)
        }
        .padding(20)
        .task(id: "\(file.path)|\(file.bytes)") {
            image = NSImage(contentsOf: app.bakeries.url(file.path, in: bakeryID))
        }
    }

    private func copyButton(_ title: String, for kind: BakeryFileKind) -> some View {
        let target = app.bakeries.files(of: bakeryID).first { $0.kind == kind } ?? BakeryFile(path: kind.standardName ?? "", kind: kind)
        return Button(copied == title ? "Kopiert" : title) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(AppModel.bakeryReference(to: file.path, from: target), forType: .string)
            copied = title
        }
    }
}
