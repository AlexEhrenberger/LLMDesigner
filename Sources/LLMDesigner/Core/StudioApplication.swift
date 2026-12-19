import Foundation

/// Applications next to the chat where the model helps with a piece of work. Only the menu exists so far;
/// Writer Studio comes first.
enum StudioApplication: String, CaseIterable, Identifiable {
    case writer, citation, presenter, stories, notes, projects, podcast, data, research, learning, bakery, finance, calendar, contacts, email, git, agents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .writer: "Writer Studio"
        case .citation: "Citation Studio"
        case .presenter: "Presenter Studio"
        case .stories: "Stories Studio"
        case .notes: "Notes"
        case .projects: "Projekte"
        case .podcast: "PodcastStudio"
        case .data: "Data Studio"
        case .research: "Rechercherista"
        case .learning: "Learning Studio"
        case .bakery: "CodeBakery"
        case .finance: "FinanceStudio"
        case .calendar: "Kalender"
        case .contacts: "Adressbuch"
        case .email: "E-Mail"
        case .git: "Git Studio"
        case .agents: "AgentSteps"
        }
    }

    var symbol: String {
        switch self {
        case .writer: "doc.richtext"
        case .citation: "quote.bubble"
        case .presenter: "play.rectangle"
        case .stories: "books.vertical"
        case .notes: "note.text"
        case .projects: Project.sidebarSymbol
        case .podcast: "waveform.and.mic"
        case .data: "tablecells"
        case .research: "binoculars"
        case .learning: "leaf"
        case .bakery: "shippingbox"
        case .finance: "eurosign.circle"
        case .calendar: CalendarBook.defaultSymbol
        case .contacts: AddressBook.defaultSymbol
        case .email: "envelope"
        case .git: "arrow.triangle.branch"
        case .agents: AgentTask.symbol
        }
    }

    /// What the entry in the "Neu" menu does: Writer and Presenter start a new document, the others open.
    var menuTitle: String {
        switch self {
        case .writer: "Writer Studio – neues Dokument"
        case .presenter: "Presenter Studio – neue Präsentation"
        case .notes: "Note – neue ToDo-Liste"
        case .projects: "Projekt – neue Projektseite"
        case .podcast: "PodcastStudio – neuer Podcast"
        case .data: "Data Studio – Datenblöcke und Vorlagen"
        case .research: "Rechercherista – neue Recherche"
        case .learning: "Learning Studio – Lernbäume und Karteikarten"
        case .bakery: "CodeBakery – neues Web-Projekt"
        case .finance: "FinanceStudio – Kontostand, Buchungen und Planung"
        case .calendar: "Kalender – Termine und Geburtstage"
        case .contacts: "Adressbuch – Kontakte mit Telefon, E-Mail und Anschrift"
        case .email: "E-Mail – Postfach für Gmail, Apple Mail und Exchange"
        case .git: "Git Studio – Versionen und Branches"
        case .agents: "AgentSteps – Agenten, Aufgaben und Zeitpläne"
        default: title
        }
    }

    /// Every application is built; the menus keep the check for the next one that is announced before it exists.
    var isAvailable: Bool { true }

    var summary: String {
        switch self {
        case .writer: "Texte schreiben und überarbeiten"
        case .citation: "Quellen und Zitate sammeln"
        case .presenter: "Präsentationen entwerfen"
        case .stories: "Romane strukturieren und entwerfen"
        case .notes: "ToDos abhaken und Fortschritt sehen"
        case .projects: "Vorhaben planen, verknüpfen und verfolgen"
        case .podcast: "Gespräche recherchieren, schreiben und vertonen"
        case .data: "Datenblöcke für Platzhalter, Vorlagen und Masterfolien"
        case .research: "Gründlich recherchieren, Schritt für Schritt bis zum Bericht"
        case .learning: "Disziplinen, Kurse, Karteikarten und Lernfortschritt"
        case .bakery: "Web-Projekte aus HTML, CSS und JavaScript mit der KI bauen"
        case .finance: "Kontostand, Einnahmen und Ausgaben, Fixkosten und Sparziele"
        case .calendar: "Termine in Monat, Woche und Liste, mit Wiederholungen und Geburtstagen"
        case .contacts: "Kontakte mit Telefon, E-Mail, Anschrift und Geburtstag"
        case .email: "Mails aus Gmail, Apple Mail und Exchange lesen und beantworten"
        case .git: "Commits, Branches und der Baum der Versionen"
        case .agents: "Agentische Aufgaben planen, takten und beobachten"
        }
    }
}
