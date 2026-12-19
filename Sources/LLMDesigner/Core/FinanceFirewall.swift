import Foundation
import LLMDProtocol

/// While a source outside this Mac (CometAPI) answers, nothing of FinanceStudio or of the E-Mail module may reach a
/// model: no action of theirs, no chat or run that has their results in it, no file of the `Finanzen` or `E-Mail`
/// folder, no picture of the open studio. The protection lives in these checks, called at every door (registry, chat,
/// Thalamus, studios, client), never in a prompt: whatever the model is told or tells, the doors stay shut.
enum FinanceFirewall {
    static let reason = "FinanceStudio ist gesperrt, solange CometAPI die Quelle ist: Finanzdaten verlassen diesen Mac nicht."
    static let emailReason = "Das E-Mail-Modul ist gesperrt, solange CometAPI die Quelle ist: Mails verlassen diesen Mac nicht."
    static let chatReason = "Dieser Chat enthält Ergebnisse aus dem FinanceStudio oder dem E-Mail-Modul und kann darum nicht über CometAPI weitergehen. Wechsle für ihn zu LM Studio oder Kapitsa."
    static let agentReason = "Dieser Lauf arbeitet mit dem FinanceStudio oder dem E-Mail-Modul und läuft darum nicht über CometAPI. Wechsle zu LM Studio oder Kapitsa."
    static let glanceReason = "Das FinanceStudio oder das Postfach ist zu sehen. Solange CometAPI die Quelle ist, geht kein Bildschirmfoto davon an das Modell."

    /// The modules whose data never go to an outside model: bookings, and mails (private, and written by others).
    static let lockedModules = ["finance", "email"]
    /// Their folders in the library.
    static let lockedFolders = ["Finanzen", "E-Mail"]

    /// The module's own actions (`finance.*`) and the chat tool group that holds them.
    static func isFinanceAction(_ id: String) -> Bool {
        id == "finance" || id.hasPrefix("finance.")
    }

    static func isEmailAction(_ id: String) -> Bool {
        id == "email" || id.hasPrefix("email.")
    }

    /// An action (or tool group) of a module that stays on this Mac.
    static func isLockedAction(_ id: String) -> Bool {
        isFinanceAction(id) || isEmailAction(id)
    }

    /// The tool names a model sees (`ChatActionTools.toolName`: dots become underscores).
    static func isFinanceTool(_ name: String) -> Bool {
        name.hasPrefix("finance_")
    }

    static func isLockedTool(_ name: String) -> Bool {
        lockedModules.contains { name.hasPrefix("\($0)_") }
    }

    /// A chat that has a result of a locked module's action in its history. Failed calls carried nothing back.
    static func touchesFinance(_ chat: Chat) -> Bool {
        chat.messages.contains { message in
            (message.toolSteps ?? []).contains { $0.kind == .action && $0.status != .failed && isLockedAction($0.argument) }
        }
    }

    /// A run of AgentSteps whose plan reads or changes FinanceStudio or mail, in an action step or as a tool of a
    /// model step.
    static func touchesFinance(_ plan: [AgentStepDefinition]) -> Bool {
        plan.contains { step in
            step.action.map(isLockedAction) == true || (step.tools ?? []).contains(where: isLockedAction)
        }
    }

    // MARK: Files

    /// The library's finance folder (`Finanzen/`), without following links, as `FinanceLibrary` writes it.
    static func financeFolder(in library: URL) -> URL {
        library.appendingPathComponent("Finanzen", isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
    }

    /// Whether a path is a locked folder (`Finanzen/`, `E-Mail/`), lies in one, or is a folder that holds one
    /// (importing the library folder or the home folder would take the bookings and mails along).
    static func pathReachesFinance(_ path: String, library: URL) -> Bool {
        var text = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("file://"), let url = URL(string: text) { text = url.path }
        guard text.hasPrefix("/") || text.hasPrefix("~") else { return false }
        let target = URL(fileURLWithPath: (text as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return lockedFolders.contains { name in
            let locked = library.appendingPathComponent(name, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath().pathComponents
            let shared = zip(target, locked).prefix { $0 == $1 }.count
            // Either one starts with the other: inside, the same, or above.
            return shared == min(target.count, locked.count)
        }
    }

    /// The first path among the call's parameters (at any depth) that reaches the finance folder.
    static func financePath(in args: JSONValue, library: URL) -> String? {
        switch args {
        case .string(let text):
            return pathReachesFinance(text, library: library) ? text : nil
        case .array(let items):
            return items.lazy.compactMap { financePath(in: $0, library: library) }.first
        case .object(let fields):
            return fields.keys.sorted().lazy.compactMap { financePath(in: fields[$0]!, library: library) }.first
        default:
            return nil
        }
    }

    // MARK: Requests

    /// The last door, in the client itself: a request to an outside source must neither offer a finance tool nor carry
    /// a finance call from earlier rounds. Text can't be told apart here; the doors before this one see to that.
    static func checkRequest(messages: [ChatPayloadMessage], tools: [ToolDefinition]?) throws {
        if (tools ?? []).contains(where: { isLockedTool($0.function.name) }) { throw LLMError.server(reason) }
        let calls = messages.flatMap { $0.toolCalls ?? [] }
        if calls.contains(where: { isLockedTool($0.function.name) }) { throw LLMError.server(reason) }
    }
}

extension AppModel {
    /// Whether what a model reads leaves this Mac now.
    var financeLocked: Bool { provider.sendsDataAway }

    /// The chats with finance results; their memories and their history stay away from an outside source.
    var financeChatIDs: Set<Chat.ID> {
        Set(chats.filter(FinanceFirewall.touchesFinance).map(\.id))
    }

    /// Why a chat can't go on with this client, if it can't.
    func financeRefusal(for chat: Chat, client: LLMClient) -> String? {
        client.provider.sendsDataAway && FinanceFirewall.touchesFinance(chat) ? FinanceFirewall.chatReason : nil
    }

    /// Whether FinanceStudio or the inbox is on screen: in the main area or as a module in the power access.
    var financeVisible: Bool {
        financeStudioOpen || emailStudioOpen || (power.isOn && (power.module == .finance || power.module == .email))
    }
}

extension ActionRegistry {
    /// The firewall at the registry: for the app's own model (chat, AgentSteps) while CometAPI answers. Checked before
    /// anything looks at the target, so a closed door doesn't say what is behind it.
    func financeRefusal(_ descriptor: ActionDescriptor, args: JSONValue, app: AppModel, state: RunState) -> String? {
        guard state.channel == .chat || state.channel == .agent, app.financeLocked || state.modelIsRemote else { return nil }
        if FinanceFirewall.isFinanceAction(descriptor.id) || descriptor.module == "finance" { return FinanceFirewall.reason }
        if FinanceFirewall.isEmailAction(descriptor.id) || descriptor.module == "email" { return FinanceFirewall.emailReason }
        // Another chat that has finance results in it can't be read or asked from here.
        if let name = args["chat"]?.stringValue, let chat = try? app.actionChat(name), FinanceFirewall.touchesFinance(chat) {
            return FinanceFirewall.chatReason
        }
        if let path = FinanceFirewall.financePath(in: args, library: AppLibrary.current.url) {
            return "„\(path)“ führt in die Daten des FinanceStudio oder des E-Mail-Moduls. Sie verlassen diesen Mac nicht, solange CometAPI die Quelle ist."
        }
        return nil
    }
}
