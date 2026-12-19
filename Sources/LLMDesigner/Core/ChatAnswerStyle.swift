import Foundation

/// How a chat's answers look: length, structure and language ("Grundparameter" in the composer). It stands above what
/// the general prompt, a persona or a skill says about the same things; what is off stays as the model likes.
struct ChatAnswerStyle: Codable, Hashable, Sendable {
    enum Length: String, Codable, CaseIterable, Sendable {
        case off, short, concise, long
    }

    enum Structure: String, Codable, CaseIterable, Sendable {
        case off, text, headings, bullets, tables
    }

    enum Language: String, Codable, CaseIterable, Sendable {
        case off, english
    }

    var length = Length.off
    var structure = Structure.off
    var language = Language.off

    var isOff: Bool { self == ChatAnswerStyle() }
    /// How it is stored: nothing at all when everything is off.
    var orNil: ChatAnswerStyle? { isOff ? nil : self }

    private static let frame = """
    Vorgaben der Person für deine Antwort. Sie gehen allem anderen vor, auch dem, was deine Rolle oder andere Anweisungen \
    über Länge, Form und Sprache sagen, und auch dann, wenn frühere Antworten anders aussehen:
    """

    /// What goes to the model with every question. With the question and not into the system prompt: it weighs more
    /// there with small models, and changing it doesn't throw away the model's prefix cache (`ChatPayloadBuilder`).
    /// `isSpoken`: the answer is read aloud; then it is plain sentences anyway and only length and language count.
    func note(isSpoken: Bool = false) -> String? {
        let rules = [length.rule, isSpoken ? nil : structure.rule, language.rule].compactMap { $0 }
        guard !rules.isEmpty else { return nil }
        return Self.frame + "\n" + rules.map { "- " + $0 }.joined(separator: "\n")
    }

    /// The choices in a few words, for the tooltip.
    var summary: String {
        [length == .off ? nil : length.title, structure == .off ? nil : structure.title, language == .off ? nil : language.title]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

extension ChatAnswerStyle.Length {
    /// Under the slider.
    var label: String {
        switch self {
        case .off: "aus"
        case .short: "kurz"
        case .concise: "knapp"
        case .long: "ausführlich"
        }
    }

    var title: String {
        switch self {
        case .off: "Aus"
        case .short: "Kurz und prägnant"
        case .concise: "Knapp und ausführlich"
        case .long: "Ausführlich"
        }
    }

    var detail: String {
        switch self {
        case .off: "wie das Modell es vorgibt"
        case .short: "1–2 Absätze"
        case .concise: "maximal 3 Absätze"
        case .long: "mindestens 3 Absätze oder mehr"
        }
    }

    var rule: String? {
        switch self {
        case .off: nil
        case .short: "Länge: kurz und prägnant. Die ganze Antwort hat 1 bis 2 Absätze, Begrüßung und Schluss mitgezählt."
        case .concise: "Länge: knapp, aber inhaltlich vollständig. Die ganze Antwort hat höchstens 3 Absätze, Begrüßung und Schluss mitgezählt."
        case .long: "Länge: ausführlich. Die Antwort hat mindestens 3 Absätze, gern mehr, mit Einzelheiten und Beispielen."
        }
    }
}

extension ChatAnswerStyle.Structure {
    var label: String {
        switch self {
        case .off: "aus"
        case .text: "nur Text"
        case .headings: "Überschriften"
        case .bullets: "Stichpunkte"
        case .tables: "Tabellen"
        }
    }

    var title: String {
        switch self {
        case .off: "Aus"
        case .text: "Nur Text"
        case .headings: "Text und Zwischenüberschriften"
        case .bullets: "Text und Stichpunkte"
        case .tables: "Text, Stichpunkte und Tabellen"
        }
    }

    var detail: String {
        switch self {
        case .off: "wie das Modell es vorgibt"
        case .text: "keine Tabellen, Stichpunkte oder Zwischenüberschriften"
        case .headings: "keine Tabellen oder Stichpunkte"
        case .bullets: "keine Tabellen oder Zwischenüberschriften"
        case .tables: "keine Zwischenüberschriften"
        }
    }

    var rule: String? {
        switch self {
        case .off: nil
        case .text: "Struktur: nur Fließtext in Absätzen. Keine Überschriften, keine Stichpunkte oder nummerierten Listen, keine Tabellen."
        case .headings: "Struktur: Fließtext, gegliedert mit Zwischenüberschriften (Markdown ##). Keine Stichpunkte oder nummerierten Listen, keine Tabellen."
        case .bullets: "Struktur: Fließtext und Stichpunkte. Keine Zwischenüberschriften, keine Tabellen."
        case .tables: "Struktur: Fließtext, Stichpunkte und eine Tabelle, wo es etwas zu vergleichen gibt. Keine Zwischenüberschriften."
        }
    }
}

extension ChatAnswerStyle.Language {
    var label: String {
        switch self {
        case .off: "aus"
        case .english: "Englisch"
        }
    }

    var title: String { self == .off ? "Aus" : "Englisch" }

    var detail: String {
        switch self {
        case .off: "wie das Modell es vorgibt"
        case .english: "Antworten immer auf Englisch, auch wenn du auf Deutsch schreibst"
        }
    }

    var rule: String? {
        switch self {
        case .off: nil
        case .english: "Sprache: Antworte immer auf Englisch, auch wenn die Nachricht auf Deutsch ist. (Always answer in English, whatever language the message is in.)"
        }
    }
}
