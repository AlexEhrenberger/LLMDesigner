import LLMDProtocol
import SwiftUI

/// The entries AUTO, SELEKTIV and AUS of a tool menu. `choose` hears of every click, also on the current entry:
/// SELEKTIV opens its dialog again that way.
struct ToolModeItems: View {
    let mode: ChatToolMode
    /// The model answers from outside this Mac: no blank cheque.
    let isRemote: Bool
    let choose: (ChatToolMode) -> Void

    var body: some View {
        ForEach(ChatToolMode.allCases, id: \.self) { each in
            Toggle(isOn: Binding(get: { each == mode }, set: { _ in choose(each) })) {
                Text(each == .selective ? each.label + " …" : each.label)
                Text(each == .auto && isRemote ? "Gesperrt, solange CometAPI die Quelle ist" : each.summary)
            }
            .disabled(each == .auto && isRemote)
        }
    }
}

/// Whether this chat may work in the studios: everything, what the person ticked, or nothing.
struct ChatToolsMenu: View {
    @Environment(AppModel.self) private var app
    @State private var isChoosing = false
    @State private var hovering = false

    var body: some View {
        let mode = app.effectiveTools.mode
        let available = app.canUseLookupTools
        Menu {
            Section("Werkzeuge") {
                ToolModeItems(mode: mode, isRemote: app.financeLocked, choose: choose)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: mode == .off ? "bolt" : "bolt.fill")
                    .font(.system(size: 14, weight: .medium))
                // The blank cheque must be seen at a glance.
                if mode == .auto {
                    Text(mode.label).font(.system(size: 12.5, weight: .medium))
                }
            }
            .foregroundStyle(!available ? Theme.textTertiary.opacity(0.6) : mode != .off ? Theme.accent : hovering ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, mode == .auto ? 11 : 0)
            .frame(minWidth: 32, minHeight: 32)
            .background(Capsule().fill(mode == .auto ? Theme.accent.opacity(0.16) : hovering && available ? Theme.hover : .clear))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!available)
        .onHover { hovering = $0 }
        .help(help(mode: mode, available: available))
        .accessibilityLabel("Werkzeuge")
        .accessibilityValue(mode.label)
        .sheet(isPresented: $isChoosing) {
            ToolRightsSheet(title: "Was darf dieser Chat?", settings: app.activeTools) { app.setTools($0) }
                .environment(app)
        }
    }

    private func choose(_ mode: ChatToolMode) {
        guard mode != .selective else { return isChoosing = true }
        var tools = app.activeTools
        tools.mode = mode
        app.setTools(tools)
    }

    private func help(mode: ChatToolMode, available: Bool) -> String {
        guard available else { return "Werkzeuge: Das gewählte Modell kann keine Werkzeuge nutzen" }
        if app.activeTools.mode == .auto, mode == .off { return ChatToolSettings.remoteReason }
        return switch mode {
        case .auto: "Werkzeuge AUTO: Der Chat darf in allen Modulen lesen, schreiben und löschen"
        case .selective: "Werkzeuge SELEKTIV: \(app.effectiveTools.groups.count) Module freigegeben"
        case .off: "Werkzeuge AUS: Der Chat liest und ändert nur, was mit ihm verknüpft ist"
        }
    }
}

/// SELEKTIV: which modules a chat may use, and for each whether it may read, write and destroy. It counts once
/// "Übernehmen" is pressed.
struct ToolRightsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let title: String
    let onSave: (ChatToolSettings) -> Void
    @State private var ticks: [String: Set<ActionKind>]
    @State private var asksBeforeChanges: Bool

    static let columnWidth: CGFloat = 84

    init(title: String, settings: ChatToolSettings, onSave: @escaping (ChatToolSettings) -> Void) {
        self.title = title
        self.onSave = onSave
        _ticks = State(initialValue: settings.ticks)
        _asksBeforeChanges = State(initialValue: !settings.groups.isEmpty && settings.approval == .ask)
    }

    var body: some View {
        let modules = modules
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Nur was du anhakst, kann der Chat benutzen. „Destruktiv“ heißt löschen, exportieren, senden, ins Netz gehen und das Gedächtnis lesen.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            Divider().overlay(Theme.border)
            header(modules)
            Divider().overlay(Theme.border)
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(modules) { module in
                        ToolRightsRow(module: module, ticked: ticks[module.id] ?? []) { kind, isOn in set(kind, isOn, of: module.id) }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .frame(height: 400)
            Divider().overlay(Theme.border)
            footer
        }
        .frame(width: 680)
        .background(Theme.surface)
    }

    private func header(_ modules: [ToolModule]) -> some View {
        HStack(spacing: 0) {
            Text("MODUL")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Theme.textTertiary)
            Spacer(minLength: 0)
            ForEach(ActionKind.allCases, id: \.self) { kind in
                let able = modules.filter { $0.kinds.contains(kind) && !$0.isLocked }
                let all = !able.isEmpty && able.allSatisfy { ticks[$0.id]?.contains(kind) == true }
                Button { able.forEach { set(kind, !all, of: $0.id) } } label: {
                    Text(kind.label.capitalized)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(all ? Theme.accent : Theme.textSecondary)
                        .frame(width: Self.columnWidth, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(all ? "Bei allen Modulen abwählen" : "Bei allen Modulen anhaken")
            }
        }
        .padding(.horizontal, 18)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $asksBeforeChanges) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vor jeder Änderung nachfragen")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Ohne Haken handelt der Chat selbst. Mails senden, das Gedächtnis und Heikles nach fremden Inhalten fragen immer.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.checkbox)
            HStack(spacing: 10) {
                Text(count == 0 ? "Nichts freigegeben: Werkzeuge AUS" : count == 1 ? "1 Modul freigegeben" : "\(count) Module freigegeben")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Übernehmen") {
                    onSave(.selective(ticks, asksBeforeChanges: asksBeforeChanges))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
    }

    private var count: Int { ticks.values.filter { !$0.isEmpty }.count }

    private var modules: [ToolModule] {
        ChatToolGroups.labels.map { id, label in
            let (name, detail) = ChatToolGroups.parts(of: label)
            let kinds = app.actionRegistry.map { ChatToolGroups.kinds(of: id, in: $0) } ?? Set(ActionKind.allCases)
            return ToolModule(id: id, name: name, detail: detail, kinds: kinds, isLocked: app.financeLocked && FinanceFirewall.isLockedAction(id))
        }
    }

    private func set(_ kind: ActionKind, _ isOn: Bool, of group: String) {
        if isOn { ticks[group, default: []].insert(kind) } else { ticks[group]?.remove(kind) }
    }
}

private struct ToolModule: Identifiable {
    let id: String
    let name: String
    let detail: String
    /// What its actions can do at all.
    let kinds: Set<ActionKind>
    /// FinanceStudio and the inbox while CometAPI is the source.
    let isLocked: Bool

    var symbol: String {
        if id == "chat.private" { return "brain.head.profile" }
        return StudioApplication(rawValue: id.split(separator: ".").first.map(String.init) ?? "")?.symbol ?? "bubble.left.and.bubble.right"
    }
}

private struct ToolRightsRow: View {
    let module: ToolModule
    let ticked: Set<ActionKind>
    let onChange: (ActionKind, Bool) -> Void

    var body: some View {
        let isOn = !ticked.isEmpty && !module.isLocked
        HStack(spacing: 0) {
            Image(systemName: module.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? Theme.accent : Theme.textTertiary)
                .frame(width: 22)
                .padding(.trailing, 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                let detail = module.isLocked ? "Gesperrt, solange CometAPI die Quelle ist" : module.detail
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            ForEach(ActionKind.allCases, id: \.self) { kind in
                Group {
                    if module.kinds.contains(kind) {
                        Toggle("\(module.name): \(kind.label)", isOn: Binding(get: { ticked.contains(kind) }, set: { onChange(kind, $0) }))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                    } else {
                        Text("–")
                            .foregroundStyle(Theme.textTertiary.opacity(0.5))
                            .help("In diesem Modul gibt es dafür keine Werkzeuge")
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: ToolRightsSheet.columnWidth)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .disabled(module.isLocked)
        .opacity(module.isLocked ? 0.55 : 1)
    }
}
