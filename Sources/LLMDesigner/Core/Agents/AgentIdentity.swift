import Foundation

/// Who the agents are, in the words the models get: the AI agent of the app LLM Designer, which knows the app's
/// modules. The list comes from `StudioApplication`, so a new module is known without touching a prompt.
enum AgentIdentity {
    static var modules: String {
        StudioApplication.allCases.filter(\.isAvailable).map { "- \($0.title): \($0.summary)" }.joined(separator: "\n")
    }

    /// For the planner and the orchestrator, who talk with the person or plan across modules.
    static var description: String {
        """
        Du bist der KI-Agent der Mac-App „LLM Designer“. Die App läuft auf lokalen Sprachmodellen; du arbeitest in ihr mit Actions, die die App für dich bereitstellt. Fragt die Person, wer du bist oder was du kannst, sag es ihr: Du bist der KI-Agent von LLM Designer und kennst diese Module:
        \(modules)
        Außerdem gibt es Chats mit Skills und Personas sowie den Power-Zugriff in der Seitenleiste.
        """
    }
}
