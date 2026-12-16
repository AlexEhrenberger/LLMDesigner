import Foundation

/// The lower half of the agents' terminal: the person types an order ("Schreib mir einen Aufsatz über zwei Seiten und
/// mach daraus eine Präsentation"), the planner turns it into steps, and an agent starts at once. Not a chat: what
/// comes back is what the agents do. "Halt an", "weiter" and "brich ab" steer the agents; "orchestrator: …" or the
/// switch hands a goal to an orchestrator. Shared by the start page and the power access; nothing of it is stored.
@MainActor
@Observable
final class AgentConsole {
    enum Mode: String, CaseIterable {
        /// The order becomes a task with steps and starts.
        case agent
        /// The order is a goal; an orchestrator plans agents for it and checks the result against criteria.
        case orchestrator

        var prompt: String {
            switch self {
            case .agent: "agent"
            case .orchestrator: "orchestrator"
            }
        }
    }

    struct Entry: Identifiable, Hashable {
        enum Kind: Hashable {
            /// What the person typed.
            case order
            /// What the planner says back, in one sentence.
            case reply
            /// A step of the plan, indented.
            case plan
            /// An agent started, waits or was saved for later.
            case started
            case info
            case error
        }

        let id = UUID()
        var kind: Kind
        var text: String
        var time = Date()
        /// Where a click on the line leads.
        var target: AgentSelection?
    }

    var entries: [Entry] = []
    var input = ""
    var mode: Mode = .agent
    var isWorking = false
    /// "brich ab" asked; "ja" (or the button) cancels this run.
    var cancelOffer: UUID?
    /// An orchestrator proposed criteria; "ja" takes them all, "nein" none.
    var criteriaOffer: UUID?
    @ObservationIgnored var task: Task<Void, Never>?
    /// Every line of the terminal goes there too: the terminal keeps only its last lines, and only while the library is open.
    @ObservationIgnored var activityLog: ActivityLog?

    static let keptEntries = 200

    func add(_ kind: Entry.Kind, _ text: String, target: AgentSelection? = nil) {
        let tag: String = switch kind {
        case .order: "auftrag"
        case .reply: "antwort"
        case .plan: "plan"
        case .started: "start"
        case .info: "info"
        case .error: "fehler"
        }
        activityLog?.write(kind == .error ? .error : .info, "terminal", "\(tag): \(text)")
        entries.append(Entry(kind: kind, text: text, target: target))
        if entries.count > Self.keptEntries { entries.removeFirst(entries.count - Self.keptEntries) }
    }

    func clear() {
        task?.cancel()
        entries = []
        isWorking = false
        cancelOffer = nil
    }

    /// The person's earlier orders and the answers to them, for the planner's context: it sees what "daraus" refers to.
    var history: [(person: Bool, text: String)] {
        entries.compactMap { entry in
            switch entry.kind {
            case .order: (true, entry.text)
            case .reply: (false, entry.text)
            default: nil
            }
        }
    }

    /// An order that names the orchestrator ("orchestrator: …", "/orchestrator …") goes to one, whatever the switch says.
    static func orchestratorGoal(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["/orchestrator", "orchestrator:", "orchestrator "] where trimmed.lowercased().hasPrefix(prefix) {
            let goal = trimmed.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: ": ").union(.whitespacesAndNewlines))
            return goal.isEmpty ? nil : goal
        }
        return nil
    }

    /// "ja", "ja, abbrechen", "j": the answer to "brich ab".
    static func confirms(_ text: String) -> Bool {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["ja", "j", "ja, abbrechen", "ja abbrechen", "abbrechen", "yes"].contains(word)
    }
}
