import Foundation
import LLMDProtocol

/// The ways an action can be reached.
enum ActionChannel: String, Codable, Sendable, CaseIterable {
    /// `agent` is a run of AgentSteps: the app's own model working through a task while no one may be watching.
    case ui, cli, mcp, chat, agent

    var label: String {
        switch self {
        case .ui: "Oberfläche"
        case .cli: "Terminal"
        case .mcp: "MCP"
        case .chat: "Chat"
        case .agent: "Agent"
        }
    }

    /// A file named by a path comes into the library (or before the model) only after the person agreed. A model
    /// (a chat, an agent working through a task while no one may be watching) or a program behind MCP could name any
    /// file on this Mac, and once it is in the library it can read it back. The person at the app or in the terminal
    /// names their own files.
    var asksBeforeReadingFiles: Bool {
        switch self {
        case .chat, .mcp, .agent: true
        case .ui, .cli: false
        }
    }
}

/// One thing the app can do, reachable from the terminal, MCP and the chat. Actions are thin wrappers around what
/// `AppModel` already does. `Args` and `Output` are plain Codable types; the schema in the descriptor is what is
/// checked and published, so it decides what comes in.
@MainActor
protocol LLMDAction {
    associatedtype Args: Decodable & Sendable
    associatedtype Output: Encodable & Sendable

    static var descriptor: ActionDescriptor { get }

    /// What the safety rule has to know before the action runs. The default adds nothing.
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight

    static func run(_ args: Args, context: ActionContext) async throws -> Output
}

extension LLMDAction {
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight { ActionPreflight() }
}

/// What only a look at the concrete call can tell.
struct ActionPreflight: Sendable {
    /// This call reads content of foreign origin, even if the action in general doesn't.
    var readsUntrusted = false
    /// This call reads private data, even if the action in general doesn't.
    var readsSensitive = false
    /// The call needs the person's consent whatever the rule says, for this reason.
    var needsConsent: String?
    /// The call stays where the person said it may: a file in the export folder. The level of "write" applies then
    /// instead of "destructive". The rules about foreign and private data still hold.
    var isInSafePlace = false
    /// For the dialog and the log: what the call is about.
    var target: String?
    /// For the dialog: an excerpt of the data.
    var detail: String?
    /// For the dialog: a whole text the person vouches for by agreeing. An excerpt would let what stands after it
    /// pass unread.
    var review: String?
    /// The version of the text the call is about. When the person has to agree first, the text may change while the
    /// dialog is open; then the call no longer fits what it was made for.
    var version: String?
}

/// No parameters.
struct NoArgs: Decodable, Sendable {}

/// The person's yes to one call, with the version of the content they said it to. Only the registry makes one, after a
/// dialog or an agent's inbox was answered; an action that must never run without a yes asks for it.
struct ActionConsent: Sendable {
    let action: String
    let version: String?
}

/// Everything an action may use.
@MainActor
struct ActionContext {
    let app: AppModel
    let channel: ActionChannel
    let run: RunState
    let undoGroup: UndoGroup
    let registry: ActionRegistry
    /// Set when the person agreed to this very call; nil when it ran without a question.
    var consent: ActionConsent?

    /// The editor's pending text in the model, so an action sees what the person sees.
    func flushEditor() {
        app.flushEdits()
    }
}
