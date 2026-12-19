import SwiftUI

/// Button under the composer, as wide as its text: grey, or in the accent colour while it is on.
struct FootnoteCapsule: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Capsule().fill(isOn ? Theme.accent.opacity(hovering ? 0.24 : 0.16) : Theme.ink.opacity(hovering && isEnabled ? 0.07 : 0.035)))
            .overlay(Capsule().strokeBorder(isOn ? Theme.accent.opacity(0.35) : Theme.border))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering = $0 }
    }

    private var foreground: Color {
        if isOn { return Theme.accent }
        if !isEnabled { return Theme.textTertiary.opacity(0.6) }
        return hovering ? Theme.textPrimary : Theme.textSecondary
    }
}

/// "Verknüpfen": chooses what of the library this chat may read and change without asking.
struct LinkButton: View {
    @Environment(AppModel.self) private var app
    @State private var isBrowsing = false

    var body: some View {
        let count = app.activeLinkedItems.count
        // Without tools the model can't use a link; what is already linked can still be taken away.
        let available = app.canUseLookupTools || count > 0
        FootnoteCapsule(title: count == 0 ? "Verknüpfen" : "Verknüpft: \(count)", symbol: "link", isOn: count > 0) { isBrowsing = true }
            .disabled(!available)
            .help(available
                  ? "Dokumente, Präsentationen, Notes und Recherche-Berichte verknüpfen: Der Chat kann sie lesen und ohne Rückfrage bearbeiten"
                  : "Verknüpfen: Das gewählte Modell kann keine Werkzeuge nutzen")
            .sheet(isPresented: $isBrowsing) {
                LinkBrowserSheet(selection: app.activeLinkedItems.map(\.link))
                    .environment(app)
            }
    }
}

/// What is linked with the chat, above the text in the composer.
struct LinkStrip: View {
    @Environment(AppModel.self) private var app
    let items: [LinkedItem]

    var body: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(items) { item in
                LinkChip(item: item, onOpen: { app.openLink(item.link) }, onRemove: { app.removeActiveLink(item.id) })
            }
        }
    }
}

private struct LinkChip: View {
    let item: LinkedItem
    let onOpen: () -> Void
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            Button(action: onOpen) {
                HStack(spacing: 5) {
                    Image(systemName: item.link.kind.symbol)
                        .font(.system(size: 10.5, weight: .medium))
                    Text(item.title.count > 30 ? item.title.prefix(29) + "…" : item.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("\(item.link.kind.label) „\(item.title)“ öffnen")
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .frame(width: 14, height: 14)
                    .background(Circle().fill(hovering ? Theme.accent.opacity(0.25) : .clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help("Verknüpfung lösen")
            .accessibilityLabel("Verknüpfung mit \(item.title) lösen")
        }
        .foregroundStyle(Theme.accent)
        .padding(.leading, 9)
        .padding(.trailing, 5)
        .frame(height: 24)
        .background(Capsule().fill(Theme.accent.opacity(0.14)))
        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.3)))
    }
}

/// The library to choose from: kinds on the left, what there is on the right, by folder. The choice counts once
/// "Verknüpfen" is pressed, because it gives the chat the right to change these things.
private struct LinkBrowserSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ChatLink.Kind?
    @State private var query = ""
    @State private var selection: [ChatLink]
    private let before: [ChatLink]

    init(selection: [ChatLink]) {
        before = selection
        _selection = State(initialValue: selection)
    }

    var body: some View {
        let found = app.linkableItems(matching: query)
        let items = found.filter { kind == nil || $0.link.kind == kind }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Mit diesem Chat verknüpfen")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Der Chat kann lesen, was du hier auswählst, und es ohne Rückfrage bearbeiten. Recherche-Berichte liest er nur.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            Divider().overlay(Theme.border)
            HStack(spacing: 0) {
                categories(found)
                    .frame(width: 214)
                Divider().overlay(Theme.border)
                VStack(spacing: 0) {
                    SearchField(text: $query, prompt: kind.map { "\($0.plural) durchsuchen" } ?? "Bibliothek durchsuchen")
                        .padding(12)
                    if items.isEmpty {
                        Text(query.isEmpty ? emptyText : "Nichts zu „\(query)“ gefunden")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textTertiary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        list(items)
                    }
                }
            }
            .frame(height: 380)
            Divider().overlay(Theme.border)
            footer
        }
        .frame(width: 690)
        .background(Theme.surface)
    }

    private var emptyText: String {
        kind == .research ? "Noch keine Recherche mit fertigem Bericht" : "Hier gibt es noch nichts zum Verknüpfen"
    }

    private func categories(_ found: [LinkedItem]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            CategoryRow(title: "Alle", symbol: "books.vertical", count: found.count, isSelected: kind == nil) { kind = nil }
            ForEach(ChatLink.Kind.allCases, id: \.self) { each in
                CategoryRow(title: each.plural, symbol: each.symbol, count: found.filter { $0.link.kind == each }.count,
                            isSelected: kind == each) { kind = each }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
    }

    private func list(_ items: [LinkedItem]) -> some View {
        // By folder, the folders by name and what has none at the end; inside newest first, as `items` come.
        let groups = Dictionary(grouping: items) { app.folderName($0.folderID) ?? "" }
        let names = groups.keys.sorted { $0.isEmpty ? false : $1.isEmpty ? true : $0.localizedStandardCompare($1) == .orderedAscending }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(names, id: \.self) { name in
                    if names.count > 1 || !name.isEmpty {
                        Text((name.isEmpty ? "Ohne Ordner" : name).uppercased())
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.4)
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 8)
                            .padding(.top, 8)
                            .padding(.bottom, 3)
                    }
                    ForEach(groups[name] ?? []) { item in
                        LinkBrowserRow(item: item, isOn: selection.contains(item.link)) { toggle(item.link) }
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(selection.isEmpty ? "Nichts ausgewählt" : "\(selection.count) ausgewählt")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            if !selection.isEmpty {
                Button("Auswahl aufheben") { selection = [] }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            Spacer()
            Button("Abbrechen") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(selection.isEmpty && !before.isEmpty ? "Verknüpfungen lösen" : "Verknüpfen") {
                app.setActiveLinks(selection)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(selection == before)
        }
        .padding(14)
    }

    private func toggle(_ link: ChatLink) {
        if let index = selection.firstIndex(of: link) { selection.remove(at: index) } else { selection.append(link) }
    }
}

private struct CategoryRow: View {
    let title: String
    let symbol: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
            }
            .foregroundStyle(isSelected ? Theme.accent : Theme.textPrimary)
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Theme.accent.opacity(0.14) : hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct LinkBrowserRow: View {
    let item: LinkedItem
    let isOn: Bool
    let onToggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .foregroundStyle(isOn ? Theme.accent : Theme.textTertiary)
                Image(systemName: item.link.kind.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent.opacity(isOn ? 1 : 0.7))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text("\(item.link.kind.label) · \(item.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
