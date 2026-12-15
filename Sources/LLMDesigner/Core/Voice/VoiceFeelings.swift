import AVFoundation
import Foundation
import NaturalLanguage

/// How the voice chat's avatar reacts to what the person says or to how the agents fare. Shown for a few seconds,
/// then the avatar goes back to listening, thinking or speaking.
enum VoiceEmotion: String, CaseIterable, Sendable {
    case happy, excited, sad, surprised, curious, love, greeting, sorry, proud

    /// How long the face stays.
    var duration: TimeInterval {
        switch self {
        case .proud, .greeting, .love: 4
        default: 3
        }
    }

    var label: String {
        switch self {
        case .happy: "freut sich"
        case .excited: "ist begeistert"
        case .sad: "ist traurig"
        case .surprised: "staunt"
        case .curious: "ist neugierig"
        case .love: "ist gerührt"
        case .greeting: "winkt"
        case .sorry: "ist zerknirscht"
        case .proud: "ist stolz"
        }
    }

    /// Feelings about the person rather than an order: the planner's answer is enough, no "Alles klar" before it.
    var isSocial: Bool {
        switch self {
        case .happy, .love, .greeting, .sad, .sorry: true
        default: false
        }
    }
}

/// The emotion a message of the person calls for. Rules on words first (they are reliable and testable), then the
/// on-device sentiment of `NaturalLanguage` for what no rule knows. Nil: no particular feeling.
enum VoiceFeeling {
    private static let love = ["ich liebe dich", "lieb dich", "hab dich gern", "du bist süß", "du bist toll", "❤", "<3", "😍", "🥰"]
    private static let anger = ["mist", "verdammt", "nervt", "nervig", "blöd", "doof", "scheiß", "scheiss", "mies", "falsch", "funktioniert nicht",
                                "geht nicht", "klappt nicht", "kaputt", "ärgerlich", "ärgert", "unfähig", "😠", "😡", "🤬"]
    private static let sad = ["traurig", "schade", "leider", "müde", "einsam", "krank", "nicht gut", "nicht so gut", "schlecht", "deprimiert",
                              "😢", "😭", "☹", "🙁"]
    private static let excited = ["wow", "juhu", "yeah", "hurra", "endlich", "geil", "mega", "wahnsinn", "hammer", "🎉", "🤩", "🚀"]
    private static let surprised = ["echt?", "wirklich?", "krass", "unglaublich", "was?!", "ach was", "oha", "huch", "😮", "😲", "🤯"]
    private static let happy = ["danke", "dankeschön", "super", "toll", "klasse", "prima", "perfekt", "genial", "cool", "spitze", "großartig",
                                "gut gemacht", "wunderbar", "schön", "freu", "lieben dank", "😀", "😊", "🙂", "👍", "😄"]
    private static let greetings = ["hallo", "hi", "hey", "servus", "moin", "guten morgen", "guten tag", "guten abend", "grüß dich", "grüezi", "na du"]
    private static let questionWords = ["was", "wie", "wo", "wer", "warum", "wieso", "weshalb", "wann", "welche", "welcher", "welches", "kannst", "könntest"]

    static func classify(_ text: String) -> VoiceEmotion? {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return nil }
        let words = lower.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        func has(_ keys: [String]) -> Bool {
            keys.contains { key in
                // A single word must stand alone ("hi" is not in "hilf"); phrases, signs and emoji are looked for as they are.
                key.allSatisfy(\.isLetter) ? words.contains(key) || (key.count >= 5 && words.contains { $0.hasPrefix(key) }) : lower.contains(key)
            }
        }
        if has(love) { return .love }
        if has(anger) { return .sorry }
        if has(sad) { return .sad }
        if has(excited) || lower.contains("!!") { return .excited }
        if has(surprised) { return .surprised }
        if has(happy) { return .happy }
        if let first = words.first, greetings.contains(where: { $0 == first || lower.hasPrefix($0 + " ") || lower.hasPrefix($0 + ",") }) {
            return .greeting
        }
        if lower.hasSuffix("?") || words.first.map(questionWords.contains) == true { return .curious }
        return sentiment(of: text)
    }

    private static func sentiment(of text: String) -> VoiceEmotion? {
        let tagger = NLTagger(tagSchemes: [.sentimentScore])
        tagger.string = text
        let (tag, _) = tagger.tag(at: text.startIndex, unit: .paragraph, scheme: .sentimentScore)
        guard let score = tag.flatMap({ Double($0.rawValue) }) else { return nil }
        if score >= 0.5 { return .happy }
        if score <= -0.5 { return .sad }
        return nil
    }
}

/// What the avatar does while an agent works: it writes in Writer Studio, builds slides, searches, calculates,
/// organises or simply tinkers. Read from the agents' log, never from what a model wrote.
enum VoiceActivity: String, CaseIterable, Sendable {
    case writing, presenting, searching, calculating, organizing, working

    var label: String {
        switch self {
        case .writing: "schreibt"
        case .presenting: "baut Folien"
        case .searching: "sucht"
        case .calculating: "rechnet"
        case .organizing: "ordnet"
        case .working: "werkelt"
        }
    }

    /// From an action id ("writer.create") or a web tool ("web_search").
    static func of(action id: String) -> VoiceActivity {
        let module = id.split(separator: ".").first.map(String.init) ?? id
        switch module {
        case "writer", "notes", "citation", "stories", "learning": return .writing
        case "presenter", "podcast": return .presenting
        case "research", WebTools.searchName, WebTools.openPageName: return .searching
        case "finance", "data": return .calculating
        case "calendar", "contacts", "projects", "folder": return .organizing
        default: return id.hasPrefix("wikipedia") ? .searching : .working
        }
    }

    /// From a log line: a tool line names its action first; a step line only has its title to go by.
    static func of(_ line: AgentLogLine) -> VoiceActivity? {
        switch line.kind {
        case .tool:
            let first = line.text.split(separator: " ").first.map(String.init) ?? ""
            return of(action: first)
        case .step:
            return guess(line.text)
        default:
            return nil
        }
    }

    static func guess(_ title: String) -> VoiceActivity {
        let lower = title.lowercased()
        if ["präsentation", "folie", "vortrag"].contains(where: lower.contains) { return .presenting }
        if ["recherch", "such", "web", "quelle", "finde"].contains(where: lower.contains) { return .searching }
        if ["rechne", "budget", "tabelle", "zahlen", "finanz", "konto"].contains(where: lower.contains) { return .calculating }
        if ["termin", "kalender", "kontakt", "projekt", "aufgabe", "todo"].contains(where: lower.contains) { return .organizing }
        if ["schreib", "dokument", "text", "aufsatz", "artikel", "notiz", "brief", "kapitel"].contains(where: lower.contains) { return .writing }
        return .working
    }
}

/// Bow or cap: the avatar dresses after the voice that speaks.
enum VoiceGender: Sendable {
    case female, male, unknown

    /// The gender of a voice: a Qwen voice by the service's list, a macOS voice by the voice the reader picks.
    @MainActor
    static func of(_ choice: VoiceChoice, voices: [QwenTTSClient.Voice] = QwenTTSClient.fallbackVoices, language: String = "de") -> VoiceGender {
        if choice.engine.qwenModel != nil {
            let known = voices + QwenTTSClient.fallbackVoices
            guard let voice = known.first(where: { $0.id == choice.qwenVoice }) else { return .unknown }
            return voice.gender == "female" ? .female : (voice.gender == "male" ? .male : .unknown)
        }
        switch SpeechReader.bestVoice(forLanguage: language)?.gender {
        case .female: return .female
        case .male: return .male
        default: return .unknown
        }
    }
}

/// Turns the agents' log into what the avatar says: the steps, the end, a failure and a question. Tool calls are
/// only shown and animated, not spoken: there would be too many.
enum VoiceNarration {
    enum Event: Equatable {
        case step(number: Int, total: Int, title: String)
        case other(String)
        case finished(String)
        case failed(String)
        case question(String)
    }

    // "Schritt 1/3: Titel (Agent)" – the kind in brackets is for the log, not for the ear.
    nonisolated(unsafe) private static let stepPattern = try! Regex<(Substring, Substring, Substring, Substring)>(#"^Schritt (\d+)/(\d+): (.+?)(?: \([^()]*\))?$"#)
    nonisolated(unsafe) private static let agentDonePattern = try! Regex<(Substring, Substring)>(#"^(Agent \d+) fertig"#)
    nonisolated(unsafe) private static let failPattern = try! Regex<(Substring, Substring)>(#"^Schritt \d+ nicht erledigt: (.+)$"#)

    static func event(for line: AgentLogLine) -> Event? {
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch line.kind {
        case .step:
            if let match = text.firstMatch(of: stepPattern), let number = Int(match.1), let total = Int(match.2) {
                return .step(number: number, total: total, title: String(match.3))
            }
            return .other(text)
        case .done:
            // "Schritt 2 erledigt: <long summary>" is shown, not spoken; the end of a run and an agent's end are.
            if text.hasPrefix("Schritt ") { return nil }
            if text.hasPrefix("Fertig: ") { return .finished(String(text.dropFirst("Fertig: ".count))) }
            // "Orchestrator fertig nach 2 Runden: …": how it went is in the first half.
            if text.hasPrefix("Orchestrator fertig") { return .finished(text.components(separatedBy: ":").first ?? text) }
            // "Agent 2 fertig: <summary>" in the orchestrator's log.
            if let match = text.firstMatch(of: agentDonePattern) { return .other("\(match.1) ist fertig.") }
            return nil
        case .error:
            if let match = text.firstMatch(of: failPattern) { return .failed(AgentWords.excerpt(String(match.1), limit: 140)) }
            return nil
        case .question:
            if text.hasPrefix("Wartet auf dich: ") {
                let what = text.dropFirst("Wartet auf dich: ".count).components(separatedBy: ". Grund:").first ?? ""
                return .question(AgentWords.excerpt(what, limit: 120))
            }
            if text.hasPrefix("Schlägt ") { return .question(text) }
            return nil
        default:
            return nil
        }
    }
}
