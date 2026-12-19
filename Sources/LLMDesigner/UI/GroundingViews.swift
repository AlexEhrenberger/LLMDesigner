import SwiftUI

/// "Grounding": has the app look things up before the next message is answered. It stays on until that answer is there.
struct GroundingButton: View {
    @Environment(AppModel.self) private var app
    @State private var isShown = false

    var body: some View {
        let running = app.runningGrounding
        let level = app.draftGrounding ?? running
        FootnoteCapsule(title: level.map { "Grounding: \($0.label)" } ?? "Grounding", symbol: GroundingLevel.symbol, isOn: level != nil) { isShown = true }
            .disabled(running != nil)
            .help(running != nil
                  ? "Grounding läuft für diese Antwort und schaltet sich danach aus"
                  : "Grounding: vor der nächsten Antwort in Wikipedia und im Web nachschlagen und zusammenfassen")
            .popover(isPresented: $isShown, arrowEdge: .top) {
                GroundingPanel(level: app.draftGrounding ?? app.lastGroundingLevel) { isShown = false }
                    .environment(app)
            }
    }
}

private struct GroundingPanel: View {
    @Environment(AppModel.self) private var app
    @State var level: GroundingLevel
    let close: () -> Void

    /// What the levels add, in the order of the slider.
    private var parts: [(symbol: String, title: String, isOn: Bool)] {
        [
            ("character.book.closed", "Wikipedia", true),
            ("globe", level.pages > 0 ? "\(level.searches) Websuchen" : "Einfache Websuche", level.searches > 0),
            ("doc.text.magnifyingglass", level.pages > 0 ? "Bis zu \(level.pages) ausgewählte Quellen lesen" : "Ausgewählte Quellen lesen", level.pages > 0),
            ("brain", "Denken und kritische Diskussion der Ergebnisse", level.thinks),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Grounding")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Die App schlägt nach, das Modell fasst die Quellen zusammen und belegt die Antwort. Gilt nur für die nächste Nachricht.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GroundingSlider(level: $level)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(parts, id: \.symbol) { part in
                    HStack(spacing: 9) {
                        Image(systemName: part.symbol)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 18)
                            .foregroundStyle(part.isOn ? Theme.accent : Theme.textTertiary.opacity(0.6))
                        Text(part.title)
                            .font(.system(size: 12.5))
                            .foregroundStyle(part.isOn ? Theme.textPrimary : Theme.textTertiary.opacity(0.6))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(part.isOn ? "an" : "aus")
                }
            }
            .animation(.easeOut(duration: 0.15), value: level)
            Divider().overlay(Theme.border)
            HStack(spacing: 8) {
                Button {
                    close()
                    app.newResearch(question: app.draft, fromChat: app.selectedChatID)
                } label: {
                    Label("Noch tiefer: Rechercherista", systemImage: StudioApplication.research.symbol)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .help("Einen Rechercheauftrag mit dieser Frage anlegen")
                Spacer(minLength: 0)
                if app.draftGrounding == nil {
                    Button("Einschalten") {
                        app.draftGrounding = level
                        close()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Ausschalten") {
                        app.draftGrounding = nil
                        close()
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 360)
        .background(Theme.elevated)
        .onChange(of: level) { _, level in
            app.lastGroundingLevel = level
            // Already on: the slider takes effect at once.
            if app.draftGrounding != nil { app.draftGrounding = level }
        }
    }
}

/// Four steps with their names below, which can be clicked too.
private struct GroundingSlider: View {
    @Binding var level: GroundingLevel
    /// Half the knob: the slider's first and last step lie that far inside.
    private static let inset: CGFloat = 10

    var body: some View {
        let levels = GroundingLevel.allCases
        let index = Binding(
            get: { Double(levels.firstIndex(of: level) ?? 0) },
            set: { level = levels[min(max(Int($0.rounded()), 0), levels.count - 1)] }
        )
        VStack(spacing: 4) {
            Slider(value: index, in: 0...Double(levels.count - 1), step: 1) { Text("Stufe") }
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityValue(level.label)
            GeometryReader { geometry in
                ForEach(Array(levels.enumerated()), id: \.element) { position, each in
                    Button { level = each } label: {
                        Text(each.label)
                            .font(.system(size: 11, weight: each == level ? .semibold : .regular))
                            .foregroundStyle(each == level ? Theme.accent : Theme.textSecondary)
                            .fixedSize()
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(each.summary)
                    .position(x: Self.inset + (geometry.size.width - 2 * Self.inset) * CGFloat(position) / CGFloat(levels.count - 1), y: 8)
                }
            }
            .frame(height: 16)
        }
        .padding(.horizontal, 14)
    }
}
