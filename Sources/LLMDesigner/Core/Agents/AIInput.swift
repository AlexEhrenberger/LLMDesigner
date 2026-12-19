import Foundation

// What a person asks the model at an input (the chat's composer, the Writer assistant, a button that starts a
// research …) goes to the model only through one door: `AppModel.submitAI` or `AppModel.gateAI`. There the order
// (`AIInput`) passes the guards (`AIGuard`) one after another; only then the function behind the input runs with it.
// The first guard asks the person what to do while other agents are at work (pause them, wait for them, stop them);
// further guards go into the same list (`AppModel.aiGuards`). Agents and actions (llmd, MCP, AgentSteps runs) don't
// pass this door: they have no person at the input to ask, and their requests go through the approval check.

/// Where the person asked.
enum AIOrigin: String, Sendable, CaseIterable {
    case chat
    case miniChat
    case quickBar
    case writer
    case presenter
    case research
    case bakery
    case podcast
    case learning
    case agentSteps
    case analysis
    case finance
    case other

    var label: String {
        switch self {
        case .chat: "Chat"
        case .miniChat: "Mini-Chat"
        case .quickBar: "Schnellzugriff"
        case .writer: "Writer Studio"
        case .presenter: "Presenter Studio"
        case .research: "Research Studio"
        case .bakery: "CodeBakery"
        case .podcast: "Podcast Studio"
        case .learning: "Learning Studio"
        case .agentSteps: "AgentSteps"
        case .analysis: "Inhaltsanalyse"
        case .finance: "Finance Studio"
        case .other: "App"
        }
    }
}

/// The window whose person is asked when a guard has a question.
enum AIWindow: Sendable {
    case main
    case miniChat
    case quickBar
    case voiceChat
}

/// One order for the model, as the person gave it at an input. Guards may change it (shorten the text, note jobs
/// to go on with afterwards) before the function behind the input gets it.
struct AIInput: Identifiable, Sendable {
    let id: UUID
    /// What the person wrote; for a button, what it asks for.
    var text: String
    /// How the order shows while it waits ("Antwort in „Reise“", "Recherche starten").
    var title: String
    var symbol: String
    var origin: AIOrigin
    var chatID: UUID?
    var documentID: UUID?
    var window: AIWindow
    /// Agents paused for this order: they go on once it is done.
    var resumes: [UUID] = []

    init(id: UUID = UUID(), text: String, title: String, symbol: String = "sparkles", origin: AIOrigin,
         chatID: UUID? = nil, documentID: UUID? = nil, window: AIWindow = .main) {
        self.id = id
        self.text = text
        self.title = title
        self.symbol = symbol
        self.origin = origin
        self.chatID = chatID
        self.documentID = documentID
        self.window = window
    }
}

/// When an order that waits may start.
struct AIStartCondition: Sendable, Equatable {
    /// Agents that must have ended (finished, failed or stopped).
    var ended: Set<UUID> = []
    /// Agents that must have ended or, paused, have no request at the model any more.
    var idle: Set<UUID> = []
    /// The order queues behind earlier ones and starts only when no order of the line still runs; otherwise it
    /// starts as soon as its agents allow it.
    var inLine = false

    func merged(with other: AIStartCondition) -> AIStartCondition {
        AIStartCondition(ended: ended.union(other.ended), idle: idle.union(other.idle), inLine: inLine || other.inLine)
    }
}

enum AIGuardVerdict: Sendable, Equatable {
    /// On to the next guard.
    case pass
    /// The order is not carried out. The text, if any, tells the person why.
    case refuse(String?)
    /// The order waits until the condition holds (`AIActivity.waiting`).
    case wait(AIStartCondition)
}

/// A check between an input and the function that sends its text to the model. Guards run in the order of
/// `AppModel.aiGuards`; the first that refuses ends the order. A guard may change the order.
@MainActor
protocol AIGuard {
    /// Shown when the guard refuses without a reason of its own.
    var name: String { get }
    func check(_ input: inout AIInput, app: AppModel) async -> AIGuardVerdict
}

/// The order whose function runs now, for the agents its work starts (`AIJob.inputID`). Tasks inherit it.
enum AIInputScope {
    @TaskLocal static var current: UUID?
}

// MARK: - Busy agents

/// What the person chose when agents were at work.
enum AIGateChoice: Sendable, Equatable {
    /// Pause the agents, do the new order, then let them go on.
    case pause
    /// Let the agents finish, then do the new order.
    case queue
    /// Stop the agents and do the new order now.
    case stop
}

/// The question the gate puts to the person: what to do with the agents at work for the new order.
@MainActor
@Observable
final class AIGateQuestion: Identifiable {
    let id = UUID()
    let input: AIInput
    /// The agents at work when the person asked.
    let jobIDs: [UUID]
    @ObservationIgnored private var continuation: CheckedContinuation<AIGateChoice?, Never>?
    /// An answer that came before anyone waited for it.
    @ObservationIgnored private var early: AIGateChoice??

    init(input: AIInput, jobIDs: [UUID]) {
        self.input = input
        self.jobIDs = jobIDs
    }

    func wait() async -> AIGateChoice? {
        if let early { return early }
        return await withCheckedContinuation { continuation = $0 }
    }

    /// Only the first answer counts.
    func resolve(_ choice: AIGateChoice?) {
        guard early == nil else { return }
        early = .some(choice)
        continuation?.resume(returning: choice)
        continuation = nil
    }
}

/// The first guard: while agents are at work, the person decides whether they pause (and go on afterwards), the new
/// order waits for them, or they stop. Agents that work in the background (follow-up questions, outlines) and paused
/// ones don't count.
struct BusyAgentsGuard: AIGuard {
    let name = "Agenten arbeiten"

    func check(_ input: inout AIInput, app: AppModel) async -> AIGuardVerdict {
        await decide(&input, activity: app.aiActivity)
    }

    func decide(_ input: inout AIInput, activity: AIActivity) async -> AIGuardVerdict {
        let busy = activity.busyJobs
        guard !busy.isEmpty else { return .pass }
        let question = AIGateQuestion(input: input, jobIDs: busy.map(\.id))
        guard let choice = await activity.ask(question) else { return .refuse(nil) }
        // The agents may have changed while the question was open.
        let still = question.jobIDs.compactMap { id in activity.jobs.first { $0.id == id && $0.isActive } }
        switch choice {
        case .pause:
            let pausable = still.filter { $0.canPause && !$0.isPaused }
            for job in pausable { activity.pause(job.id) }
            input.resumes += pausable.map(\.id)
            // What can't pause (an answer that is appearing) is waited for; paused agents until their request is back.
            let rest = still.filter { job in !pausable.contains { $0.id == job.id } && !job.isPaused }
            return .wait(AIStartCondition(ended: Set(rest.map(\.id)), idle: Set(pausable.map(\.id))))
        case .queue:
            return .wait(AIStartCondition(ended: Set(still.map(\.id)), inLine: true))
        case .stop:
            let ids = still.map(\.id)
            for id in ids { activity.stop(id, reason: "Rückfrage „Agenten arbeiten“ beim neuen Auftrag „\(input.title)“: Stoppen gewählt") }
            // A stopped chat answer clears its chat's state when its task ends; the new one must not start before.
            await activity.settle(ids)
            return .pass
        }
    }
}

// MARK: - Waiting orders

/// An order that waits for agents, in AgentSteps and on the start page.
@MainActor
@Observable
final class AIWaitingOrder: Identifiable {
    var id: UUID { input.id }
    let input: AIInput
    let condition: AIStartCondition
    let queuedAt = Date()
    @ObservationIgnored let run: @MainActor (AIInput) async -> Void
    @ObservationIgnored let removed: (@MainActor () -> Void)?

    init(input: AIInput, condition: AIStartCondition, run: @escaping @MainActor (AIInput) async -> Void, removed: (@MainActor () -> Void)?) {
        self.input = input
        self.condition = condition
        self.run = run
        self.removed = removed
    }
}
