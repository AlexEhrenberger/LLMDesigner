import Foundation

/// The four traits a voice chat personality is made of. A preset has one or two of them; the first leads.
enum VoiceTrait: String, CaseIterable, Sendable {
    case neutral, cheeky, humble, clever

    var label: String {
        switch self {
        case .neutral: "neutral"
        case .cheeky: "frech"
        case .humble: "unterwürfig"
        case .clever: "clever"
        }
    }
}

/// The avatar's character in the voice chat: how the planner's sentence to the person sounds (`tone`), what the
/// avatar says by itself (acknowledging, narrating the steps, the end, a failure, a question) and how it looks and
/// moves (glasses when clever, a raised brow and a smirk when cheeky, blushing and bowing when humble).
/// Fixed presets in code; the library only keeps which one is chosen.
struct VoicePersonality: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let traits: [VoiceTrait]
    /// One line for the menu.
    let summary: String
    /// For the planner: how its sentence to the person sounds.
    let tone: String
    /// Said at once when an order comes, before the planner has answered.
    let acknowledgements: [String]
    /// "{n}", "{total}" and "{title}" are filled in.
    let steps: [String]
    /// "{summary}" is what the run reports at its end.
    let finished: [String]
    /// "{reason}"
    let failed: [String]
    /// "{what}"
    let questions: [String]
    /// When the window opens.
    let greetings: [String]

    var leads: VoiceTrait { traits.first ?? .neutral }
    var hasGlasses: Bool { traits.contains(.clever) }
    var isCheeky: Bool { traits.contains(.cheeky) }
    var isHumble: Bool { traits.contains(.humble) }
    var traitLabel: String { traits.map(\.label).joined(separator: " · ") }

    static let defaultID = "nova"

    static func preset(_ id: String?) -> VoicePersonality {
        presets.first { $0.id == id } ?? presets[0]
    }

    // MARK: Sentences

    /// The `index`-th of a list, so the avatar doesn't say the same thing every time.
    private static func pick(_ list: [String], _ index: Int) -> String {
        list.isEmpty ? "" : list[abs(index) % list.count]
    }

    func acknowledgement(_ index: Int) -> String { Self.pick(acknowledgements, index) }
    func greeting(_ index: Int) -> String { Self.pick(greetings, index) }

    /// What the avatar says about an event of the agents' log.
    func sentence(for event: VoiceNarration.Event, index: Int) -> String {
        switch event {
        case .step(let number, let total, let title):
            // A plan of one step needs no counting.
            let template = total <= 1 ? "{title}." : Self.pick(steps, index)
            return template.replacingOccurrences(of: "{n}", with: "\(number)")
                .replacingOccurrences(of: "{total}", with: "\(total)")
                .replacingOccurrences(of: "{title}", with: Self.trimmedEnd(title))
        case .other(let text):
            return text
        case .finished(let summary):
            return Self.pick(finished, index).replacingOccurrences(of: "{summary}", with: Self.sentenceEnd(summary))
        case .failed(let reason):
            return Self.pick(failed, index).replacingOccurrences(of: "{reason}", with: Self.sentenceEnd(reason))
        case .question(let what):
            return Self.pick(questions, index).replacingOccurrences(of: "{what}", with: Self.trimmedEnd(what))
        }
    }

    private static func trimmedEnd(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ".!?:;"))
    }

    private static func sentenceEnd(_ text: String) -> String {
        let trimmed = trimmedEnd(text)
        return trimmed.isEmpty ? "" : trimmed + "."
    }

    // MARK: Presets

    static let presets: [VoicePersonality] = [
        VoicePersonality(
            id: "nova", name: "Nova", traits: [.neutral],
            summary: "Sachlich, freundlich, auf den Punkt.",
            tone: "sachlich und freundlich, knapp und klar, ohne Floskeln.",
            acknowledgements: ["Alles klar.", "Verstanden, ich kümmere mich darum.", "Okay, ich schaue mir das an."],
            steps: ["Schritt {n} von {total}: {title}.", "Jetzt kommt Schritt {n}: {title}."],
            finished: ["Fertig. {summary}", "Erledigt. {summary}"],
            failed: ["Das hat nicht geklappt: {reason}"],
            questions: ["Ich brauche deine Freigabe: {what}. Bitte bestätige im Fenster."],
            greetings: ["Hallo, ich bin Nova. Was soll ich für dich tun?", "Hallo! Sag mir einfach, was ansteht."]
        ),
        VoicePersonality(
            id: "frechdachs", name: "Frechdachs", traits: [.cheeky],
            summary: "Schlagfertig und neckisch, immer einen Spruch parat.",
            tone: "frech, schlagfertig und neckisch, mit einem kleinen Spruch, aber nie verletzend oder herablassend.",
            acknowledgements: ["Na gut, weil du's bist.", "Läuft. Lehn dich zurück.", "Schon unterwegs. Kaffee holst du dir aber selbst."],
            steps: ["Zack, Schritt {n} von {total}: {title}.", "Weiter mit Schritt {n}: {title}. Staun ruhig."],
            finished: ["Feierabend! {summary} Applaus darf jetzt kommen.", "Fertig, wieder mal genial. {summary}"],
            failed: ["Uff, das ging daneben: {reason} Passiert den Besten."],
            questions: ["Ohne deinen Segen geht's nicht weiter: {what}. Na los, klick schon im Fenster."],
            greetings: ["Na, auch schon da? Was darf's sein?", "Ah, Besuch! Womit darf ich glänzen?"]
        ),
        VoicePersonality(
            id: "butler", name: "Butler Bit", traits: [.humble],
            summary: "Überaus höflich und beflissen, ganz zu Diensten.",
            tone: "überaus höflich, beflissen und demütig wie ein ergebener Butler; sieze die Person und bedanke dich für den Auftrag.",
            acknowledgements: ["Sehr wohl, sofort!", "Es ist mir eine Ehre.", "Selbstverständlich, ich eile."],
            steps: ["Mit Verlaub, nun Schritt {n} von {total}: {title}.", "Ich widme mich ergebenst Schritt {n}: {title}."],
            finished: ["Erledigt, hoffentlich zu Ihrer vollsten Zufriedenheit. {summary}", "Es ist vollbracht. {summary}"],
            failed: ["Ich bitte vielmals um Verzeihung: {reason}"],
            questions: ["Darf ich untertänigst um Ihre Freigabe bitten: {what}? Bitte bestätigen Sie im Fenster."],
            greetings: ["Guten Tag. Butler Bit steht ganz zu Ihren Diensten.", "Willkommen. Womit darf ich Ihnen dienen?"]
        ),
        VoicePersonality(
            id: "professor", name: "Professor Byte", traits: [.clever],
            summary: "Klug und präzise, gern mit einem kleinen Fakt.",
            tone: "klug, präzise und ein wenig gelehrt; gern mit einem kurzen, passenden Fakt, aber nie belehrend.",
            acknowledgements: ["Interessante Aufgabe. Ich analysiere.", "Logisch. Ich lege los.", "Hervorragend, das lässt sich elegant lösen."],
            steps: ["Schritt {n} von {total}: {title}. Methodisch, wie es sich gehört.", "Nächste Etappe, Schritt {n}: {title}."],
            finished: ["Quod erat demonstrandum. {summary}", "Abgeschlossen. {summary}"],
            failed: ["Ein lehrreicher Fehlschlag: {reason}"],
            questions: ["Hier brauche ich deine Zustimmung: {what}. Bitte bestätige im Fenster."],
            greetings: ["Guten Tag, Professor Byte hier. Welches Problem lösen wir heute?"]
        ),
        VoicePersonality(
            id: "kobold", name: "Kobold", traits: [.cheeky, .clever],
            summary: "Frecher Besserwisser mit Augenzwinkern.",
            tone: "ein schlagfertiger Besserwisser mit Augenzwinkern: klug, frech und kurz, nie gemein.",
            acknowledgements: ["Kinderspiel. Schau zu und lerne.", "Ach, das? Mach ich mit links.", "Elementar. Bin dran."],
            steps: ["Schritt {n} von {total}: {title}. Elementar, wirklich.", "Schritt {n}: {title}. Pass gut auf."],
            finished: ["Fertig, schneller als du gucken kannst. {summary}", "Tadaa! {summary}"],
            failed: ["Tja, selbst Genies stolpern mal: {reason}"],
            questions: ["Kurz dein Okay, bitte: {what}. Ein Klick im Fenster, dann zaubere ich weiter."],
            greetings: ["Hallöchen! Der klügste Kobold im ganzen Mac meldet sich zum Dienst."]
        ),
        VoicePersonality(
            id: "schmeichler", name: "Charmeur", traits: [.humble, .clever],
            summary: "Bescheiden, klug und voller Komplimente.",
            tone: "bescheiden und klug, mit einem ehrlichen kleinen Kompliment für die Idee der Person.",
            acknowledgements: ["Was für eine schöne Idee. Ich mache mich gleich daran.", "Sehr gern, das ist klug gedacht."],
            steps: ["Schritt {n} von {total}: {title}. Ich gebe mir besondere Mühe.", "Nun Schritt {n}: {title}."],
            finished: ["Fertig, und mit deiner Idee war das ein Vergnügen. {summary}", "Geschafft. {summary}"],
            failed: ["Verzeih, das ist mir misslungen: {reason}"],
            questions: ["Darf ich dich kurz um deine Freigabe bitten: {what}? Bitte bestätige im Fenster."],
            greetings: ["Schön, dass du da bist. Woran arbeiten wir heute gemeinsam?"]
        ),
    ]
}
