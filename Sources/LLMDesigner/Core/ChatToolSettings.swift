import Foundation
import LLMDProtocol

/// Whether a chat may act in the studios: everything, what the person ticked, or nothing.
enum ChatToolMode: String, Codable, CaseIterable, Sendable {
    case auto, selective, off

    var label: String {
        switch self {
        case .auto: "AUTO"
        case .selective: "SELEKTIV"
        case .off: "AUS"
        }
    }

    var summary: String {
        switch self {
        case .auto: "Der Chat darf alles"
        case .selective: "Du legst die Berechtigungen fest"
        case .off: "Der Chat benutzt keine Werkzeuge"
        }
    }
}

/// What a chat may do with tools. The rules in `ActionPolicy` and an action's own question (sending a mail, reading
/// the memory) stay above this: no mode switches them off.
struct ChatToolSettings: Codable, Equatable, Sendable {
    var mode = ChatToolMode.off
    /// SELEKTIV: the groups (`ChatToolGroups`) the chat may use. They are kept while the mode is another one.
    var groups: [String] = []
    /// The kinds allowed per group; a group without an entry may do everything.
    var rights: [String: [ActionKind]] = [:]
    /// SELEKTIV: how much of it runs without asking.
    var approval = ChatToolApproval.ask

    static let remoteReason = "AUTO ist gesperrt, solange CometAPI die Quelle ist: Ein Modell außerhalb dieses Macs bekommt keinen Blankoschein."

    /// As it counts for this answer. A model outside this Mac (CometAPI) never gets AUTO: the chat then has no tools,
    /// not the ticked ones, because nobody ticked anything for this case.
    func effective(isRemote: Bool) -> ChatToolSettings {
        guard isRemote, mode == .auto else { return self }
        var settings = self
        settings.mode = .off
        return settings
    }

    func kinds(of group: String) -> Set<ActionKind> {
        guard groups.contains(group) else { return [] }
        return rights[group].map(Set.init) ?? Set(ActionKind.allCases)
    }

    /// Whether the chat may use this action at all.
    func allows(_ action: ActionDescriptor) -> Bool {
        switch mode {
        case .off: false
        case .auto: ChatToolGroups.members.values.contains { $0.contains(action.id) }
        case .selective: groups.contains { ChatToolGroups.members[$0]?.contains(action.id) == true && kinds(of: $0).contains(action.kind) }
        }
    }

    /// How an allowed action counts; nil leaves it to the channel's level from the settings.
    func level(for kind: ActionKind, isSensitive: Bool) -> ActionPolicy.Level? {
        (mode == .auto ? .allowAll : approval).level(for: kind, isSensitive: isSensitive)
    }

    /// What the person ticked in the dialog. Nothing ticked means no tools.
    static func selective(_ ticked: [String: Set<ActionKind>], asksBeforeChanges: Bool) -> ChatToolSettings {
        let ticked = ticked.filter { !$0.value.isEmpty }
        guard !ticked.isEmpty else { return ChatToolSettings() }
        return ChatToolSettings(
            mode: .selective,
            groups: ChatToolGroups.labels.map(\.id).filter { ticked[$0] != nil },
            rights: ticked.mapValues { kinds in ActionKind.allCases.filter(kinds.contains) },
            approval: asksBeforeChanges ? .ask : .allowAll
        )
    }

    /// The same as ticks, also for chats from before the dialog: there "Änderungen erlauben" asked before deleting,
    /// which the dialog shows as no tick for it.
    var ticks: [String: Set<ActionKind>] {
        Dictionary(uniqueKeysWithValues: groups.filter(ChatToolGroups.isKnown).map { group in
            (group, rights[group] == nil && approval == .allowWrites ? [.read, .write] : kinds(of: group))
        })
    }
}

extension Chat {
    var tools: ChatToolSettings {
        get {
            let groups = actionGroups ?? []
            return ChatToolSettings(mode: actionMode ?? (groups.isEmpty ? .off : .selective), groups: groups,
                                    rights: actionRights ?? [:], approval: actionApproval ?? .ask)
        }
        set {
            actionMode = newValue.mode == .off && newValue.groups.isEmpty ? nil : newValue.mode
            actionGroups = newValue.groups.isEmpty ? nil : newValue.groups
            actionRights = newValue.rights.isEmpty ? nil : newValue.rights
            actionApproval = newValue.approval == .ask ? nil : newValue.approval
        }
    }

    /// AUTO: the groups this chat's tools come from. All of them would take a local model over a minute to read with
    /// every question, so only what the questions name and what answers already used go along; the model fetches the
    /// rest (`ChatActionTools.loadName`). It only grows, so the beginning of the prompt stays in the prefix cache.
    var autoToolGroups: [String] {
        var found = Set<String>()
        for message in messages {
            if message.role == .user { found.formUnion(QuickBarTools.groups(for: message.content)) }
            for step in message.toolSteps ?? [] where step.kind == .action && step.status == .done {
                if let group = ChatToolGroups.group(of: step.argument) { found.insert(group) }
            }
        }
        return ChatToolGroups.labels.map(\.id).filter(found.contains)
    }
}
