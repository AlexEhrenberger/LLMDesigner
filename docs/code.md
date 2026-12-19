---
title: Code-Führer
mermaid: true
---

# Code-Führer

[← Übersicht](index.md) · [Funktionsweise](funktionen.md) · [Architektur](architektur.md) · [Speicherformate](speicherformate.md)

## Bauen und Testen

Es gibt **kein Xcode-Projekt**. Gebaut wird mit den Xcode Command Line Tools (Swift 6) als Swift Package:

```bash
scripts/build-app.sh release --open   # baut build/LLM Designer.app und startet sie
scripts/build-app.sh debug            # Debug-Variante
scripts/test.sh                       # alle Tests (Swift Testing)
scripts/test.sh --filter PowerTextTests
```

`build-app.sh` erzeugt das App-Icon neu, wenn sich seine Zeichnung (`App/AppIconArt.swift`, den Roboter der Agenten) geändert hat; dieselbe Zeichnung bewegt `App/DockIcon.swift` im Dock, solange Agenten arbeiten. Danach kopiert es `mermaid.min.js`, die Folien-Designs (`Resources/SlideDesigns/*.css`) und die Schrift-Bundles von SwiftMath ins Bundle und signiert ad hoc. `test.sh` ergänzt die Suchpfade für Swift Testing, die bei den Command Line Tools fehlen.

Voraussetzungen zur Laufzeit (optional, je nach Funktion): LM Studio oder Kapitsa, Draw Things, Python mit matplotlib/numpy, Tectonic.

## Ordnerstruktur

```mermaid
flowchart LR
    R["LLMDesigner/"] --> P["Package.swift"]
    R --> S["Sources/LLMDesigner/"]
    R --> T["Tests/LLMDesignerTests/"]
    R --> RE["Resources/<br/>Info.plist, AppIcon, Mermaid, SlideDesigns"]
    R --> V["Vendor/SwiftMath"]
    R --> SC["scripts/<br/>build-app, test, make-icon, slide-designs"]
    R --> D["docs/"]
    S --> A["App/"]
    S --> C["Core/"]
    S --> U["UI/"]
    C --> C1["Citations/ · Code/ · Math/<br/>Presenter/ · Speech/ · Stories/ · Notes/ · Projects/ · Podcast/"]
    U --> U1["Writer/ · Presenter/ · Citations/<br/>Stories/ · Notes/ · Projects/ · Podcast/<br/>Data/ · Research/ · Learning/ · Bakery/ · Power/"]
```

| Ort | Inhalt |
|---|---|
| `App/` | `LLMDesignerApp` (Szene, Menüs, Tastenkürzel), `LibrarySession` (offene Bibliothek), `WindowConfigurator`, `MenuBarMenu` (Symbol in der Menüleiste), `GlobalHotKey` (Kürzel der Suchleiste) |
| `Core/AppModel.swift` + `AppModel+*.swift` | Zentraler Zustand und Abläufe, nach Bereichen getrennt |
| `Core/AppLibrary.swift` | Bibliotheken: Ort, Einstellungen (`Einstellungen.plist`), Liste der zuletzt geöffneten |
| `Core/LibraryVault.swift`, `App/VaultPrompt.swift`, `LibrarySession` (Abschnitt Tresor) | Tresor: AES-256-Disk-Image über `hdiutil`, Schlüssel per PBKDF2 aus dem Passwort, Einbinden/Aushängen, geprüftes Kopieren mit `ditto`; Passwortdialoge; Verschlüsseln, Sicherung, Passwort ändern, unverschlüsselte Kopie |
| `Core/LLMClient.swift` | LM Studio / Kapitsa / CometAPI: Modelle, Streaming, Werkzeuge, JSON-Schema |
| `Core/CometCatalog.swift` | CometAPI-Modelle: IDs aus `/v1/models`, Name, Anbieter, Kontext und Preis aus dem öffentlichen Katalog `/api/models`; nur Chat-Modelle, Standard Qwen 3.5 27B zuerst; 15 Minuten zwischengespeichert |
| `Core/CometAPIToken.swift`, `Core/FinanceFirewall.swift` | CometAPI-Schlüssel in `cometapi.token` (0600, nie in Git); Sperre für FinanceStudio und E-Mail, solange CometAPI die Quelle ist |
| `Core/StreamRound.swift` | liest eine gestreamte Antwort abseits des Main Threads; die Ansicht bekommt höchstens alle 50 ms den neuesten Stand |
| `Core/Documents/` | Dokumente als Chat-Anhang: `DocumentStore` (Import, Ablage), `PDFReader` (Seiten, Texterkennung, Abbildungen), `DocumentPrompt` (Text fürs Modell, Platzhalter, Kürzen) |
| `UI/ChatCodeView.swift`, `UI/DocumentViews.swift` | Code-Block als NSTextView, das nur anhängt; Chips und Blatt für Anhänge |
| `Core/ChatPayloadBuilder.swift` | Anfrage eines Chats: fester System-Prompt, Hinweise der Runde vor der neuesten Nachricht (Präfix-Cache) |
| `Core/Thalamus*.swift` | Gedächtnis der Personas: Eindrücke, Verdichtung, Abruf; `ThalamusSymbols` (Symbol je Thema), Kontext einer Erinnerung |
| `Core/WriterMarkdown.swift`, `WriterSpans`, `WriterBox`, `WriterTableCalc` … | Markdown-Erweiterungen von Writer: Stile, Kästen, Spalten, Formeln in Tabellen |
| `Core/LaTeXExport.swift` | Dokument → LaTeX → PDF (Tectonic) |
| `Core/Presenter/` | `Presentation.swift` (Deck, Folien, freie Elemente, Speicherformat), Designs, Player, Handout, KI-Prompts |
| `Core/Citations/` | Modell, Bibliothek, Import (Crossref, DNB …), Dublettenprüfung, APA-Formatierer |
| `Core/Stories/` | Romanwelten, Elemente, Zeitleisten |
| `Core/Notes/`, `AppModel+Notes.swift` | `NoteModel` (Note, ToDo, Zugehörigkeit, Fortschritt, Baum-Operationen, Aufgabenliste ⇄ ToDos), `NoteLibrary` (Speichern, Entwürfe, Rückgängig); Öffnen, Zuordnen, Besitzernamen |
| `Core/Projects/`, `AppModel+Projects.swift` | `ProjectModel` (Projekt, Verweise, ToDo-Listen, Meilensteine, Spalten, Aufgaben mit Akzeptanzkriterien und Hindernissen, Verlauf, Tage), `ProjectBlock` (Bausteine, Raster, Textstil, Diagramm, Anzeigen), `ProjectEditing` (Fortschritt, Kennzahlen, Layout, Änderungen), `ProjectChartData` (Daten der Diagramme), `ProjectLibrary` (Speichern, Entwürfe, Rückgängig); Öffnen, Verknüpfen, Namen der Verweise |
| `Core/Podcast/`, `AppModel+Podcast.swift` | `PodcastModel` (Podcast, Teilnehmer, Referenz, Zeile, Phase, Längen), `PodcastLibrary` (Ordner je Podcast, Schnipsel, Papierkorb), `PodcastPrompts` (Recherche, Gliederung, Skript, Besetzung; Zeilen „Name: Text“ lesen), `PodcastAudio` (Schnipsel und M4A zusammenfügen), `PodcastPlayer`; Warteschlange und Pipeline Recherche → Skript → Sprachaufnahme |
| `Core/RecordStore.swift` | `RecordStore` (eine JSON-Datei je Eintrag, `{"format":1,"<wurzel>":…}`, als Datei oder Ordner) und `RecordLibrary` (im Speicher, Speichern nach 500 ms, Rückgängig) für die neueren Studios |
| `Core/Data/`, `AppModel+Data.swift` | `DataModel` (Datenblock, Feld, Kürzel, `DataRef`/`DataTokens`/`DataResolver` für `{{…}}`), `DataTemplates` (Strukturen, Rollen, `SlideMaster`, Brief und Lebenslauf); `DataStudio` (Blöcke, Vorlagen, Logo), `DataFields` (Auflöser für die Ansichten), Umbenennen mit Umschreiben, Dokument/Präsentation aus Vorlage |
| `Core/Research/`, `AppModel+Research.swift` | `ResearchModel` (Recherche, Fragenbaum, Quellen, Rückfrage, Bibliothek), `ScholarSearch` (arXiv, OpenAlex); Ablauf Orientierung → Rückfrage → Plan → Teilfragen → Lücken → Bericht, `ResearchPrompts` |
| `Core/Learning/`, `AppModel+Learning.swift`, `AppModel+Study.swift` | `StudyCatalog` (eingebaute Studiengänge: Module, Wahlpflichtbereiche, Prüfungsformen mit Arbeitsschritten, Lektionen; `StudyCatalogIU.swift` aus dem Modulhandbuch erzeugt), `LearningStudy` (Studium der Bibliothek: Beginn, Studienmodell, Module mit Kurs und Monat, Stundenplan; `StudyPlanner` verteilt die Module nach ECTS auf Monate), `LearningModel` (Disziplin, Kurs, Lektion mit Abschnitten und Erstellungsschritten, Karte, Material, Abfrage und Test mit Note, Lesenotizen, Pause, Einstellungen), `LearningScheduler` (FSRS 4.5, SM-2, Lernschritte), `LearningLibrary` (mehrere Learning Studios: `LearningSpace`, `LearningFile` Format 2; Warteschlange je Kurs und Lektion, Tagesgrenzen, Pausen, Statistik, Stand im Kurs, Baumwachstum, `Lesenotizen/`); Material, Lernzettel, Karten und Abfrage mit dem Modell, `LearningCardText`; `CourseOutline` (Gliederung aus Lesezeichen oder Überschriften, Lernziele, `LessonText`: Seitentext säubern und in Stücke teilen), `LessonPrompts` (Zeilenformate für Qwen 9B: Notizen, Zusammenfassung, Karten, Testfragen, Bewertung, Einschätzung) |
| `Core/Finance/`, `AppModel+Finance.swift` | FinanceStudio: `FinanceModel` (Tag ohne Uhrzeit, Beträge in Cent, Buchung, Kategorie, Zuordnung, Planung, Konto mit Saldo-Anker, Monatsdatei), `FinanceGrouping` (Text falten, Gruppenschlüssel, Rhythmus, Kategorien), `FinanceCSV` (CSV der Banken), `FinanceLibrary` (Speichern je Monat, Rückgängig, `FinanceAnalysis`: Saldo je Tag, Filter, Balken, Gruppen, Planungsrechnung), `FinanceStatement` (Kontoauszug mit Core Graphics), `FinanceAccounts` (ein Ordner je Konto, Umzug des alten Kontos, Anlegen, Umbenennen, Papierkorb); Öffnen, Kontowechsel, Import, Einordnen mit dem Modell |
| `Core/Calendar/`, `AppModel+Calendar.swift` | Kalender: `CalendarModel` (Uhrzeit ohne Zeitzone, `CalendarEvent` mit `CalendarRecurrence` und Ausnahmen, `CalendarBook` als `StoredRecord`, `CalendarOccurrence` – ein Termin an einem Tag, Serien aufgelöst –, `CalendarDayLayout` für Spalten bei Überschneidungen), `ICalendar` (`.ics` lesen und schreiben; `ContentLines` mit Faltung, Escapes und Zeichensatz-Erkennung teilt es mit vCard); Kalender anlegen und löschen, Termine, Vorkommen ablösen, freie Zeiten, Import, Öffnen |
| `Core/Contacts/`, `AppModel+Contacts.swift` | Adressbuch: `ContactModel` (`Contact` mit `ContactValue`, `ContactAddress`, `ContactBirthday` mit und ohne Jahr, Suche, Sortierschlüssel, Buchstabe; `AddressBook` als `StoredRecord`), `VCard` (2.1, 3.0, 4.0 lesen, 3.0 schreiben); Adressbücher, Kontakte, Zusammenführen beim Import, kommende Geburtstage, Öffnen |
| `Core/Email/`, `AppModel+Email.swift` | E-Mail-Modul: `EmailModel` (Anbieter mit Servern, Adresse mit Prüfung, Konto, Mail, Entwurf), `MIME` (Kopf, Teile, Kodierungen, Zeichensätze, Datum, HTML → Text ohne Web-Ansicht), `MIMEComposer` (Text-Mail in UTF-8 und quoted-printable, Antwort, Zitat), `MailConnection` (`MailTransport`, TLS und STARTTLS über `URLSessionStreamTask`, Zeilen und Bytes), `IMAPClient` (Anmelden, EXAMINE, UID FETCH mit BODY.PEEK, LIST, APPEND; `EmailFetcher`), `SMTPClient` (EHLO, STARTTLS, AUTH PLAIN/XOAUTH2, DATA), `EmailCredentials` (Schlüsselbund), `EmailOAuth` (Microsoft mit PKCE, Browser-Fenster), `AppleMailBridge` (Programm Apple Mail über AppleScript; Werte gehen als private Datei hinein, nie in den Skripttext), `EmailSendGate` (einzige Tür fürs Senden), `EmailCenter` (Konten, Postfächer, Anmelden, Abholen, Entwürfe, Senden), `EmailStudioModel` (Ordner, Auswahl, `EmailComposer`); in `AppModel+Email` Öffnen, Auswählen, Schreiben und die Kontosuche für die Actions |
| `UI/Email/` | `EmailStudioScreen` (Ordner, Liste, Aufteilung nach Breite, Abholen im Takt), `EmailReaderView` (Kopf, Anhänge sichern mit Quarantäne), `EmailHTMLView` (abgeschottete Web-Ansicht, Textansicht, Links), `EmailComposerView` (Editor, Empfänger-Vorschläge), `EmailSettingsView` (Konten, Anmeldung, Wahl aus Apple Mail) |
| `UI/Email/` | `EmailSettingsView`: Konten in den Einstellungen, Konto anlegen, Anmeldung mit App-Passwort oder bei Microsoft |
| `AppModel+CourseBuild.swift`, `AppModel+LessonTest.swift` | `CourseBuildCenter`: Kurs aus PDF Lektion für Lektion im Hintergrund (lesen → Zusammenfassung → Karten → Inhaltsanalyse → Präsentation mit Moderatorenkarten, fortsetzbar); `LessonTestCenter`: Fragenplan über die Abschnitte, Fragen im Hintergrund, Bewertung nebenher, Note A–F und Einschätzung |
| `Core/Home/`, `AppModel+Home.swift`, `UI/Home/`, `Actions/App/HomeActions.swift` | Startseite: `RecentItems` (Liste „Zuletzt geöffnet“, Ablage in `Einstellungen.plist`), `goHome()`, `homeOpen` (Startseite statt leerer Chatseite), `trackRecentItems()` beobachtet, was die Arbeitsfläche zeigt; `HomeView` (Terminal der Agenten, Kacheln der Applikationen, Liste), `HomeBackdrop` (wandernder violetter Verlauf hinter der Startseite, Farben `Theme.homeGlow…`); `view.home`, `view.recent.*` |
| `Core/AppModel+StudioModel.swift` | Modellaufruf ohne Chat, PDF-Text, JSON aus Modellantworten (`StudioJSON`) |
| `Core/Bakery/`, `AppModel+Bakery.swift` | CodeBakery: `BakeryModel` (Container, Datei, Gespräch, `BakeryPath` prüft Dateinamen), `BakeryLibrary` (echte Dateien im Speicher halten und schreiben, Papierkorb, Stand vor einer KI-Änderung), `BakeryAnswer` (Dateien und Ersetzungen aus der Antwort lesen; `BakeryRules`: keine Pakete, keine ausgelassenen Stellen), `BakeryPrompt` (Projekt als Text im Budget); Runde mit dem Modell, Formatieren, Starten |
| `Core/Math/`, `Core/Code/` | Formelbaum, Plots über Python, Code-Hervorhebung, Flussdiagramme |
| `Core/Code/` im Einzelnen | `CodeLanguage` (Python, SQL, HTML, CSS, JavaScript, Markdown: Zaun, Erkennung, Einzug), `CodeHighlighter` (Python, SQL) und `MarkupScanner` (HTML mit CSS und JavaScript, Markdown) liefern Tokens, `CodeTheme` die Farben; `CodeFormatter` verteilt an `HTMLFormatter`, `CSSFormatter`, `JavaScriptFormatter` (eigener Tokenizer) und `MarkdownFormatter`. Alle prüfen ihr Ergebnis: Ist außer Leerraum (und Tabellenstrichen) etwas anders, kommt der Code unverändert zurück. `CodeFormatter.readable` ist die Fassung für die Anzeige im Chat, mit Zwischenspeicher |
| `Core/Code/CodeRunner.swift`, `UI/CodePreviewWindow.swift` | Play-Knopf: `CodeRunner` (HTML-Datei für den Browser, `.command`-Datei für das Terminal, Rückfrage vor Python), `CodeBrowser` (installierte Browser, Auswahl), Fenster der Markdown-Vorschau. Dateien in `LLMDesigner-Code` im Temp-Ordner (0700), gelöscht nach einem Tag und beim Schließen eines Tresors |
| `Core/ChatLinks.swift`, `UI/ChatLinkViews.swift`, `Actions/Chat/ChatLinkActions.swift` | Verknüpfen: `ChatLink`, welche Actions ein Chat dadurch bekommt (`ChatLinkTools`), die Prüfung `linksCover`; Knopf, Bibliotheks-Browser |
| `Core/ChatAnswerStyle.swift`, `UI/ChatStyleViews.swift` | Grundparameter eines Chats: Länge, Struktur, Sprache und ihr Text für das Modell; Symbol, Slider, Einstellungen „Neue Chats“ |
| `Core/ChatToolSettings.swift`, `UI/ChatToolViews.swift` | Werkzeuge AUTO, SELEKTIV, AUS: was ein Chat darf (`allows`, `level`, `effective`); Menü und Dialog mit den Rechten je Modul |
| `Core/Grounding.swift`, `UI/GroundingViews.swift` | Grounding: Stufen, `GroundingRun` (Suchbegriffe, Wikipedia, Web, Auswahl, Material), `GroundingLookup` (in Tests ersetzbar); Knopf und Slider |
| `UI/ChatBackdrop.swift` | Hintergrundfarbe eines Chats: Verlauf über Core Animation (`ChatBackdropView`), Farbtöne, Palette in der Titelleiste |
| `AppModel+Conversation.swift`, `UI/ConversationView.swift` | Gesprächsmodus im eigenen Fenster (`ConversationWindow`); bleibt bei seinem Chat, egal was das Hauptfenster zeigt |
| `Core/Speech/` | Diktat, Vorlesen, Qwen TTS, Gesprächsmodus |
| `Core/Voice/`, `AppModel+VoiceChat.swift`, `UI/Voice/` | Voice-Chat mit den Agenten: `VoiceChat` (Zustand des Fensters, Zeilen, Gefühl, Tätigkeit), `VoiceFeeling` (Gefühl aus Wörtern, dann `NLTagger`), `VoiceActivity` (Tätigkeit aus Action-IDs des Protokolls), `VoiceNarration` (Protokollzeile → Satz), `VoiceGender` (Schleife oder Cap), `VoicePersonality` (Presets aus neutral/frech/unterwürfig/clever: Ton für den Planer, eigene Sätze, Aussehen); Aufträge über `submitAgentOrder`, Mikrofon und Stimme über `ConversationSession.onTurn`/`say`; `VoiceChatView` (schwarzes Fenster, `VoiceChatButton`), `VoiceAvatar` (Pixel-Roboter mit Mund, Gefühlen, Requisiten) |
| `Core/Agents/AgentIdentity.swift` | Wer die Agenten sind: KI-Agent der App LLM Designer mit allen Modulen aus `StudioApplication`; steht im Prompt von Planer und Orchestrator |
| `Core/PowerText.swift`, `AppModel+Power.swift` | Power-Zugriff: Blöcke, Klartext, Änderungen mit Rückgängig |
| `Core/Git/`, `AppModel+Git.swift` | Git je Bibliothek: `GitClient` (git als Prozess, feste Sicherheitsoptionen, Prüfung der Konfiguration), `GitStatus`, `GitSetup` (Einschalten, `.gitignore`, große Dateien), `LibraryItemResolver` (Pfad → Ding mit Titel), `LibraryWatcher` (FSEvents, Änderungen von außen), `LibraryGit+Operations/+Merge/+Branches`, `GitGraph` (Spuren des Baums) |
| `Core/Agents/`, `AppModel+Agents.swift` | AgentSteps: `AgentTask` (Aufgabe, Schritt, Optionen, Lauf, Protokollzeile), `AgentSchedule` (Zeiten, fällig?), `AgentTools` (Werkzeugkiste für KI-Schritte, `AgentCallParser` für Aufrufe im Text, Platzhalter, Sätze), `AgentCenter` (Aufgaben, Läufe, Warteschlange, Fragen-Eingang, Ruhezustand), `AgentPlanner` (Planungs-Chat mit JSON-Schema), `AgentPower` (wach bleiben, `pmset sleepnow`, Mitteilungen), `AgentConsole` (Auftragszeile des Terminals), `AgentOrchestration` (Kriterien, Verlauf eines Orchestrators); Runner, Git je Lauf, Zurücknehmen; `AppModel+AgentConsole.swift` (Aufträge aus dem Terminal), `AppModel+Orchestrator.swift` (Orchestrator: denken, Kriterien, Agenten in Wellen, prüfen, nachbessern; `OrchestratorPrompts`) |
| `Core/Agents/AIActivity.swift`, `AppModel+AIActivity.swift`, `Actions/Agents/AIActivityActions.swift` | Jede Anfrage an ein Modell als Agent: `AIActivity` (Liste der arbeitenden und zuletzt beendeten `AIJob`s), `AIJobHandle` (Task-lokal, Pause und Stopp für alle Anfragen eines Jobs), `AIRequestTicket` (Mitschrift einer Anfrage, gedrosselt), `AIRequestRunner` (Anfrage ohne Stream: bei Pause abbrechen und neu stellen); `aiTask(_:)` hüllt eine Arbeit ein, `noteAI(_:)` sagt, was sie gerade tut; `agents.activity.*` |
| `Core/Agents/AIInput.swift`, `AppModel+AIInput.swift` | Die Tür zwischen Eingabe und Modell: `AIInput` (Auftrag), `AIGuard` und `AIGuardVerdict` (Wächter), `BusyAgentsGuard` (fragt bei arbeitenden Agenten), `AIGateQuestion`, `AIWaitingOrder`, `AIInputScope`; `submitAI`, `gateAI`, `askAI` und die Start-Knöpfe der Studios (`askStartResearch` …); Reihe und Fragen in `AIActivity` |
| `Core/Compare/` | Vergleichen: `TextDiff` (Blöcke, Wörter, Verschiebungen), `Comparison` (Dokument, Folien, JSON-Einträge, Bilder), `CompareSession` (Laden beider Seiten, Übernehmen), Fassungen |
| `Sources/LibraryMerge/` | Zusammenführen nach Bausteinen ohne AppKit, für App und `llmd git merge-file` (Merge-Treiber): `Diff3`, `MergeText` (Blöcke, Kopf, Folien), `LibraryMerge` |
| `UI/Power/PowerGit.swift`, `UI/GitViews.swift`, `UI/CompareView.swift`, `UI/MergeView.swift`, `UI/GitStudioScreen.swift` | Git im Power-Zugriff, Statuszeile und Hinweisleiste, Vergleichsansicht, Konfliktansicht, Git Studio |
| `Actions/` | Action-Schicht: `ActionRegistry`, `ActionPolicy`, `ActionServer`, Adressen, Herkunft, je Studio ein Ordner; siehe [Action-Schicht](actions.md) |
| `Sources/LLMDProtocol/` | Protokoll zwischen App und `llmd`: JSON-Werte, Schemas, Descriptoren, Nachrichten |
| `Sources/llmd/` | Terminal-Werkzeug und MCP-Adapter (`MCP/`) |
| `UI/RootView.swift` | Seitenleisten, Arbeitsfläche, Einklappen bei schmalen Fenstern |
| `UI/Writer/` | `WriterScreen`, `WriterEditor` (Representable + Controller), `WriterTextView+*` (Editor nach Themen), Sheets |
| `UI/Presenter/` | `PresenterScreen` mit `PresenterToolbar` (Titelleiste, Werkzeugleiste), `PresenterSlideStrip` (Folienliste) und `PresenterCards` (KI-Karte, gelöschte Folie, Moderatorenkarte); `SlideImageEditor` (Bilder/Textfelder/Textbereich verschieben), `SlideViews` (mit `DrawingCache`: Miniaturen ein Bild je Folie, Folienbilder, beide mit Obergrenze), `SlidePrinter` (PDF) |
| `UI/StudioChrome.swift` | Titelleiste, Tabs, Karten, Listenzeilen, leerer Zustand der neueren Studios |
| `UI/Data/` | `DataStudioScreen` (Blöcke, Felder, Tabellenansicht, Kürzel), `DataTemplateViews` (Vorlagen, Masterfolie mit Vorschau, Erstellen-Blatt), `DataValueDisplay` (Werte in Textfeldern) |
| `UI/Writer/WriterTextView+DataFields.swift` | Datenfeld als Textobjekt, Zelle, Auswahl (⌥⌘D, „/daten“) |
| `UI/Presenter/SlideMasterViews.swift` | Logo, Kopf- und Fußzeile, Seitenzahl auf Folien (auch im PDF) |
| `UI/Research/` | `ResearchStudioScreen`: Liste, Auftrag, Rückfrage, Fragenbaum, Quellen, Bericht |
| `UI/Learning/` | `LearningStudioScreen` (Garten oder Studium, Kurskarten, Einstellungen, Pause), `LearningStudyPage` (Studium: Module je Semester, Stundenplan, Monatsplan), `LearningTree` (Bäume, Himmel), `LearningCoursePage` (Übersicht, Karten, Lernen je Lektion, Verknüpft), `LearningLessonViews` (Kursstruktur, Lektionszeilen, Erstellungsstand, Lektionsseite mit Inhaltsanalyse, Dokumenten, Ressourcen), `LearningTestView` (KI-Test und Ergebnis), `LearningCourseSettings` (Kurseinstellungen, „Kurs aus PDF erstellen“), `LearningSessionViews` (Lernsitzung, Material, Abfrage) |
| `UI/Notes/` | `NotesStudioScreen`, `NoteEditor` (Kopf, ToDo-Zeilen, Auswahl von Dokumenten und Notes), `NoteLineEditor` (Zeile mit Outliner-Tasten), `NoteProgressArt` (zwölf Anzeigen, Auswahl, Konfetti), `NoteLinks` (Panel „Notes dieses Dokuments“, Knopf in der Titelleiste, Karte im Stories Studio) |
| `UI/Projects/` | `ProjectScreen` (Titelleiste, Reiter, Kopf der Seite), `ProjectGrid` (Raster, Ziehen, Größe, Karte eines Bausteins), `ProjectBlockViews` (Inhalte der Bausteine), `ProjectChartViews` (Swift Charts, Ablauf), `ProjectProgressArt` (Anzeigen), `ProjectBlockInspector` (Gestalten), `ProjectBoard` (Kanban, Karte, Aufgaben-Panel), `ProjectMembership` (Zuordnen aus Writer, Presenter, Notes, Stories), `ProjectComponents` (Kacheln, Auswahl, Farben, Tage) |
| `UI/Podcast/` | `PodcastStudioScreen` (Titelleiste, Übersicht), `PodcastPage` (Frage, Länge, Teilnehmer, Referenzen, Fortschritt, Player, Recherche, Skript), `PodcastComponents` (Ring in der Seitenleiste, Felder mit verzögertem Übernehmen, Referenz-Menü, Knopf „Podcast daraus erzeugen“) |
| `UI/Power/` | `PowerPanel` (Rahmen, Ziehen, gemeinsame Bausteine), `PowerModules` (fünf Miniatur-Apps), `PowerNotes` (alle Notes), `PowerProjects` (Projekte), `PowerPodcasts` (Podcasts, Skriptzeilen zum Herausziehen), `PowerData` (Datenblöcke, Felder zum Hineinziehen), `PowerResearch` (Recherchen, Bericht zum Herausziehen), `PowerLearning` (Kurse, Lernsitzung im Panel), `PowerFinance` (Kontostand, Buchungen, Sparziele), `PowerCalendar` (Termine der nächsten zwei Wochen, neuer Termin), `PowerContacts` (Kontakte, Geburtstage, Zeilen zum Herausziehen) |
| `UI/Finance/` | `FinanceStudioScreen` (Titelleiste, Kopf mit Kontostand, Filterleiste, Tabellen der Buchungen und Gruppen), `FinanceChart` (Swift Charts: Einnahmen und Ausgaben, Kontostand), `FinancePlanningView` (Monatsbudget, Einkommen, Fixkosten, Sparziele, Projekte), `FinanceSheets` (Buchung, Kontostand, Konto, Kontoauszug, Kategorien, Planungseintrag), `FinanceComponents` (Farben, Kacheln, Meter, Betragsfeld); `UI/Power/PowerFinance.swift` |
| `UI/Calendar/` | `CalendarStudioScreen` (Zustand `CalendarStudioModel`, Titelleiste, Navigationsleiste, Legende, Import und Export), `CalendarViews` (Monat mit Tagesspalte, Woche mit Stundenraster und Jetzt-Linie, Liste), `CalendarEventEditor` (Termin, Wiederholung, „ganze Serie“ oder „nur dieser Tag“) |
| `UI/Contacts/` | `ContactsStudioScreen` (Liste mit Favoriten, Buchstaben und Etiketten, Detail, Geburtstage, Import und Export), `ContactEditor` (Formular im Detailbereich) |
| `UI/Bakery/` | `BakeryStudioScreen` (Titelleiste, Reiter, Übersicht, Gespräch, Eingabe ganz unten), `BakeryEditor` (Editor mit Farben, Zeilennummern, Einzügen), `BakeryFileViews` (Zeilen der Seitenleiste, Umbenennen, Grafiken) |
| `UI/Agents/` | `AgentStepsScreen` (Dashboard, Liste, Übersicht, Leisten), `AgentTaskEditor` (Baukasten, Formular aus dem Schema einer Action, Katalog, Zeitplan), `AgentRunView` (Zeitleiste, Frage-Karte, Git), `AgentChatView` (Planungs-Chat, Entwurf), `AgentTerminalView` (Protokoll wie im Terminal, mit Agentennummern), `AgentConsoleView` (`AgentConsoleBox`: geteiltes Terminal, Auftragszeile), `OrchestratorViews` (Editor und orange Statuskarte mit Kriterien-Vorschlag), `AIActivityViews` (Zeilen, Detail und Knöpfe der KI-Agenten, angehängte Aufgaben, Leiste im Chat), `AIGatePrompt` (Frage mit dem Maskottchen und ihr Fenster `AIGatePresenter`); `UI/Power/PowerAgents.swift` (Reiter im Power-Zugriff); `UI/Home/HomeAgentsSection.swift` (`AgentsTerminal` der Startseite und des Power-Zugriffs mit dem Maskottchen `AgentAvatar`) |
| `UI/QuickBar/` | `QuickBarPanel` (Panel vor allen Apps, Controller), `QuickBarView` (Feld, Chat, Besen, `AuroraView` mit Core-Animation-Farbe); Zustand und Werkzeugwahl in `Core/AppModel+QuickBar.swift` |
| `Tests/` | Swift-Testing-Suiten für Markdown, Layout, Tabellenformeln, Präsentationen, Power-Zugriff … |

## Wichtige Typen

```mermaid
classDiagram
    class AppModel {
        chats, documents
        selectedChatID, selectedDocumentID
        citations: CitationLibrary
        stories: StoryLibrary
        power: PowerAccess
        newChat(), newDocument(), openApplication()
        updateDocument(), updateSlide()
    }
    class WriterDocument {
        id, title, markdown
        deck: PresentationDeck?
        font, pageFormat, outline
    }
    class WriterEditor {
        NSViewRepresentable
        Coordinator: laden, melden, Diktat
    }
    class WriterEditorController {
        state, textView
        Befehle der Werkzeugleiste
        tableBar (auf Folien)
    }
    class WriterTextView {
        NSTextView, TextKit 1
        slideLayout: SlideLayout?
        load(markdown), markdown
    }
    AppModel --> WriterDocument
    WriterEditor --> WriterTextView
    WriterEditor --> WriterEditorController
    WriterEditorController --> WriterTextView
```

## Konventionen

- **Sprache**: Code und Kommentare englisch, Oberfläche deutsch. Kommentare erklären das *Warum* in ganzen Sätzen.
- **Alles in die Bibliothek**: Neue Daten und Einstellungen gehören in `AppLibrary.current` bzw. `AppModel.settings` – nie nach Application Support oder in `UserDefaults`. Einzige Ausnahme sind Socket und Token von `llmd`: Laufzeitdateien ohne Daten.
- **Nachsichtiges Dekodieren**: Fehlende Felder bekommen Vorgaben, leere Felder werden nicht geschrieben. So bleiben alte Dateien lesbar.
- **Neue Felder in Folien-JSON** sind optional und haben deutsche Schlüssel (`bilder`, `inhalt`, `kasten`, `textbereich` …), passend zum bestehenden Format.
- **Undo** läuft über den `UndoManager` des Textfelds; Änderungen am Modell registrieren ihre Umkehrung (z. B. `setSlideImages`, `setSlideTextArea`).
- **Kein `@Entry`-Makro**: Die Command Line Tools haben keine SwiftUI-Makro-Plugins; Umgebungswerte werden mit `EnvironmentKey` geschrieben.

## Fallen

- **TextKit 1 und Zeilen nebeneinander**: Spalten und schwebende Kästen verschieben Zeilenfragmente; `WriterLayoutManager` überschreibt deshalb Suchen nach Position. Nie die 3-Argument-Variante von `glyphIndex(for:in:)` überschreiben (Endlosrekursion).
- **Eigene Textfelder und ⌘Z**: Alle Textansichten eines Fensters teilen seinen Undo-Stapel, und die Tippschritte halten ihre Ansicht nicht fest. Jede `NSTextView` mit `allowsUndo` ruft in `viewWillMove(toWindow:)` `removeUndoActionsIfLeaving(for:)` auf und vor jedem Ersetzen ihres Texts von außen `removeUndoActions()` (`NSTextView+Undo.swift`). Sonst greift ⌘Z nach dem Verschwinden des Felds auf freigegebenen Speicher zu (Absturz in `_NSUndoStack popAndInvoke`). Für Textfelder aus `scrollableTextView()` eine Unterklasse nehmen: `CodeEditorTextView.scrollableTextView()` liefert die Unterklasse.
- **macOS 26 übermalt** alles, was der Layout-Manager außerhalb des Textcontainers zeichnet: Randmarken werden in `drawBackground(in:)` gezeichnet.
- **Folien sind vergrößert**: Unteransichten im Textfeld werden mitvergrößert. Darum steht die Formelleiste von Tabellen auf Folien außerhalb der Leinwand (`controller.tableBar`).
- **Drag & Drop**: SwiftUIs `onDrag` erreicht AppKit-Textansichten nicht zuverlässig; der Power-Zugriff benutzt `PowerDragSource` (AppKit).
- **LM Studio** antwortet bei unbekanntem Modellnamen mit dem geladenen Modell – immer das `model`-Feld des Streams anzeigen.
- **LaTeX liest Dateien**: Tectonic mit `--untrusted` sperrt nur Shell-Aufrufe. Alles, was roh an die Engine geht, muss durch `LaTeXSafety`; Text läuft durch `LaTeXWriter.escape`.
- **Podcasts und Qwen TTS**: Tests erreichen den echten Dienst nie: `TestApp` setzt `podcastSpeechServer` auf einen toten Port, `FakeLLMServer` antwortet auch auf `/health` und `/v1/audio/speech` (mit einem Ton als WAV). Ein Podcast ändert beim Tippen sein ganzes Modell; Felder der Podcast-Seite sind deshalb `PodcastField` und übernehmen erst nach einer Pause. Beim Abspielen liest nur `PodcastPlayhead` die Position bei jedem Takt; das Skript hört auf `PodcastPlayer.currentLine`, das sich nur beim Zeilenwechsel ändert, und die Zeilen sind `Equatable`.
- **`llmd` startet die App selbst**, wenn es sie nicht erreicht, und gibt dabei nur seine eigenen `LLMD_*`-Variablen weiter. Bei Probeläufen mit einer Test-Kopie deshalb `LLMD_TEST_LIBRARY` auch beim `llmd`-Aufruf setzen, sonst legt die nachgestartete App eine neue Bibliothek in `~/Documents/LLM Designer` an.
- **Qwen-Image** malt jedes Wort über Schrift ins Bild, auch verneint: Hintergrund-Prompts filtern solche Wörter.
