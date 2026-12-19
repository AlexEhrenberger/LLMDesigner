---
title: Architektur
mermaid: true
---

# Architektur

[← Übersicht](index.md) · [Funktionsweise](funktionen.md) · [Code-Führer](code.md) · [Speicherformate](speicherformate.md)

## Schichten

LLM Designer ist eine einzige ausführbare SwiftPM-Zielgruppe (`LLMDesigner`) plus die mitgelieferte Bibliothek **SwiftMath** (Formelsatz). Der Code ist in drei Schichten geteilt:

```mermaid
flowchart TB
    subgraph App["App/ – Start und Fenster"]
        LA["LLMDesignerApp<br/>Menüs, Tastenkürzel"]
        LS["LibrarySession<br/>offene Bibliothek, Wechsel"]
        WC["WindowConfigurator<br/>Titelleiste, Fenstermaße"]
    end
    subgraph UI["UI/ – SwiftUI + AppKit"]
        RV["RootView"]
        CS["ChatScreen"]
        WS["Writer/"]
        PS["Presenter/"]
        CI["Citations/"]
        ST["Stories/"]
        NO["Notes/"]
        PJ["Projects/"]
        PO["Podcast/"]
        PW["Power/"]
    end
    subgraph Core["Core/ – Modell, Logik, Dienste"]
        AM["AppModel (+ Erweiterungen)"]
        DOC["WriterDocument · PresentationDeck"]
        CL["CitationLibrary"]
        SL["StoryLibrary"]
        NL["NoteLibrary"]
        PL["ProjectLibrary"]
        PDL["PodcastLibrary"]
        TH["Thalamus"]
        LLM["LLMClient"]
        SP["Speech/"]
        MA["Math/ · Code/"]
        STO["Stores: ChatStore, WriterDocumentStore …"]
    end
    LIB[("AppLibrary<br/>*.llmdlibrary")]
    LA --> LS --> AM
    RV --> CS & WS & PS & CI & ST & NO & PJ & PO & PW
    UI --> AM
    AM --> DOC & CL & SL & NL & PL & PDL & TH & LLM & SP & MA
    STO --> LIB
    AM --> STO
```

- **`AppModel`** (`@Observable`, auf dem Main Actor) ist der zentrale Zustand: Chats, Dokumente, Auswahl, Verbindungen, laufende Aufgaben. Er ist in viele Dateien `AppModel+….swift` aufgeteilt – je eine pro Bereich (Writer, Presenter, Personas, Thalamus, Speech, Power …).
- **`LibrarySession`** hält die geöffnete `AppLibrary` und baut beim Bibliothekswechsel einen neuen `AppModel`. Nichts Globales überlebt den Wechsel, außer der Liste der zuletzt geöffneten Bibliotheken.
- Die **Studios** haben eigene Bibliotheken/Modelle: `CitationLibrary` (Quellen, Zitate, Ordner) und `StoryLibrary` (Romanwelten), beide `@Observable`, lazy geladen, mit verzögertem Speichern (500 ms). `StoryLibrary` hält getippten Text als Entwurf und übernimmt ihn nach 350 ms Pause; geschrieben wird auf einer eigenen Queue. Die Formularfelder des Stories Studio sind `StoryTextEditor` (AppKit-`NSTextView`) statt `TextField(axis: .vertical)`: Sie melden SwiftUI nur eine neue Höhe, nicht jeden Tastendruck – sonst richtete SwiftUI bei jeder Taste das ganze Fenster neu aus. Tab-Leisten (`StoryTabBar`) wählen ihre Kurzform rechnerisch aus der gemessenen Breite statt mit `ViewThatFits` und liegen nie in einer ScrollView.
- **Notes** (`NoteLibrary`, `Notizen/<id>.json`) folgen demselben Muster: Entwürfe beim Tippen, Speichern nach 500 ms auf einer eigenen Queue. Sie werden beim Start gelesen, weil die Titelleisten von Writer und Presenter den Stand der Notes des offenen Dokuments zeigen. Änderungen aus der Oberfläche laufen über `NoteLibrary.change(_:_:undo:_:)`, das den Stand davor beim `UndoManager` des Fensters ablegt (⌘Z). ToDo-Zeilen sind `NoteLineEditor` (AppKit-`NSTextView`) mit Outliner-Tasten.
- **Projekte** (`ProjectLibrary`, `Projekte/<id>.json`) folgen demselben Muster und werden beim Start gelesen, weil die Seitenleiste sie zeigt. Ein Projekt hält nur Verweise (`ProjectRef`: Chat, Dokument, Note, Romanwelt mit Teil oder Element); das Verknüpfte bleibt unverändert. Die Seite ist ein Raster aus Bausteinen (`ProjectBlock` mit `ProjectGridFrame`); `ProjectLayout.place` setzt den bewegten Baustein und schiebt, was er verdeckt, nach unten, sodass nichts überlappt. Diagrammdaten (`ProjectChartData`) rechnet der Kern aus dem Projekt, die Ansicht zeichnet sie mit Swift Charts. Jede Änderung schreibt den Verlauf des Tages fort (`recordHistory`).
- **Podcasts** (`PodcastLibrary`, `Podcasts/<id>/`) werden beim Start gelesen, weil jeder Podcast ein Eintrag der Seitenleiste ist (`SidebarEntry.podcast`, mit Ordnern, Stapeln und Ziehen wie Chats und Dokumente). Gespeichert wird nach 500 ms auf einer eigenen Queue. Das Erzeugen läuft in einer Warteschlange im `AppModel` (`podcastQueue`, ein `Task` zur Zeit); der Fortschritt (`podcastProgress`) wird nicht gespeichert, die Phase schon.
- **FinanceStudio** (`FinanceLibrary`, `Finanzen/finanzen.json` und `Finanzen/Buchungen/<Monat>.json`) hält Konto, Kategorien und Planung in einer Datei, die Buchungen je Monat; gespeichert werden nur geänderte Monate, nach 500 ms auf einer eigenen Queue. Gruppe, Kategorie und Saldo einer Buchung werden nie gespeichert, sondern nach jeder Änderung neu berechnet (`FinanceAnalysis`): Eine neue Regel gilt sofort für alle Buchungen. Der Saldo hängt an einem Anker (Stand am Ende eines Tages), damit spät importierte alte Buchungen ihn nicht verschieben.
- **Kalender** (`RecordLibrary<CalendarBook>`, `Kalender/<id>.json`) und **Adressbücher** (`RecordLibrary<AddressBook>`, `Adressbuecher/<id>.json`) sind je ein Eintrag der Collections und werden beim Start gelesen, weil die Seitenleiste sie zählt. Gespeichert wird nach 500 ms; Änderungen laufen über `RecordLibrary.change`, das den Stand davor beim `UndoManager` ablegt. Ein Termin speichert seine Serie nur als Regel; die Vorkommen eines Zeitraums rechnet `CalendarEvent.occurrenceStarts(from:to:)` bei jeder Anzeige aus (lange Serien springen an den Anfang des Zeitraums, statt alle Wiederholungen davor zu durchlaufen). Geburtstage liegen nur an den Kontakten und werden zur Anzeige als Vorkommen dazugenommen.
- **CodeBakery** (`BakeryLibrary`, `CodeBakery/<id>/`) hält echte Dateien: Der Ordner `Projekt/` ist die Wahrheit, `bakery.json` trägt nur Titel und Gespräch. Gespeichert wird nach 500 ms. Die Antwort des Modells liest `BakeryAnswer` nachsichtig (ganze Dateien oder Suchen/Ersetzen); eingetragen wird erst, wenn sie fertig ist, und nur, was `BakeryPath` und `BakeryRules` zulassen. Den Stand davor hält `BakeryUndo` je Antwort. Starten legt eine Kopie des Projekts in den Temp-Ordner und öffnet sie im Browser.
- Die **Startseite** ist ein Zustand des `AppModel` (`homeOpen`), keine eigene Seitenleisten-Auswahl: `goHome()` schließt alles und setzt ihn, „Neuer Chat“ und jeder gewählte Chat nehmen ihn zurück. „Zuletzt geöffnet“ entsteht an einer Stelle: `trackRecentItems()` beobachtet mit `withObservationTracking`, was die Arbeitsfläche zeigt (`openHomeItem`, in der Reihenfolge von `RootView`), und schreibt es in die Einstellungen der Bibliothek. So zählt auch, was Actions und Agenten öffnen, ohne dass jedes Studio sich meldet.
- **UI-Ansichten** lesen den `AppModel` über die SwiftUI-Umgebung (`@Environment(AppModel.self)`).

## Darstellung: SwiftUI außen, AppKit innen

```mermaid
flowchart LR
    SUI["SwiftUI-Ansichten<br/>Layout, Leisten, Panels, Sheets"] --> REP["NSViewRepresentable"]
    REP --> WTV["WriterTextView<br/>(NSTextView, TextKit 1)"]
    REP --> WEB["WKWebView<br/>Mermaid, Folien-Designs"]
    REP --> POP["NSPopover / Drag-Quellen"]
    WTV --> STY["WriterStyler<br/>Markdown ⇄ Attribute"]
    WTV --> LM["WriterLayoutManager<br/>Spalten, Kästen, Umfluss"]
```

- Der Texteditor ist ein eigenes **`NSTextView` mit TextKit 1** (`WriterTextView`, verteilt auf `WriterTextView+….swift`). Er wandelt Markdown in Attribute (`WriterMarkdown.attributedString`) und zurück (`WriterMarkdown.markdown`). Tabellen sind echte `NSTextTable`-Zellen; Bilder, Formeln, Zitationen und das Inhaltsverzeichnis sind `NSTextAttachment`s.
- Spalten, schwebende Kästen und Textumfluss entstehen in `WriterTextContainer.lineFragmentRect` und dem Layout-Manager-Delegate (TextKit 1 kennt dafür keine fertige Lösung).
- **Folien** benutzen denselben Editor auf einer festen Leinwand von 720 × 405 pt (`WriterTextView.SlideLayout`), die ein `SlideScrollView` auf den verfügbaren Platz vergrößert. So sehen Editor, Miniaturen, Präsentation und PDF identisch aus. Ein `SlideLayout` hat eine eigene Leinwandgröße und einen Textrahmen – dadurch funktionieren auch **freie Textfelder** (eigene kleine Leinwand) und der verschiebbare Textbereich.
- Mermaid-Diagramme und die CSS-Folien-Designs laufen in **`WKWebView`s** (offline, `mermaid.min.js` liegt im App-Bundle).

### Freie Elemente auf Folien

```mermaid
classDiagram
    class PresentationDeck {
        slides: [PresentationSlide]
        backgrounds: RoleBackgrounds
        serialized: String
        parse(body) PresentationDeck
    }
    class PresentationSlide {
        id, role, markdown, notes
        background: SlideBackground?
        images: [SlideImage]
        textArea: SlideArea?
        textFrame: CGRect
        fullMarkdown: String
    }
    class SlideImage {
        source (Bild) | text (Textfeld)
        box: WriterBoxKind?
        boxFrame
        x, y, width, height (Anteile)
        placement: umfliessen | vorne | hinten
    }
    class SlideArea {
        x, y, width, height (Anteile)
    }
    PresentationDeck "1" --> "*" PresentationSlide
    PresentationSlide "1" --> "*" SlideImage
    PresentationSlide --> SlideArea
```

Beim Bearbeiten eines Textfelds bleibt es **ein** `WriterEditor` mit **einem** `WriterEditorController`: Der Editor bekommt als Inhalt das Feld (`WriterSlideContent(id: Feld, slideID: Folie)`), wird an die Position des Felds gelegt, und der Text der Folie wird solange statisch gezeichnet. Dadurch wirken Werkzeugleiste, KI-Leiste, Diktat und Zitate unverändert im Feld. Änderungen meldet der Editor wie gewohnt über `AppModel.updateSlide`, das Feld-IDs erkennt.

## Datenfluss beim Schreiben

```mermaid
sequenceDiagram
    participant TV as WriterTextView
    participant ED as WriterEditor.Coordinator
    participant AM as AppModel
    participant DS as WriterDocumentStore
    TV->>ED: textDidChange
    ED->>ED: 350 ms warten
    ED->>AM: updateDocument / updateSlide (Markdown)
    AM->>AM: Titel ableiten, documents[i] ändern
    AM->>DS: speichern nach 500–700 ms
    Note over AM,TV: Änderung von anderswo (KI, Power-Zugriff, Undo im Panel)
    AM-->>ED: neues Markdown im Modell
    ED->>TV: neu laden (Scroll-Position und Schreibmarke bleiben), falls keine eigenen Änderungen offen
```

## Sprachmodelle

```mermaid
flowchart LR
    AM["AppModel"] --> LC["LLMClient<br/>(Provider: lmStudio | kapitsa)"]
    LC -->|"GET /api/v0/models"| M["Modelle + Ladezustand"]
    LC -->|"POST /v1/chat/completions<br/>stream, tools, response_format"| CC["Antworten"]
    LC -->|"/api/v1/models/load"| LD["Kontextlänge setzen"]
    CC --> TH["Thalamus: Eindruck, Verdichtung"]
    CC --> WA["WriterAssistant: Schreiben, Prüfen"]
    CC --> PG["Presenter: Gliederung, Folien, Karten"]
    CC --> CA["Inhaltsanalyse (JSON-Schema)"]
```

- Strukturierte Antworten laufen über **JSON-Schema mit fester Reihenfolge** (`complete(orderedSchema:)`), weil kleine Modelle in der Reihenfolge der Eigenschaften schreiben.
- Diagramme der Inhaltsanalyse baut die App selbst aus JSON – das Modell schreibt nie Mermaid-Code für sie, damit die Diagramme immer gültig sind. (Nur das Mermaid-Werkzeug in Writer lässt Qwen Mermaid schreiben, mit Syntax-Beispiel und Reparaturrunden.)
- Eigenheit von LM Studio: Ein unbekannter Modellname fällt still auf das geladene Modell zurück. Die App vertraut deshalb dem `model`-Feld im Stream.
- **Der Anfang einer Anfrage bleibt gleich.** Kapitsa und LM Studio heben den Anfang eines Prompts auf (Präfix-Cache) und lesen nur Neues. Ändert sich im System-Prompt ein einziges Zeichen, liest Kapitsa den ganzen Chat neu (gemessen: 11 s statt 0,3 s bei 2 200 Token). Darum steht im System-Prompt nur, was für den ganzen Chat gilt (Datum ohne Uhrzeit, Erinnerungen nach Kalendertagen); was zu einer Runde gehört (Erinnerungen der Runde, Hinweis für gesprochene Antworten), kommt gerahmt vor die neueste Nachricht (`ChatPayloadBuilder`). Anfragen gehen mit sortierten Schlüsseln hinaus, weil Swift die Reihenfolge sonst bei jedem Start neu würfelt. Unter jeder Antwort steht, wie viele Token aus dem Cache kamen; `PromptPrefixTests` hält die Regel fest.
- **Jede Anfrage ist ein Agent.** `AppModel.client` gibt jedem `LLMClient` die `AIActivity` der App mit; `streamChat` und `complete` melden dort Beginn, Text und Ende (Clients in Tests ohne sie bleiben stumm). Zu welcher Arbeit eine Anfrage gehört, sagt der Task-lokale `AIJobHandle.current`, den `aiTask(_:)` bzw. `AIActivity.track` setzt; ungebundene `Task {}` erben ihn, `Task.detached` und `withValue(nil)` nicht (so zählen Folgefragen nach einer Chat-Antwort extra). Ohne Arbeit oder nach deren Ende wird eine Anfrage ein Agent für sich, benannt nach `purpose:`. Pause und Stopp wirken über den Handle auf alle Anfragen eines Jobs, ohne dass die Aufrufer etwas davon wissen: Vor jeder Anfrage wartet `checkpoint()`, eine Anfrage ohne Stream bricht bei Pause ab und wird danach neu gestellt (`AIRequestRunner`), ein Stream schreibt zu Ende; Stopp wirft `LLMError.stoppedByPerson` und ruft die eigene Abbruchfunktion der Arbeit. Die Liste liegt nur im Speicher.
- **Eine Tür zwischen Eingabe und Modell.** Was die Person an einer Eingabestelle fragt, gibt die Stelle als `AIInput` (Text, Titel, Herkunft, Chat oder Dokument, Fenster) an `AppModel.submitAI(_:refused:run:)` oder, wenn sie auf das Ergebnis wartet, an `gateAI(_:_:)`. Dort laufen die Wächter aus `aiGuards` der Reihe nach (`AIGuard.check(_:app:)`, darf den Auftrag ändern): `.pass`, `.refuse(Grund)` (der Auftrag entfällt, `refused` gibt der Eingabe den Text zurück) oder `.wait(AIStartCondition)`. Erst danach ruft die Tür die Funktion der Stelle mit dem geprüften Auftrag auf. Der erste Wächter, `BusyAgentsGuard`, fragt bei arbeitenden Agenten (nicht pausiert, nicht im Hintergrund) über `AIActivity.ask` – das Fenster `AIGatePresenter` zeigt die Frage vor dem Fenster, in dem gefragt wurde. Pausieren merkt sich die Agenten in `AIInput.resumes` und wartet, bis ihre Anfrage zurück ist; Anhängen wartet, bis sie geendet haben, und stellt sich in die Reihe; Beenden stoppt sie und wartet, bis ihre Arbeit abgeschlossen ist (`settle`), damit z. B. eine gestoppte Chat-Antwort nicht den Zustand der neuen löscht. Die Funktion läuft in `AIInputScope.current`; Agenten, die sie startet, tragen die ID des Auftrags (`AIJob.inputID`). Der Auftrag ist fertig, wenn die Funktion zurückkam und ihre Agenten geendet haben (ohne Agent nach drei Sekunden); dann laufen die für ihn pausierten Agenten weiter – sofern kein neuerer Auftrag läuft, sonst nach diesem – und der nächste der Reihe beginnt. Agenten und Actions gehen nicht durch die Tür: Dort sitzt niemand, den man fragen könnte, und ihre Rechte prüft die Registry.

## Action-Schicht

Terminal, MCP und Chat erreichen die App über dieselbe Registry, die Parameter prüft, die Sicherheitsregel anwendet und Undo-Gruppen und Protokoll führt. Details: [Action-Schicht](actions.md).

## AgentSteps

```mermaid
flowchart LR
    SCH["Zeitplan<br/>alle 20 s, nach dem Aufwachen"] --> Q["Warteschlange<br/>ein Lauf zugleich"]
    UI["Dashboard, Power-Zugriff,<br/>llmd, Chat, MCP"] --> Q
    Q --> R["Runner<br/>AppModel+Agents"]
    R --> G["Git: Branch agent/…,<br/>Commit je Schritt, Merge"]
    R --> S{"Schritt"}
    S -->|action| REG["ActionRegistry<br/>Kanal agent"]
    S -->|agent| M["Modellrunden<br/>AgentToolbox, schritt_fertig"]
    M --> REG
    REG -->|"fragen"| IN["Eingang des Laufs<br/>nur die Oberfläche antwortet"]
    R --> W["AgentAwake<br/>wach bleiben, danach schlafen"]
```

Der Runner geht den Plan selbst durch; jeder KI-Schritt beginnt mit frischem Kontext (Ziel, ein Satz je erledigtem Schritt, eigener Auftrag), damit ein 9B-Modell nicht den Faden verliert. Vor jeder Modellrunde wartet er, solange ein Chat antwortet (`personUsesModel`). Fragen der Registry gehen über `ActionApproval.agentPresenter` in den Eingang des Laufs, statt einen Dialog zu öffnen. Weil der Ausgangsbranch sich nicht bewegt, solange die Bibliothek auf dem Branch des Laufs steht, entsteht der Merge-Commit mit `commit-tree` und `update-ref`, ohne dass eine Datei sich ändert oder die Bibliothek neu lädt. Während ein Lauf arbeitet, meldet `runningWorkDescription` „Ein Agent“: Git-Operationen, die Dateien ändern, und das Neuladen nach Änderungen von außen warten. Einzelheiten: [AgentSteps](plan/AgentSteps.md).

## Weitere lokale Dienste

| Dienst | Wofür | Anbindung |
|---|---|---|
| Draw Things | Bilder, Folien-Hintergründe | HTTP `:7860` (`/sdapi/v1/txt2img`), `ImageGenerationCenter` (eine Aufgabe nach der anderen) |
| Qwen TTS | Vorlesen, Gesprächsmodus | `QwenTTSClient`, in kurzen Stücken |
| Apple Speech | Diktat | `DictationEngine` (SpeechTranscriber) |
| Tectonic | PDF-Satz von Dokumenten | `LaTeXExport` → `tectonic` |
| Python + matplotlib | Plots, Diagramme aus Tabellen | `MathPlotRenderer`, `Agg`-Backend |
| Crossref, DNB, Open Library, Google Books, arXiv | Quellen importieren | `CitationLookup` |
| Apple Mail (Programm) | Mails eines dort eingerichteten Kontos lesen und senden | AppleScript über `osascript` (`AppleMailBridge`), nach einmaliger Erlaubnis durch macOS |
| iCloud-Mail, Gmail, Outlook | Mails abholen und senden | IMAP (993, TLS) und SMTP (465 TLS, 587 STARTTLS) über `URLSessionStreamTask`, ohne Bibliothek von außen; Outlook-Anmeldung über login.microsoftonline.com (`EmailOAuth`) |

## E-Mail

```mermaid
flowchart LR
    UI["EmailStudioScreen<br/>Postfach, Editor"] --> EC["EmailCenter"]
    ACT["email.* Actions"] --> EC
    UI -- "Klick auf „Senden“" --> G["EmailSendGate<br/>EmailSendPermit"]
    ACT -- "Zustimmung im Dialog" --> G
    G --> EC
    EC --> AM["AppleMailBridge<br/>Programm Apple Mail"]
    EC --> CR["Schlüsselbund<br/>App-Passwort, Refresh-Token"]
    EC --> OA["EmailOAuth<br/>Browser-Fenster, PKCE"]
    EC --> F["EmailFetcher<br/>IMAPClient: EXAMINE, UID FETCH BODY.PEEK"]
    EC --> S["SMTPClient<br/>STARTTLS, AUTH, DATA"]
    F --> MC["MailConnection<br/>MailTransport (TLS)"]
    S --> MC
    F --> MI["MIME: Kopf, Teile, Text"]
    AM --> MI
    MI --> MB["EmailMailbox<br/>E-Mail/‹konto›/Mails/‹id›.json + .eml"]
```

Das Modul spricht IMAP und SMTP selbst, mit dem kleinen Teil der Protokolle, den es braucht. `URLSessionStreamTask` ist die einzige Systemschnittstelle, die eine offene Verbindung nachträglich auf TLS umstellen kann (STARTTLS für iCloud und Outlook). Die Verbindung hängt hinter dem Protokoll `MailTransport`: Tests setzen dort einen geskripteten Server ein und erreichen nie das Netz. Ebenso ersetzen sie den Schlüsselbund (`EmailCredentialStore`) und den Token-Endpunkt von Microsoft (`OAuthTokenFetcher`).

Das Zerlegen großer Mails läuft abseits des Main Actors (`EmailMessage.incoming`), das Schreiben auf einer eigenen Queue je Postfach. Konten sind ein `RecordLibrary` wie die neueren Studios. Mails stehen in einem eigenen kleinen Speicher, der beim ersten Zugriff lädt und sofort schreibt, weil sich eine Mail nicht ändert, während jemand tippt. Nach dem Start lädt die App die Postfächer im Hintergrund (`preload`), damit das Postfach sofort aufgeht.

**Senden hat eine einzige Tür.** `EmailCenter.send` verlangt einen `EmailSendPermit`, und den kann nur `EmailSendGate` ausstellen: beim Klick auf „Senden“ im Editor oder aus der Zustimmung, die die Registry für genau diesen Aufruf bekommen hat (`ActionContext.consent`). Er trägt den Fingerabdruck der Mail; hat sie sich danach geändert, geht sie nicht hinaus.

**HTML-Mails** zeigt `EmailHTMLView` in einer Web-Ansicht ohne JavaScript und ohne dauerhaften Speicher. Eine Content-Security-Policy und die Sperrregeln von WebKit (`OfflineWebContent`) halten unabhängig voneinander jede Adresse von außen ab; `meta`, `link` und `base` der Mail werden unwirksam gemacht. Fehlen die Regeln, erscheint der Text. Das Modell bekommt immer nur den Text.

Die Sperre bei CometAPI ist dieselbe wie beim FinanceStudio (`FinanceFirewall.lockedModules`). Einzelheiten: [E-Mail-Actions](plan/EMail-Actions.md).

## Nebenläufigkeit

- UI und Modell laufen auf dem **Main Actor**. Netzwerk und Prozesse (Python, Tectonic) laufen in `Task`s; Ergebnisse kommen auf den Main Actor zurück.
- Streams werden pro Chat verfolgt (`streamingMessageIDs`), damit mehrere Chats gleichzeitig antworten können.
- Lange Modellaufgaben (Gedächtnis-Verdichtung, Gliederung, Moderatorenkarten) weichen, sobald der Nutzer schreibt. Läufe von AgentSteps warten vor jeder Modellrunde, solange ein Chat antwortet.

## Power-Zugriff

```mermaid
flowchart TB
    PA["PowerAccess (@Observable)<br/>isOn, module, query, offene Elemente, lastChange"]
    PP["PowerPanel"] --> PA
    PP --> MOD["PowerChats · PowerDocuments · PowerPresentations<br/>PowerCitations · PowerStories · PowerNotes · PowerProjects · PowerPodcasts<br/>PowerData · PowerResearch · PowerLearning · PowerFinance<br/>PowerCalendar · PowerContacts"]
    MOD --> PT["PowerText<br/>Blöcke, Klartext, Einfügen/Verschieben"]
    MOD --> AMP["AppModel+Power<br/>powerInsert, powerAppend, powerNewSlide,<br/>powerAddQuote, powerAddStoryElement"]
    MOD --> DS["PowerDragSource (AppKit)<br/>Writer-Markdown + Klartext + Herkunft"]
    AMP --> UNDO["lastChange → „Rückgängig“"]
```

Das Ziehen nutzt eine **AppKit-Drag-Quelle** statt SwiftUIs `onDrag`: Nur so nehmen AppKit-Textansichten (Dokument, Folie, Chat-Eingabe) den Text an. Auf das Pasteboard kommen Writer-Markdown (die Editoren behalten Formatierung, Zitationen werden zu Pillen), Klartext für alle anderen und – bei Blöcken aus dem Panel – deren Herkunft, damit Ziehen innerhalb desselben Dokuments verschiebt statt kopiert.

### Notes: eigene oder alle

```mermaid
flowchart LR
    NL[("NoteLibrary<br/>alle Notes")]
    NL -->|"gehoertZu = dieses Dokument"| DNP["DocumentNotesPanel<br/>Pin: Notes dieses Dokuments"]
    NL -->|"gehoertZu = Welt/Teil"| SNC["StoryNotesCard<br/>im Teil"]
    NL -->|"alle"| PN["PowerNotes<br/>Blitz: Alle Notes"]
    NL -->|"alle, gruppiert"| NS["NotesStudioScreen"]
    DNP & SNC & PN & NS --> NE["NoteEditor<br/>Kopf, Anzeige, ToDos, Notizen"]
```

Alle Orte benutzen denselben `NoteEditor`; sie unterscheiden sich nur darin, welche Notes sie zeigen und wie ihr Kopf aussieht. Die Zugehörigkeit steht im Note, nicht im Dokument: Ein Dokument, dessen Note gelöscht wird, ändert sich nicht, und ein gelöschtes Dokument hinterlässt im Note einen Hinweis statt eines Fehlers.

### Podcast: Recherche, Skript, Sprachaufnahme

```mermaid
flowchart LR
    Q["Frage, Länge,<br/>Teilnehmer, Referenzen"] --> R["Recherche<br/>streamChat mit Denkmodus,<br/>Wikipedia + Web (WebTools)"]
    R -->|"WebToolGuard:<br/>nur Adressen aus Frage/Treffern"| R
    R --> F["Faktenblatt + Quellen"]
    F --> G["Gliederung<br/>3/5/7 Abschnitte"]
    G --> S["Skript je Abschnitt<br/>~140 Wörter/Min, „Name: Text“"]
    S --> T["Qwen TTS je Zeile<br/>Stimme der Person"]
    T --> W["Schnipsel/‹zeile›.wav"]
    W --> M["PodcastAudio.joinPodcast<br/>Podcast.m4a"]
```

Die Recherche benutzt dieselben Werkzeuge und Regeln wie der Chat: `WebTools` für die Aufrufe, `WebToolGuard` für das Öffnen von Seiten, `ForeignFrame` für Gefundenes und für das Material der Referenzen. Hat ein referenzierter Chat Persona-Dateien gelesen, bekommt die Recherche nur Wikipedia. Gemma 4 bekommt sein `<|think|>`, Kapitsa `enable_thinking`; der Gedankengang wird verworfen. Die Schnipsel bleiben liegen: Eine geänderte Zeile verliert nur ihren eigenen, und „Fortsetzen“ spricht nur, was fehlt.

