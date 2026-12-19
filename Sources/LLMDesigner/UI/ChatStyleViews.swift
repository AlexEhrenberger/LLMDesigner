import SwiftUI

/// "Grundparameter" in the composer: length, structure and language of this chat's answers.
struct ChatStyleButton: View {
    @Environment(AppModel.self) private var app
    @State private var isShown = false
    @State private var hovering = false

    var body: some View {
        let style = app.activeAnswerStyle
        Button { isShown.toggle() } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(!style.isOff ? Theme.accent : hovering ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(hovering ? Theme.hover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(style.isOff ? "Grundparameter: Länge, Struktur und Sprache der Antworten" : "Grundparameter: \(style.summary)")
        .accessibilityLabel("Grundparameter des Chats")
        .accessibilityValue(style.isOff ? "aus" : style.summary)
        .popover(isPresented: $isShown, arrowEdge: .top) {
            ChatStylePanel().environment(app)
        }
    }
}

private struct ChatStylePanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let style = Binding(get: { app.activeAnswerStyle }, set: { app.setAnswerStyle($0) })
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Grundparameter")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(app.activePersona.map { "Gilt für alle Antworten in diesem Chat und geht dem vor, was bei \($0.displayName) eingestellt ist." }
                     ?? "Gilt für alle Antworten in diesem Chat und geht Personas, Skills und dem System-Prompt vor.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ChatStyleControls(style: style)
            if !style.wrappedValue.isOff {
                Divider().overlay(Theme.border)
                Button("Alles aus") { app.setAnswerStyle(ChatAnswerStyle()) }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(Theme.elevated)
    }
}

/// The two sliders and the language, in the composer's panel and in the settings.
struct ChatStyleControls: View {
    @Binding var style: ChatAnswerStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            part("Länge der Antworten", style.length.title, style.length.detail) {
                StepSlider(name: "Länge der Antworten", steps: ChatAnswerStyle.Length.allCases, label: \.label, help: \.detail, value: $style.length)
            }
            part("Strukturierung", style.structure.title, style.structure.detail) {
                StepSlider(name: "Strukturierung", steps: ChatAnswerStyle.Structure.allCases, label: \.label, help: \.detail, value: $style.structure)
            }
            part("Sprache", style.language.title, style.language.detail) {
                Picker("Sprache", selection: $style.language) {
                    ForEach(ChatAnswerStyle.Language.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private func part(_ title: String, _ choice: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text("\(choice): \(detail)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            control()
        }
    }
}

/// A slider over a few named steps; the names below can be clicked too.
struct StepSlider<Step: Hashable>: View {
    let name: String
    let steps: [Step]
    let label: KeyPath<Step, String>
    let help: KeyPath<Step, String>
    @Binding var value: Step
    /// Half the knob: the slider's first and last step lie that far inside.
    private let inset: CGFloat = 10

    var body: some View {
        let index = Binding(
            get: { Double(steps.firstIndex(of: value) ?? 0) },
            set: { value = steps[min(max(Int($0.rounded()), 0), steps.count - 1)] }
        )
        VStack(spacing: 4) {
            Slider(value: index, in: 0...Double(steps.count - 1), step: 1) { Text(name) }
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityValue(value[keyPath: label])
            GeometryReader { geometry in
                ForEach(Array(steps.enumerated()), id: \.element) { position, each in
                    Button { value = each } label: {
                        Text(each[keyPath: label])
                            .font(.system(size: 11, weight: each == value ? .semibold : .regular))
                            .foregroundStyle(each == value ? Theme.accent : Theme.textSecondary)
                            .fixedSize()
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(each[keyPath: help])
                    .position(x: inset + (geometry.size.width - 2 * inset) * CGFloat(position) / CGFloat(steps.count - 1), y: 8)
                }
            }
            .frame(height: 16)
        }
        .padding(.horizontal, 22)
    }
}

/// Settings: what a new chat starts with. Chats that exist keep what they have.
struct NewChatSettings: View {
    @Environment(AppModel.self) private var app
    @State private var isChoosing = false

    var body: some View {
        @Bindable var app = app
        let tools = app.defaultChatTools
        Section {
            ChatStyleControls(style: $app.defaultAnswerStyle)
                .padding(.vertical, 4)
            LabeledContent("Werkzeuge") {
                HStack(spacing: 8) {
                    if tools.effective(isRemote: app.financeLocked).mode == .selective {
                        Text(tools.groups.count == 1 ? "1 Modul" : "\(tools.groups.count) Module")
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Menu(tools.effective(isRemote: app.financeLocked).mode.label) {
                        ToolModeItems(mode: tools.effective(isRemote: app.financeLocked).mode, isRemote: app.financeLocked) { mode in
                            guard mode != .selective else { return isChoosing = true }
                            app.defaultChatTools.mode = mode
                        }
                    }
                    .fixedSize()
                }
            }
            .sheet(isPresented: $isChoosing) {
                ToolRightsSheet(title: "Was dürfen neue Chats?", settings: tools) { app.defaultChatTools = $0 }
                    .environment(app)
            }
        } header: {
            Text("Neue Chats")
        } footer: {
            Text("Damit beginnt jeder neue Chat; im Eingabefeld lässt es sich für den einzelnen Chat ändern. Länge, Struktur und Sprache gehen Personas, Skills und dem System-Prompt vor und gelten auch für neue Chats im Mini-Chat und in der Suchleiste. Die Werkzeuge gelten nur für Chats im Hauptfenster. AUTO ist ein Blankoschein: Der Chat liest, schreibt und löscht in allen Modulen, ohne zu fragen. Nur das Senden von Mails, das Gedächtnis und Heikles nach fremden Inhalten fragen weiterhin. Mit Modellen von CometAPI ist AUTO immer abgeschaltet.")
                .foregroundStyle(Theme.textTertiary)
        }
    }
}
