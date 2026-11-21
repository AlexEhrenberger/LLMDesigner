import Foundation
import LLMDProtocol

/// While a source outside this Mac (CometAPI) answers, nothing of FinanceStudio may reach a model: no finance action,
/// no chat or run that has finance results in it, no file of the `Finanzen` folder, no picture of the open studio.
/// The protection lives in these checks, called at every door (registry, chat, Thalamus, studios, client), never in a
/// prompt: whatever the model is told or tells, the doors stay shut.
enum FinanceFirewall {
    static let reason = "FinanceStudio ist gesperrt, solange CometAPI die Quelle ist: Finanzdaten verlassen diesen Mac nicht."
    static let chatReason = "Dieser Chat enthält Ergebnisse aus dem FinanceStudio und kann darum nicht über CometAPI weitergehen. Wechsle für ihn zu LM Studio oder Kapitsa."
    static let agentReason = "Dieser Lauf arbeitet mit dem FinanceStudio und läuft darum nicht über CometAPI. Wechsle zu LM Studio oder Kapitsa."
    static let glanceReason = "Das FinanceStudio ist zu sehen. Solange CometAPI die Quelle ist, geht kein Bildschirmfoto davon an das Modell."

    /// The module's own actions (`finance.*`) and the chat tool group that holds them.
    static func isFinanceAction(_ id: String) -> Bool {
        id == "finance" || id.hasPrefix("finance.")
    }

    /// The tool names a model sees (`ChatActionTools.toolName`: dots become underscores).
    static func isFinanceTool(_ name: String) -> Bool {
        name.hasPrefix("finance_")
    }

    /// A chat that has a finance action's result in its history. Failed calls carried nothing back.
    static func touchesFinance(_ chat: Chat) -> Bool {
        chat.messages.contains { message in
            (message.toolSteps ?? []).contains { $0.kind == .action && $0.status != .failed && isFinanceAction($0.argument) }
        }
    }

    /// A run of AgentSteps whose plan reads or changes FinanceStudio, in an action step or as a tool of a model step.
    static func touchesFinance(_ plan: [AgentStepDefinition]) -> Bool {
        plan.contains { step in
            step.action.map(isFinanceAction) == true || (step.tools ?? []).contains(where: isFinanceAction)
        }
    }

    // MARK: Files

    /// The library's finance folder (`Finanzen/`), without following links, as `FinanceLibrary` writes it.
    static func financeFolder(in library: URL) -> URL {
        library.appendingPathComponent("Finanzen", isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
    }

    /// Whether a path is the finance folder, lies in it, or is a folder that holds it (importing the library folder or
    /// the home folder would take the bookings along).
    static func pathReachesFinance(_ path: String, library: URL) -> Bool {
        var text = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("file://"), let url = URL(string: text) { text = url.path }
        guard text.hasPrefix("/") || text.hasPrefix("~") else { return false }
        let target = URL(fileURLWithPath: (text as NSString).expandingTildeInPath).standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let finance = financeFolder(in: library).pathComponents
        let shared = zip(target, finance).prefix { $0 == $1 }.count
        // Either one starts with the other: inside, the same, or above.
        return shared == min(target.count, finance.count)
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
        if (tools ?? []).contains(where: { isFinanceTool($0.function.name) }) { throw LLMError.server(reason) }
        let calls = messages.flatMap { $0.toolCalls ?? [] }
        if calls.contains(where: { isFinanceTool($0.function.name) }) { throw LLMError.server(reason) }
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

    /// Whether FinanceStudio is on screen: the studio in the main area or its module in the power access.
    var financeVisible: Bool {
        financeStudioOpen || (power.isOn && power.module == .finance)
    }
}

extension ActionRegistry {
    /// The firewall at the registry: for the app's own model (chat, AgentSteps) while CometAPI answers. Checked before
    /// anything looks at the target, so a closed door doesn't say what is behind it.
    func financeRefusal(_ descriptor: ActionDescriptor, args: JSONValue, app: AppModel, state: RunState) -> String? {
        guard state.channel == .chat || state.channel == .agent, app.financeLocked || state.modelIsRemote else { return nil }
        if FinanceFirewall.isFinanceAction(descriptor.id) || descriptor.module == "finance" { return FinanceFirewall.reason }
        // Another chat that has finance results in it can't be read or asked from here.
        if let name = args["chat"]?.stringValue, let chat = try? app.actionChat(name), FinanceFirewall.touchesFinance(chat) {
            return FinanceFirewall.chatReason
        }
        if let path = FinanceFirewall.financePath(in: args, library: AppLibrary.current.url) {
            return "„\(path)“ führt in die Daten des FinanceStudio. \(FinanceFirewall.reason)"
        }
        return nil
    }
}
