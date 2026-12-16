import Foundation
import LLMDProtocol

extension ActionRegistry {
    func registerAIActivityActions() {
        register(AgentsActivityListAction.self)
        register(AgentsActivityPauseAction.self)
        register(AgentsActivityResumeAction.self)
        register(AgentsActivityStopAction.self)
    }
}

/// A model at work for the app, as agents read it.
struct AIJobInfo: Encodable, Sendable {
    var id: String
    var title: String
    /// "läuft", "pausiert", "fertig", "fehler", "gestoppt".
    var state: String
    /// What it does now: "denkt", "schreibt", "arbeitet", "pausiert" …
    var activity: String
    var detail: String?
    var startedAt: Date
    var endedAt: Date?
    var seconds: Int
    var requests: Int
    var model: String?
    var source: String?
    /// The AgentSteps run it is (see `agents.run.read`).
    var run: String?
    var canPause: Bool

    @MainActor
    init(_ job: AIJob, now: Date = Date()) {
        id = job.id.uuidString
        title = job.title
        state = switch job.state {
        case .running: job.isPaused ? "pausiert" : "läuft"
        case .finished: "fertig"
        case .failed: "fehler"
        case .stopped: "gestoppt"
        }
        activity = job.activity
        detail = job.subtitle
        startedAt = job.startedAt
        endedAt = job.endedAt
        seconds = Int(job.duration(now: now))
        requests = job.requests
        model = job.model
        source = job.provider?.label
        run = job.agentRunID?.uuidString
        canPause = job.canPause
    }
}

/// An order the person appended at an input while agents worked; it starts by itself once they are done.
struct AIWaitingInfo: Encodable, Sendable {
    var id: String
    var title: String
    /// Where the person asked ("Chat", "Writer Studio" …).
    var source: String
    /// What it waits for.
    var reason: String
    var queuedAt: Date

    @MainActor
    init(_ order: AIWaitingOrder, activity: AIActivity) {
        id = order.id.uuidString
        title = order.input.title
        source = order.input.origin.label
        reason = activity.reason(order)
        queuedAt = order.queuedAt
    }
}

struct AIJobRefArgs: Decodable, Sendable {
    var id: String
}

private let aiJobProperty: [String: JSONSchema] = ["id": .string("ID aus agents.activity.list")]

extension AppModel {
    /// A working agent by its ID.
    func actionAIJob(_ text: String) throws -> AIJob {
        guard let id = UUID(uuidString: text.trimmingCharacters(in: .whitespaces)) else {
            throw RPCError.invalidParams("„\(text)“ ist keine ID aus agents.activity.list.")
        }
        guard let job = aiActivity.jobs.first(where: { $0.id == id }) else {
            if aiActivity.job(id) != nil { throw RPCError.invalidTarget("Dieser Agent arbeitet nicht mehr.") }
            throw RPCError.notFound("Einen Agenten mit dieser ID gibt es nicht.")
        }
        return job
    }
}

struct AgentsActivityListAction: LLMDAction {
    struct Args: Decodable, Sendable {
        var ended: Bool?
    }
    struct Output: Encodable, Sendable {
        var working: [AIJobInfo]
        /// Orders of the person that wait for the working agents.
        var waiting: [AIWaitingInfo]
        var ended: [AIJobInfo]?
    }
    static let descriptor = ActionDescriptor(
        id: "agents.activity.list", summary: "Listet, wofür die KI gerade arbeitet (Chat-Antworten, Recherchen, Podcasts, Läufe …), welche Aufgaben der Person darauf warten und auf Wunsch, was zuletzt endete",
        kind: .read, security: .plainRead,
        input: .object(["ended": .boolean("Auch die zuletzt beendeten Agenten")]),
        output: .freeObject(), example: "llmd agents activity list", groups: ["agents.core"]
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output {
        let activity = context.app.aiActivity
        let now = Date()
        return Output(working: activity.jobs.map { AIJobInfo($0, now: now) },
                      waiting: activity.waiting.map { AIWaitingInfo($0, activity: activity) },
                      ended: args.ended == true ? activity.ended.map { AIJobInfo($0, now: now) } : nil)
    }
}

struct AgentsActivityPauseAction: LLMDAction {
    typealias Args = AIJobRefArgs
    static let descriptor = ActionDescriptor(
        id: "agents.activity.pause", summary: "Pausiert einen Agenten: er hält vor seiner nächsten Anfrage an das Modell an",
        kind: .write, security: .localWrite, input: .object(aiJobProperty, required: ["id"]), output: .freeObject(),
        example: "llmd agents activity pause --id …", groups: ["agents.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        try context.refuseAgents("Agenten pausieren")
        return ActionPreflight(target: try context.app.actionAIJob(args.id).title)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> AIJobInfo {
        let job = try context.app.actionAIJob(args.id)
        guard job.canPause else { throw RPCError.invalidTarget("„\(job.title)“ ist eine einzelne Antwort, die gerade erscheint; sie lässt sich nur stoppen.") }
        context.app.pauseAIJob(job.id)
        return AIJobInfo(job)
    }
}

struct AgentsActivityResumeAction: LLMDAction {
    typealias Args = AIJobRefArgs
    static let descriptor = ActionDescriptor(
        id: "agents.activity.resume", summary: "Lässt einen pausierten Agenten weiterarbeiten",
        kind: .write, security: .localWrite, input: .object(aiJobProperty, required: ["id"]), output: .freeObject(),
        example: "llmd agents activity resume --id …", groups: ["agents.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        try context.refuseAgents("Agenten fortsetzen")
        var check = ActionPreflight(target: try context.app.actionAIJob(args.id).title)
        if context.channel == .chat || context.channel == .mcp { check.needsConsent = "Der Agent arbeitet danach wieder selbstständig." }
        return check
    }
    static func run(_ args: Args, context: ActionContext) async throws -> AIJobInfo {
        let job = try context.app.actionAIJob(args.id)
        guard job.isPaused else { throw RPCError.invalidTarget("„\(job.title)“ ist nicht pausiert.") }
        context.app.resumeAIJob(job.id)
        return AIJobInfo(job)
    }
}

struct AgentsActivityStopAction: LLMDAction {
    typealias Args = AIJobRefArgs
    static let descriptor = ActionDescriptor(
        id: "agents.activity.stop", summary: "Stoppt einen Agenten und nimmt ihn aus der Liste; was er fertig hat, bleibt",
        kind: .write, security: .localWrite, input: .object(aiJobProperty, required: ["id"]), output: .freeObject(),
        example: "llmd agents activity stop --id …", groups: ["agents.core"]
    )
    static func preflight(_ args: Args, context: ActionContext) throws -> ActionPreflight {
        try context.refuseAgents("Agenten stoppen")
        return ActionPreflight(target: try context.app.actionAIJob(args.id).title)
    }
    static func run(_ args: Args, context: ActionContext) async throws -> OKOutput {
        let job = try context.app.actionAIJob(args.id)
        context.app.stopAIJob(job.id, reason: "Action agents.activity.stop über \(context.channel.label) (Lauf \(context.run.id))")
        return OKOutput(id: job.id.uuidString, message: "„\(job.title)“ gestoppt.")
    }
}
