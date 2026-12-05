import Foundation

// The orchestrator of AgentSteps: the person gives a goal and acceptance criteria; it thinks about how to reach the
// goal, hands the pieces to numbered agents, checks what they made against the criteria and sends agents again
// until the criteria hold or its rounds are used up. Criteria it proposes itself count only once the person confirms
// them. Stored with the tasks (`"art": "orchestrator"`); its run keeps the course in `"orchestrierung"`, and each of
// its agents is a run of its own that points to it (`"orchestrator"`).

enum AgentTaskKind: String, Codable, Sendable {
    case task = "aufgabe"
    case orchestrator
}

/// An acceptance criterion ("Quality Gate").
struct AgentCriterion: Codable, Hashable, Identifiable, Sendable {
    enum Origin: String, Codable, Sendable {
        case person
        case orchestrator
    }

    var id = UUID()
    var text: String
    var origin: Origin
    /// The person's criteria hold as written; the orchestrator's only after the person said yes.
    var confirmed: Bool

    init(text: String, origin: Origin, confirmed: Bool? = nil) {
        self.text = text
        self.origin = origin
        self.confirmed = confirmed ?? (origin == .person)
    }

    private enum CodingKeys: String, CodingKey { case id, text, origin = "herkunft", confirmed = "bestaetigt" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.soft(.id, UUID())
        text = c.soft(.text, "")
        origin = c.soft(.origin, .person)
        confirmed = c.soft(.confirmed, origin == .person)
    }
}

/// What an orchestrator's run has done so far: its thinking, the agents it sent, its checks and its question.
struct AgentOrchestration: Codable, Hashable, Sendable {
    enum Phase: String, Codable, Sendable {
        /// It thinks about how to reach the goal.
        case thinking = "denkt"
        /// It proposed criteria and waits for the person.
        case criteria = "kriterien"
        /// Its agents work.
        case agents = "agenten"
        /// It checks the result against the criteria.
        case checking = "prueft"
        /// Criteria open after the last round: it waits for the person to allow one more.
        case stuck = "haengt"
        case done = "fertig"

        var label: String {
            switch self {
            case .thinking: "denkt nach"
            case .criteria: "wartet auf deine Kriterien"
            case .agents: "Agenten arbeiten"
            case .checking: "prüft die Kriterien"
            case .stuck: "Kriterien offen – wartet auf dich"
            case .done: "fertig"
            }
        }
    }

    /// One agent the orchestrator sent.
    struct Assignment: Codable, Hashable, Identifiable, Sendable {
        var id = UUID()
        var title: String
        var instruction: String
        var tools: [String]
        var thinking = false
        /// Agents of one wave may work side by side; the next wave starts when this one is done.
        var wave = 1
        var round = 1
        /// The agent's run, once it started.
        var runID: UUID?
        var agentNumber: Int?

        private enum CodingKeys: String, CodingKey {
            case id, title = "titel", instruction = "auftrag", tools = "werkzeuge", thinking = "nachdenken", wave = "welle"
            case round = "runde", runID = "lauf", agentNumber = "agent"
        }

        init(title: String, instruction: String, tools: [String], thinking: Bool = false, wave: Int = 1, round: Int = 1) {
            self.title = title
            self.instruction = instruction
            self.tools = tools
            self.thinking = thinking
            self.wave = wave
            self.round = round
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.soft(.id, UUID())
            title = c.soft(.title, "Agent")
            instruction = c.soft(.instruction, "")
            tools = c.soft(.tools, [])
            thinking = c.soft(.thinking, false)
            wave = c.soft(.wave, 1)
            round = c.soft(.round, 1)
            runID = try? c.decodeIfPresent(UUID.self, forKey: .runID)
            agentNumber = try? c.decodeIfPresent(Int.self, forKey: .agentNumber)
        }

        var definition: AgentStepDefinition {
            var step = AgentStepDefinition(kind: .agent, title: title)
            // The same id as the orchestrator's step for this agent, so its result finds its place.
            step.id = id
            step.onError = .go
            step.instruction = instruction
            step.tools = tools
            step.thinking = thinking
            return step
        }
    }

    /// The verdict on one criterion after a round.
    struct Verdict: Codable, Hashable, Sendable {
        var criterion: String
        var met: Bool
        var reason: String

        private enum CodingKeys: String, CodingKey { case criterion = "kriterium", met = "erfuellt", reason = "begruendung" }
    }

    struct Check: Codable, Hashable, Sendable {
        var round: Int
        var verdicts: [Verdict]
        var summary: String
        var time = Date()

        var allMet: Bool { !verdicts.isEmpty && verdicts.allSatisfy(\.met) }

        private enum CodingKeys: String, CodingKey { case round = "runde", verdicts = "urteile", summary = "zusammenfassung", time = "zeit" }
    }

    var phase: Phase = .thinking
    var round = 1
    var maxRounds: Int
    /// How it means to reach the goal, in its words (short).
    var thinking: String?
    /// The criteria it checks against in this run.
    var criteria: [String]
    /// Criteria it proposed and the person has not answered yet.
    var proposal: [String]?
    var assignments: [Assignment] = []
    var checks: [Check] = []

    init(criteria: [String], maxRounds: Int) {
        self.criteria = criteria
        self.maxRounds = maxRounds
    }

    private enum CodingKeys: String, CodingKey {
        case phase = "phase", round = "runde", maxRounds = "hoechstens", thinking = "ueberlegung", criteria = "kriterien"
        case proposal = "vorschlag", assignments = "agenten", checks = "pruefungen"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phase = c.soft(.phase, .thinking)
        round = c.soft(.round, 1)
        maxRounds = c.soft(.maxRounds, AgentTask.defaultRounds)
        thinking = try? c.decodeIfPresent(String.self, forKey: .thinking)
        criteria = c.soft(.criteria, [])
        proposal = try? c.decodeIfPresent([String].self, forKey: .proposal)
        assignments = c.soft(.assignments, [])
        checks = c.soft(.checks, [])
    }

    var lastCheck: Check? { checks.last }
    /// The criteria that held in the last check.
    func isMet(_ criterion: String) -> Bool? {
        lastCheck?.verdicts.first { $0.criterion == criterion }?.met
    }
}
