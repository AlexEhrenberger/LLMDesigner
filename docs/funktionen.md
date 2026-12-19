---
title: Funktionsweise
mermaid: true
---

# Funktionsweise

[← Übersicht](index.md) · [Architektur](architektur.md) · [Code-Führer](code.md) · [Speicherformate](speicherformate.md)

Das Fenster hat drei Bereiche: links die **Seitenleiste** (oben die **Collections**, darunter Chats, Dokumente, Präsentationen, Podcasts, Notes und Recherchen in Ordnern; Skills; Personas), in der Mitte die **Arbeitsfläche** (Startseite, Chat oder eine der Anwendungen), rechts ein **Panel** (Inhaltsverzeichnis, Lesezeichen, Quellen – oder der Power-Zugriff). Wird das Fenster schmal, klappen die Seitenleisten weg und legen sich bei Bedarf über den Inhalt.

```mermaid
flowchart LR
    subgraph Links["Seitenleiste"]
        CO["Collections: Projekte · Learning Studios · Romanwelten · Konten · Kalender · Adressbücher"]
        C["Chats · Dokumente · Präsentationen · Podcasts · Notes · Recherchen"]
        S["Skills"]
        P["Personas"]
    end
    subgraph Mitte["Arbeitsfläche"]
        HO["Startseite"]
        CH["Chat"]
        W["Writer Studio"]
        PR["Presenter Studio"]
        CI["Citation Studio"]
        ST["Stories Studio"]
        NO["Notes"]
        PJ["Projekte"]
        PO["PodcastStudio"]
        KA["Kalender"]
        AD["Adressbuch"]
        EM["E-Mail"]
    end
    subgraph Rechts["Panel"]
        O["Inhalt · Lesezeichen · Quellen"]
        DN["Notes dieses Dokuments"]
        PW["Power-Zugriff"]
    end
    C --> CH & W & PR & PO & NO
    CO --> PJ & ST & KA & AD & EM
    Mitte <-->|"Text ziehen"| PW
```

## Startseite

Beim Start, nach dem **X** einer Applikation, mit dem **Haus** oben in der Seitenleiste (zwischen „Neuer Ordner“ und dem Neu-Menü) und mit **⇧⌘H** (Menü Darstellung bzw. View → Startseite, auch aus einem Chat heraus) zeigt die Arbeitsfläche die **Startseite**. Sie hat kein Chatfeld: Einen Chat beginnt **Neuer Chat** (⌘N). Damit sie sich von den Studios abhebt, zieht hinter ihr ein langsam wandernder **violetter Lichtverlauf** über das Glas des Fensters, im hellen Design blasser Flieder, im dunklen tieferes Violett; mit „Bewegung reduzieren“ (Bedienungshilfen) steht er still.

Ganz oben steht **Agenten**: ein Terminal, das ein Strich in zwei Hälften teilt. **Oben** sieht man, was die Agenten tun, mit einem animierten Roboterkopf. Solange eine KI arbeitet, schaut er umher und spricht; bei einer Pause blinzelt er mit gelbem Licht, arbeitet keiner, schläft er. Ist ein **Orchestrator** am Werk, ist er **orange** statt violett. Jede Zeile ist ein Agent, wie in einem Terminal: drehendes Zeichen, **Nummer** („Agent 1“, „Agent 2“ – die kleinste freie; Orchestratoren heißen „Orchestrator“), Name, was er gerade tut (denkt, schreibt, „Teilfrage 3 von 7“ …) und seit wann; darunter das Ende dessen, was er gerade schreibt. Ein Klick auf eine Zeile zeigt **Pause** bzw. **Fortsetzen**, den **Mülleimer** (stoppt den Agenten und nimmt ihn aus der Liste) und „In AgentSteps zeigen“. Darunter stehen die **angehängten Aufgaben** (Sanduhr, worauf sie warten); fährt man darüber, lassen sie sich sofort starten oder verwerfen. Arbeitet keiner, steht dort, was zuletzt fertig wurde und was AgentSteps als Nächstes von selbst startet. Die Kopfzeile nennt Modell, Quelle und ob Agenten eines Orchestrators gleichzeitig arbeiten („parallel“ bei CometAPI) oder nacheinander.

**Unten** tippt man Aufträge an die Agenten, wie in einem Terminal (`agent ❯`): „Schreib mir einen Aufsatz über 2 DIN-A4-Seiten zur Photosynthese und mach daraus eine Präsentation“. Der Planer macht daraus Schritte (hier Writer, dann Presenter), sie erscheinen eingerückt, und der Agent **startet sofort**; arbeitet schon einer, wartet der Auftrag in der Schlange. Nennt der Auftrag eine Zeit („jeden Freitag um 17 Uhr“), wird er für dann gespeichert. „Halt an“, „weiter“ und „brich ab“ (mit „ja“ bestätigen) steuern die Agenten. Ein Klick auf eine Zeile mit Pfeil zeigt den Lauf in AgentSteps. Ein Klick auf `agent ❯` schaltet auf `orchestrator ❯` um: Dann ist der Text ein **Ziel für einen Orchestrator** (ebenso „orchestrator: …“). Schlägt er Kriterien vor, beantwortet „ja“ oder „nein“ sie direkt im Terminal. Der Radiergummi leert die Ausgabe; die Agenten arbeiten weiter. Auch Aufträge im Terminal gehen durch die Frage von AgentSteps, wenn schon Agenten arbeiten. Dasselbe geteilte Terminal steht im Power-Zugriff unter AgentSteps. Ein Klick auf die Überschrift klappt den Bereich ein und aus; die App merkt sich das.

Darunter liegen die **Applikationen** als Kacheln, mit Symbol, Name und einer Zeile, wofür sie da sind. Ein Klick wirkt wie im Menü „Neu“: Writer Studio legt ein Dokument an, Presenter Studio eine Präsentation, die anderen öffnen ihr Studio.

Ganz unten steht **Zuletzt geöffnet**, das Neueste zuerst: Dokumente, Präsentationen, Notes, Recherchen, Podcasts, CodeBakerys, Projekte, Romanwelten, Kalender, Adressbücher, Learning Studios, Konten und Studios ohne eigene Einträge (Citation, Data, E-Mail, Git, AgentSteps). Jede Zeile zeigt den heutigen Namen, die Art und wann es offen war; ein Klick öffnet es dort, wo es war. Was gelöscht ist, fällt heraus. Ein Studio, das man nur kurz auf dem Weg zu einem Eintrag offen hatte (etwa die Übersicht der Notes), steht nicht zusätzlich da. Gezählt wird, was die Arbeitsfläche zeigt, gleich ob man es selbst, eine Action oder ein Agent geöffnet hat. „Liste leeren“ leert nur die Liste; ⌘Z holt sie zurück. Konten sind gesperrt, solange CometAPI die Quelle ist.

**Neuer Chat** (⌘N, Stift-Menü) zeigt dagegen die leere Chatseite ohne Kacheln und Liste.

## Neu anlegen

Das Stift-Symbol oben in der Seitenleiste (und in den Titelleisten, wenn die Seitenleiste zu ist) öffnet ein Menü: **Neuer Chat** und alle Applikationen – Writer Studio (neues Dokument), Citation Studio, Presenter Studio (neue Präsentation), Stories Studio, Note (neue ToDo-Liste), PodcastStudio (neuer Podcast), Rechercherista (neue Recherche), CodeBakery (neues Web-Projekt) und Projekt (neue Projektseite). Darunter „Präsentation aus Dokument …“.

**Collections** heißt die Kategorie über den Ordnern (früher „Projekte“). Dort steht, was viele andere Dinge zusammenhält: jedes **Projekt**, jedes **Learning Studio** (etwa „Studium“ und „Sprachen“), jede **Romanwelt** von Stories Studio, jedes **Konto** von FinanceStudio, jeder **Kalender**, jedes **Adressbuch** und jedes **E-Mail-Konto**, jeweils mit eigenem Symbol. Ein Klick öffnet es im passenden Studio; das Plus legt ein neues Projekt, Learning Studio, eine Romanwelt, ein Konto, einen Kalender oder ein Adressbuch an; Rechtsklick benennt um, ändert Symbol und Farbe oder löscht (ein Learning Studio und ein Konto bleiben immer übrig). Solange CometAPI die Quelle ist, sind die Konten gesperrt.

**Notes und Recherchen** stehen wie Chats, Dokumente, Präsentationen und Podcasts in der Seitenleiste: nach Datum, in Ordnern (hineinziehen oder „In Ordner verschieben“), in der Suche und in den automatischen Stapeln. Ein Klick öffnet sie im Notes-Studio bzw. in Rechercherista; die Studios selbst haben keine eigene Liste mehr, ohne Auswahl zeigen sie eine Übersicht aller Notes bzw. Recherchen. Der Power-Zugriff zeigt sie wie bisher.

**Ordner** haben eine zweite Ebene: „Neuer Unterordner“ im Menü eines Ordners, oder einen Ordner auf einen anderen ziehen. Ein Unterordner, der nach draußen gezogen wird, kommt wieder nach oben. Löscht man einen Unterordner und behält den Inhalt, wandert er in den Ordner darüber.

Was in keinem Ordner liegt, steht normal nach Datum. Das Stapel-Symbol neben der Suche schaltet auf **automatisches Stapeln** (eigenes Symbol, kein Ordner; nichts lässt sich hineinziehen):

- **Nach Typen**: Dokumente, Präsentationen, Chats, Podcasts, Notes und Recherchen getrennt.
- **Nach Relevanz**: „Gerade in Arbeit“ (an drei Tagen der letzten zwei Wochen oder zwei der letzten drei geöffnet oder geändert), „Ab und zu“ (letzter Monat), „Ruht seit Wochen“ (bis ein halbes Jahr), „Seit Ewigkeiten unberührt“.
- **Nach Themen**: Das Modell sortiert nach Inhalt (Titel und ein kurzer Anfang). Es läuft im Leerlauf – drei Minuten ohne Eingabe am Mac, kein anderer Auftrag, höchstens alle 15 Minuten – und sortiert dann nur Neues ein; „Jetzt aufräumen“ und „Alle Themen neu bilden“ stehen im Menü. Ein Themenstapel lässt sich umbenennen oder als echter Ordner anlegen.

Fenster → **Action-Katalog für Agenten** (auch unter Einstellungen → Terminal und Agenten) listet alle Actions nach Modul, mit Suche, Parametern, A/B/Wirkung und dem `llmd`-Aufruf. Er führt nichts aus.

## Chat

- Antworten werden gestreamt (`/v1/chat/completions` mit `include_usage`), Denkprozesse (Gemma `<|think|>`, Qwen `enable_thinking`) aufklappbar angezeigt.
- **Skills** sind Bausteine des System-Prompts; pro Chat beliebig kombinierbar.
- **Grounding** (unter dem Eingabefeld) ist die Suche im Chat: Die App schlägt vor der nächsten Antwort selbst nach, das Modell fasst zusammen und belegt. Vier Stufen am Slider: einfach (Wikipedia), erweitert (+ Websuche), vertieft (+ mehrere ausgewählte Quellen), tiefgehend (+ Denken und kritische Diskussion). Gilt für eine Nachricht und schaltet sich dann aus; darüber hinaus geht die Rechercherista.
- **Verknüpfen** (unter dem Eingabefeld): ein Bibliotheks-Browser für Dokumente, Präsentationen, Notes und Recherche-Berichte. Verknüpftes liest und bearbeitet der Chat ohne Rückfrage (Berichte nur lesen), anderes erreicht er darüber nicht. Eine Verknüpfung gilt, bis sie im Browser gelöst wird; der Knopf zeigt, wie viele es sind.
- **Grundparameter** (Regler-Symbol im Eingabefeld): Länge der Antworten (aus, kurz und prägnant, knapp und ausführlich, ausführlich), Strukturierung (aus, nur Text, Text und Zwischenüberschriften, Text und Stichpunkte, Text, Stichpunkte und Tabellen) und Sprache (aus, Englisch). Sie gelten für den ganzen Chat und gehen System-Prompt, Persona und Skills vor; „aus“ überlässt es dem Modell. Im Gesprächsmodus zählen nur Länge und Sprache.
- **Werkzeuge** (Blitz im Eingabefeld): **AUTO**, der Chat darf in allen Modulen lesen, schreiben und löschen; **SELEKTIV**, ein Dialog legt je Modul fest, ob der Chat lesen, schreiben und destruktiv handeln darf, und ob er vor Änderungen nachfragt; **AUS**. Das Senden von Mails, das Gedächtnis und Heikles nach fremden Inhalten fragen in jedem Modus. Mit Modellen von CometAPI ist AUTO abgeschaltet; ein Chat mit AUTO hat dann keine Werkzeuge.
- **Vorgaben für neue Chats**: Einstellungen → „Neue Chats“ legt Grundparameter und Werkzeuge fest, mit denen ein neuer Chat beginnt.
- **Hintergrundfarbe** (Palette oben rechts): Jeder Chat kann eine der acht Farben bekommen, die es auch für Ordner gibt, oder keine. Der Hintergrund ist dann ein leichter Verlauf, der sich langsam bewegt (bei „Bewegung reduzieren“ steht er still), auch im Mini-Chat. In der Seitenleiste zeigt ein Punkt die Farbe. Abzweigungen übernehmen sie.
- **Persona im Chat**: Neben jeder Antwort steht das Profilbild groß, darüber beim Text der Name. In schmalen Fenstern und im Mini-Chat ist es kleiner.
- **Eigene Suche des Modells**: Suchleiste und Programme (`chat.webSearch.set`, `chat.wikipedia.set`) können dem Modell Web- und Wikipedia-Suche als Werkzeuge geben. Im Eingabefeld gibt es dafür keine Knöpfe mehr; hat ein Chat sie noch, steht das im Grounding-Popup und lässt sich dort abschalten.
- **Kontextlänge** (8K/16K/32K) pro Chat; die App lädt das Modell bei Bedarf mit der passenden Länge neu.
- **Inhaltsverzeichnis** und Lesezeichen des Chats rechts; Abzweigen, Fragen bearbeiten, Folgefragen, Bilder, Formeln, PDF-Export.
- **Dokumente als Anhang** (Büroklammer, ⇧⌘A, Einfügen oder Ziehen): PDF, Word, RTF, OpenDocument, HTML und Text. Ein PDF wird Seite für Seite gelesen, Seiten ohne Text (Scans) erkennt die App selbst. Abbildungen schneidet sie aus und setzt an ihre Stelle einen Platzhalter mit Bildunterschrift; „Abbildungen beschreiben“ lässt ein Modell, das Bilder versteht (Gemma 4, Qwen 3.5 in Kapitsa), jede einmal beschreiben, danach geht die Beschreibung als Text mit. Eine einzelne Abbildung lässt sich mit der nächsten Frage als Bild mitschicken. Der Chip zeigt Seiten und Tokens; ist ein Dokument länger als gut ein Drittel des Kontexts, kommt nur der Anfang mit, und das Modell liest den Rest mit `search_files`/`read_file` nach.
- **Code-Blöcke** stehen in einem eigenen Textfeld, das beim Streamen nur anhängt; die Antwort liest den Strom abseits des Main Threads (`StreamRound`), sodass sie auch bei langem Code mit dem Modell Schritt hält.
- **Code-Formatierung**: HTML (samt CSS und JavaScript darin), CSS, JavaScript, Python, Markdown und SQL sind in Code-Blöcken eingefärbt, schon während das Modell schreibt. Ist der Block fertig, bekommen HTML, CSS, JavaScript, Python und Markdown ihre Einzüge; geändert werden nur Leerzeichen, Zeilenumbrüche und die Striche von Tabellenlinien. „Original“ im Kopf des Blocks zeigt den Code, wie das Modell ihn geschrieben hat; kopiert wird, was zu sehen ist. Das gilt überall, wo Antworten und Berichte stehen (Chat, Mini-Chat, Suchleiste, Writer-Assistent, Rechercherista, Podcast). In Writer und Presenter formatiert ⌥⇧⌘F den Code-Block; der Reiter „Code“ und der Power-Zugriff zeigen die Farben.
- **Code ausführen** (Play-Knopf im Kopf des Blocks; in Writer und Presenter im Code-Menü und im Kontextmenü): HTML öffnet im Browser, Markdown als fertiges Dokument in einem eigenen Fenster, Python läuft in einem Terminal-Fenster mit dem `python3` der eigenen Shell. Nach dem Programm geht dort eine Shell weiter, das Fenster bleibt also offen; Ctrl-C beendet nur das Programm. Welcher Browser, steht in den Einstellungen unter „Code-Blöcke“ (sonst der Standardbrowser). Vor Python fragt die App, bis man „Nicht mehr fragen“ wählt. Solange das Modell am Block schreibt, ist der Knopf aus. Agenten und Modelle können nichts davon auslösen: Es gibt keine Action dafür.
- **Gesprächsmodus**: Diktat (Apple SpeechTranscriber) und Sprachausgabe (Qwen TTS) im Wechsel, in einem eigenen Fenster neben dem Hauptfenster.

```mermaid
sequenceDiagram
    participant N as Nutzer
    participant A as AppModel
    participant T as Thalamus
    participant L as LM Studio / Kapitsa
    N->>A: Nachricht senden
    opt Persona mit Gedächtnis
        A->>T: Eindruck bilden (Kategorie, Gefühle, Schlagworte)
        T->>L: neutraler Prompt, JSON-Schema
        L-->>T: Eindruck
        T-->>A: passende Erinnerungen
    end
    opt Grounding
        A->>L: Suchbegriffe, Auswahl der Quellen
        A->>A: Wikipedia, Websuche, Seiten lesen
    end
    A->>L: System-Prompt + Skills + Verlauf mit Anhängen (+ Werkzeuge)
    loop Stream
        L-->>A: Token, Denkteil, Tool-Call-Stücke
        opt Werkzeug
            A->>A: Websuche / Wikipedia
            A->>L: Ergebnis als Tool-Nachricht
        end
    end
    A-->>N: Antwort, Kontextanzeige
```

## Mini-Chat und „Bildschirm betrachten“

Ein Chat lässt sich in einem eigenen, schmalen Fenster öffnen (400 pt wie der Power-Zugriff): über das Bild-im-Bild-Symbol in der Titelleiste des Chats, „Im Mini-Chat öffnen“ im Kontextmenü der Seitenleiste, **Neuer Mini-Chat** im Neu-Menü oder ⇧⌘M. Das Fenster ist unabhängig vom Hauptfenster: eigener Chat, eigenes Eingabefeld, eigenes Senden – im Hauptfenster kann man derweil weiterarbeiten. Die Stecknadel hält es vor allen Fenstern, auch vor anderen Apps. Oben steht der Titel des Chats (daran lässt sich das Fenster ziehen); daneben startet man einen neuen Chat oder öffnet ihn im Hauptfenster. Andere Chats holt man über die Seitenleiste ins Mini-Fenster. Solange das Mini-Fenster vorne ist, wirken Stoppen (⌘.), Neu generieren, Denkmodus, Bilder anhängen und Diktieren auf seinen Chat.

**Bildschirm betrachten** (⇧⌘B oder der Knopf im Mini-Chat) nimmt den Bildschirm auf, auf dem der Mini-Chat steht – ohne das Mini-Fenster und ohne Mauszeiger – und hängt das Bild an die nächste Nachricht (höchstens 1600 Pixel, wie alle Bilder). Modelle mit Bildverständnis (Gemma 4, Qwen 3.5) sehen dann, woran man arbeitet. Bei mehreren Bildschirmen wählt ein Rechtsklick den Bildschirm. Die Aufnahme läuft über ScreenCaptureKit und braucht die Erlaubnis „Bildschirm- & Systemaudioaufnahme“ in den Systemeinstellungen; die App ist ad hoc signiert, darum vergisst macOS diese Erlaubnis nach jedem Neubau.

```mermaid
sequenceDiagram
    participant N as Nutzer
    participant M as Mini-Chat
    participant S as ScreenCaptureKit
    participant L as LM Studio / Kapitsa
    N->>M: Bildschirm betrachten
    M->>S: Bildschirm ohne Mini-Fenster
    S-->>M: Bild (≤ 1600 px)
    M->>M: als Anhang an die Nachricht
    N->>M: Frage dazu, senden
    M->>L: Verlauf + Bild (image_url)
    L-->>M: Antwort (gestreamt)
```

## Menüleiste und Suchleiste

Ein Symbol in der Menüleiste (Zauberstab) startet ohne Umweg über das Fenster: Suchleiste, neuer Chat, neues Dokument, Präsentation (neu oder eine der zuletzt bearbeiteten), Zitat erfassen, Stories Studio, Mini-Chat, Gespräch und Bildschirmfoto in den Mini-Chat. Die App läuft weiter, wenn das letzte Fenster geschlossen ist; beendet wird sie über das Symbol oder ⌘Q.

Die **Suchleiste** erscheint mit ⌥ Leertaste vor jeder App, wie Spotlight, ohne LLM Designer nach vorne zu holen. Darin chattet man oder gibt einen Auftrag („Erstelle eine Präsentation über …“), getippt oder diktiert (Mikrofon im Feld). Hinter dem Feld wandert sanft etwas Farbe, während das Modell arbeitet etwas heller und schneller, dazu ein feines Licht an der Unterkante. Das bewegt Core Animation im Render-Server (`AuroraView`), die App rechnet dafür nichts; mit „Bewegung reduzieren“ steht es still. Am freien Rand und an der Fußzeile lässt sich die Leiste verschieben, sie öffnet dann dort wieder, solange die App läuft. Escape oder ein Klick daneben schließt sie; Antworten und Aufträge laufen weiter und stehen beim nächsten Öffnen da. Nach zehn Minuten ohne Benutzung beginnt sie mit einem neuen Chat, der Besen (⌘N) leert sie jederzeit; ⌘O öffnet den Chat im Hauptfenster. Ihre Chats stehen wie alle anderen in der Seitenleiste.

Die Chats der Suchleiste dürfen alles ohne Rückfrage („Auch Löschen und Export erlauben“), dazu Web und Wikipedia. Was die Sicherheitsregel verlangt, fragt trotzdem: private Daten, und Änderungen oder Export, nachdem der Lauf fremde Inhalte gelesen hat. Mitgeschickt werden nur die Werkzeuggruppen, die der Auftrag nennt (`QuickBarTools`: Dokument, Präsentation, Quelle, Roman …; „erstelle“ ohne Ziel heißt Writer). Alle Gruppen zusammen sind rund 60 Beschreibungen, die ein 9B-Modell auf diesem Mac über eine Minute lesen würde, auch vor „Hallo“. Gruppen, die eine spätere Frage nennt, kommen dazu und bleiben. Der Chat bekommt mindestens 32K Kontext.

Tastenkürzel und Ein/Aus stehen in den Einstellungen unter „Suchleiste“ und liegen in der Bibliothek. Das Kürzel ist ein Carbon-Hotkey (`GlobalHotKey`): keine Bedienungshilfen-Erlaubnis nötig, aber ⌘, ⌥ oder ⌃ müssen dabei sein. Ist die Kombination schon von einer anderen App belegt, sagen es die Einstellungen.

## Personas und Gedächtnis (Thalamus)

Eine Persona hat Profilbild, Beschreibung und eigene Dateien. Mit eingeschaltetem **Thalamus** ordnet ein neutraler Modellaufruf jede Nachricht ein (Kategorie, bis zu drei Gefühle je Seite mit Stärke, Merkwürdigkeit). Wenn der Chat ruht, werden die Eindrücke pro Kategorie zu **Erinnerungen** und einem **Profil** verdichtet; passende Erinnerungen fließen in spätere Antworten ein.

Jede Erinnerung hat ein **Symbol**, das zu ihrem Thema passt (Studium → Doktorhut, Roman → Bücher, Gesundheit → Arzttasche …); ein Klick darauf wählt ein anderes. Unter dem Inhalt lässt sich jede Erinnerung **kontextualisieren**: ein eigenes Feld für deine Worte, etwa „Diese Erinnerung behandelt meinen Roman und ist fiktiv“. Die Persona liest den Kontext immer zusammen mit der Erinnerung („Dazu hat dein Gegenüber angemerkt: …“), und die Verdichtung sieht ihn auch und behält ihn.

```mermaid
flowchart LR
    M["Nachricht"] --> E["Eindruck<br/>(Kurzzeit)"]
    E -->|"Chat ruht / 30 min / Start"| V["Verdichtung<br/>pro Kategorie"]
    V --> R["Erinnerungen<br/>(Themen, Gefühlsverlauf)"]
    V --> PF["Profil<br/>(feste Fakten)"]
    V -->|"Belangloses"| X["vergessen"]
    R & PF -->|"Schlagworte passen"| P["Prompt der Persona"]
```

## Writer Studio

Ein WYSIWYG-Textverarbeitungsprogramm auf Markdown-Basis:

- Formatierung: Schriften, Größen, Farben, fett/kursiv/unterstrichen/durchgestrichen, hoch- und tiefgestellt, Code, Ausrichtung, Einzüge, Zeilenabstand.
- Struktur: Kapitel, Überschriften, Listen, Zitate, Trennlinien, Seitenumbrüche, Inhaltsverzeichnis (formal oder dynamisch von der KI), Lesezeichen, Kommentare, Fußnoten (⌥⌘F; im Editor eine hochgestellte Nummer, im PDF unten auf der Seite).
- Objekte: Bilder (auch von Draw Things generiert), Tabellen mit **Formeln** (SUMME, MITTELWERT …), Sortieren und Diagrammen, Formeleditor mit Plots (Python/matplotlib), Zeichnungen, Mermaid-Diagramme, Kästen (Definition, Merksatz …) mit Textumfluss, zweispaltige Abschnitte, Code mit Hervorhebung und Flussdiagrammen (Python/SQL).
- Seitenformate DIN A4, Taschenbuch, Normseite, eigene Formate, Kopf- und Fußzeilen.
- **Leere Dokumente, in die die KI schreibt, bleiben**: Ein neues Dokument, das man leer verlässt, verschwindet sonst wieder. Schreibt aber eine KI hinein (Writer-Assistent, eine Präsentation entsteht, ein Agent über `writer.ai.*`), bleibt es als „Unbenanntes Dokument“ bzw. „Unbenannte Präsentation“ und bekommt ihren Text. Schreibt der Writer-Assistent am Ende des Textes oder einer Folie, während man das Dokument verlässt, kommt sein Text dort hinein; mitten im Text geht er verloren, weil er dort keinen sicheren Platz hat.
- **KI im Dokument**: eine Eingabeleiste mit eigenem KI-Cursor (schreiben, umformulieren, ausformulieren, Fragen beantworten), Rechtschreib- und Plausibilitätsprüfung, Inhaltsanalyse mit Mermaid-Diagrammen. Der **KI-Cursor** ist unsichtbar, bis die KI schreibt; dann erscheint er und verschwindet am Ende wieder. Im Kontextmenü („KI-Cursor zeigen“, „KI-Cursor hierher setzen“) oder im Cursor-Chip der Leiste macht man ihn sichtbar und setzt ihn; sobald man selbst wieder tippt, verschwindet er (Pfeiltasten und Kurzbefehle lassen ihn stehen). Dasselbe gilt auf den Folien im Presenter Studio.
- Audio: Diktat ins Dokument, Vorlesen mit Hervorhebung.
- Export: PDF (über LaTeX/Tectonic), `.tex`, Markdown, Drucken.
- **Code-Ansicht** (Reiter „Code“): das Markdown des Dokuments zum Bearbeiten (Änderungen gehen direkt ins Dokument) und das LaTeX des PDFs mit Vorschau. Das LaTeX lässt sich von Hand korrigieren und setzen (⌘↩); diese Änderungen gelten nur für das so gesicherte PDF, das Dokument bleibt, wie es ist. Meldet LaTeX einen Fehler, springt ein Knopf zur Zeile.

## Presenter Studio

Präsentationen sind Dokumente einer eigenen Art: jede Folie hat Text (derselbe Editor wie Writer), eine Rolle (Titel-, Kapitel-, Inhaltsfolie), einen Hintergrund (17 CSS-Designs, Farbe, Verlauf, Draw-Things-Bild) und eine Moderatorenkarte.

- **Alles aus Writer**: hoch-/tiefgestellt, durchgestrichen, Code im Text, Tabellen mit Formeln (die Formelleiste steht über der Folie), Diagramme, Zeichnungen, Mermaid, Formeln, Zitate.
- **Frei verschiebbar**: Bilder, **Textfelder**, **Kästen**, **Tabellen**, **Code** und Abbildungen liegen als eigene Elemente auf der Folie. Ein Klick wählt, Ziehen verschiebt (mit Einrasten an Mitte und Rändern), die Ecken ändern die Größe, ein **Doppelklick öffnet ein Textfeld zum Schreiben** – der Editor wandert dann in das Feld, die Werkzeugleiste wirkt dort. Esc kehrt zum Folientext zurück. Jedes Element kann den Text umfließen lassen, davor oder dahinter liegen.
- **Textbox** (Symbol in der Werkzeugleiste, Einfügen → „Textbox auf der Folie“, ⌥⌘T): ein freies Textfeld, sofort zum Schreiben offen, mit der Maus verschieb- und skalierbar.
- **Leere Folie** (Pfeil neben „+ Folie“ oder Kontextmenü der Folienliste): ohne Hinweis „Folientitel“, für Bilder und freie Elemente. Auf einer leeren Folie nimmt Löschen (⌫) den Hinweis weg; das Kontextmenü holt ihn zurück. Präsentation, PDF und Folienliste zeigen den Hinweis nie.
- **Bilder** lassen sich **beschneiden** (Zuschneide-Symbol: je Seite oder Format 1:1, 4:3, 3:2, 16:9, 3:4 aus der Mitte; die Datei bleibt ganz) und bekommen einen **Rahmen** (dünn, mittel, dick; weiß, schwarz, grau, gold, blau) und einen **Schlagschatten**.
- Auch der **Textbereich der Folie** selbst lässt sich verschieben und in der Größe ändern („Frei platzieren → Textbereich der Folie verschieben“).
- „Markierung als Textfeld herauslösen“ nimmt markierten Text aus der Folie und legt ihn als freies Feld ab.
- Die KI erstellt ganze Präsentationen aus einer Anweisung, schreibt Moderatorenkarten und trägt vor (Vollbild auf dem zweiten Bildschirm, Vorlesen, automatisches Weiterschalten).
- **Vortrag hält sauber an**: Stoppst du das Vorlesen (Stopp-Knopf, esc) oder beginnt eine andere Stimme, bleibt der Vortrag auf der Folie stehen, statt weiterzuschalten. Wird die Präsentation gelöscht, endet der Vortrag samt Vollbild. Menüleiste und Dock kommen nach dem Vollbild immer zurück, auch wenn er zweimal gestartet wurde. Ein Design, das sich nicht zeichnen lässt, hält weder andere Folien noch den PDF-Export auf (das PDF sagt dann Bescheid).
- **Was du schreibst, bleibt**: Während die KI Folien erstellt, kannst du weiterarbeiten. Eine Folie, auf der du schon schreibst, füllt sie nicht mehr; hast du die leere Präsentation inzwischen begonnen, kommen ihre Folien hinten dazu. „Rückgängig“ nimmt nur die Folien der KI heraus, deine eigenen bleiben, und ⌘Z holt die der KI zurück.
- **Die KI-Leiste** liest ganze Wörter: „Erstelle eine Präsentation über …“, „zehn Folien zu …“, „Schreib Moderatorenkarten“ und „Trag sie vor“ wirken auf die ganze Präsentation, „… für diese Folie“ nur auf die offene. Sätze über den Folientext („kürzer, wie in einer Präsentation über …“, „präsentierbarer“) und Fragen („Wie erstellt man …?“) bleiben auf der Folie; die Leiste zeigt vor dem Senden, was passiert.
- **⌘Z** nimmt Folie anlegen, löschen, duplizieren, verschieben, die Art der Folie und Hintergründe zurück, auch nach einem Wechsel zu einer anderen Folie. Erst ein anderes Dokument beginnt einen neuen Verlauf.
- **Moderatorenkarten** schreibt die KI der Reihe nach; „Abbrechen“ stoppt alle, auch die wartenden. Beim Vortrag kommt die gerade nötige Karte zuerst. Eine Karte, die du währenddessen änderst, überschreibt sie nicht. Schreibt sie eine vorhandene Karte neu, holt **Vorherige Karte** (oder ⌘Z) die alte zurück; das Menü der Karte tut es für alle Folien.
- **Text passt auf die Folie**: Läuft der Text über, zeigt der Editor einen Hinweis. Agenten erfahren es im Ergebnis jeder Folien-Action (`fit`), `presenter.slides.checkFit` prüft eine ganze Präsentation, `splitOverflow` bzw. `presenter.slide.split` verteilen die Punkte auf Folgefolien „(Forts.)“; was vor der Liste steht, bleibt auf der ersten Folie, was danach kommt, wandert auf die letzte, Unterpunkte bleiben bei ihrem Punkt und die Folgefolien behalten den Hintergrund. Die eigene Folienerzeugung teilt überlaufende Folien selbst.
- Export als PDF (Text bleibt Text, Bilder und Textfelder liegen übereinander wie am Bildschirm; erst kommt der Speicherort, dann zählt die Titelleiste die Folien mit, ✕ bricht ab) und Handout. Beim Ausformulieren schreibt die KI jeden Abschnitt dort, wo er steht; hast du seine Punkte schon geändert, bleibt er, wie er ist.

```mermaid
flowchart TB
    subgraph Folie["Folie (720 × 405 pt)"]
        BG["Hintergrund<br/>Design · Farbe · Verlauf · Bild"]
        H["Elemente dahinter"]
        T["Textbereich der Folie<br/>(Writer-Editor)"]
        V["Elemente davor / umflossen<br/>Bilder · Textfelder · Kästen · Tabellen · Code"]
    end
    BG --> H --> T --> V
    V -. "umfließen" .-> T
```

## Citation Studio

Ein persönliches Citavi: **Quellen** (Bücher, Artikel, Webseiten …) mit Zitierschlüssel und **Wissensbausteine** (wörtliche Zitate, Paraphrasen, Seiten, Schlagworte, Verknüpfungen), in Gruppen und Ordnern. Import über DOI (Crossref), ISBN (DNB, Open Library, Google Books), arXiv und Webseiten-Metadaten, mit Dublettenprüfung. In Writer und Presenter werden Zitate als Pillen eingefügt (`[@schluessel, S. 12]`); das Literaturverzeichnis entsteht automatisch im Stil APA 7 (deutsch).

## Stories Studio

Romanwelten mit Büchern → Akten → Kapiteln → Abschnitten. Jeder Teil beschreibt **Was / Mit wem / Wo / Warum / Wozu**. Die Welt verwaltet Figuren (ausführliches Profil, Szenenbuch), Orte (verschachtelt), Events (Ursachenketten, Folgen, Wissen), Reasons (Argumente mit Annahmen und Prämissen) und Purposes (literarische Funktion, Setup/Payoff). Jede Ebene hat eine Zeitleiste im Gantt-Stil.

Dazu kommen **Spezies** (Wesen der Welt: Gestalt, Fähigkeiten und Schwächen, Lebensraum mit verknüpften Orten, Kultur; Figuren gehören einer Spezies an) und **Fakten** (einfache Notizen mit Schlagworten, Bildern, Quelle und Verknüpfungen zu Figuren, Spezies, Orten und Events; die Liste durchsucht Titel, Text und Quelle; Schlagworte werden in einem Dropdown mit Mehrfachauswahl angekreuzt – auf der Faktseite zum Vergeben und Anlegen, in der Liste zum Filtern). Figuren haben einen Tab **Videocards** für kurze Videos, die in der Karte abspielen. Die Romanwelt und jedes Buch, jeder Akt, jedes Kapitel und jeder Abschnitt haben eine **Galerie**: Bilder mit kurzer Beschreibung, groß ansehbar mit Pfeiltasten. Unter „Dazugehörige Dokumente“ verknüpft man Writer-Dokumente und Präsentationen mit der Welt oder einem Teil (Recherche, Entwürfe, ein Vortrag); ein Klick öffnet sie, die Dokumente bleiben in ihren Ordnern.

Getippter Text geht zuerst in einen Entwurf und erst nach einer kurzen Pause (350 ms) in die Romanwelt; so muss das Studio nicht bei jedem Tastendruck neu gezeichnet werden. Gespeichert wird im Hintergrund. Die Textfelder wachsen mit dem Text (ohne Obergrenze, die Seite scrollt); Return beginnt eine neue Zeile, in Namen und Titeln beendet es die Eingabe; Tab springt ins nächste Feld. Kopf und Tabs einer Figur bleiben beim Scrollen stehen.

## Notes

Ein **Note** ist eine ToDo-Liste mit Titel, einer Fortschrittsanzeige und freiem Notiztext. ToDos haben beliebig tiefe **Unter-ToDos**, die sich ein- und ausklappen lassen. Der Kreis vor einem ToDo hakt es ab; ein ToDo mit Unter-ToDos zeigt im Kreis, wie weit sie sind, und ist erledigt, wenn alle erledigt sind. Gelöscht wird über das Papierkorb-Symbol oder das Kontextmenü, ⌘Z holt es zurück.

- **Tastatur wie in einem Outliner**: Return legt das nächste ToDo an (teilt den Text an der Schreibmarke), Tab rückt ein (Unter-ToDo), ⇧Tab rückt aus, ⌫ in einer leeren Zeile löscht sie, ↑/↓ wechseln die Zeile. Mehrere eingefügte Zeilen werden mehrere ToDos.
- **Verknüpfte Dokumente**: Ein ToDo („Konzept ausarbeiten“) verknüpft Writer-Dokumente und Präsentationen; das Ketten-Symbol sucht ein vorhandenes oder legt ein neues mit dem Namen des ToDos an. Ein Klick auf die Kapsel öffnet es.
- **Zwölf Fortschrittsanzeigen**, wählbar mit einem Klick auf die Anzeige: Balken, Ringe (einer je Hauptaufgabe), Glas (füllt sich, mit Strohhalm bei 100 %), Pflanze (wächst und blüht), Rakete (von der Erde zum Mond), Gipfel, Akku, Mond (Neumond bis Vollmond), Pizza, Schnecke (kriecht zum Salat), Tacho und Pixel (Ladebalken wie 1989). Ist alles erledigt, gibt es kurz Konfetti. Neue Notes nehmen die zuletzt gewählte Anzeige.

**Wo Notes erscheinen:**

| Ort | Was | Erkennbar an |
|---|---|---|
| Seitenleiste | jedes Note neben Chats und Dokumenten, in Ordnern und in der Suche; der Ring rechts zeigt den Stand | Notes-Symbol in der Zeile |
| Notes (Studio) | das in der Seitenleiste gewählte Note; ohne Auswahl alle Notes, gruppiert: Allgemein, Zu Dokumenten, Zu Romanwelten | Neu-Menü und Menüleiste |
| Writer, Presenter: Checklisten-Symbol in der Titelleiste | **nur die Notes dieses Dokuments**, rechts im Panel; ein kleiner Ring am Symbol zeigt ihren Stand | Pin und „Gehört zu diesem Dokument“ im Kopf |
| Stories Studio: Karte „Notes“ bei der Welt und jedem Buch, Akt, Kapitel, Abschnitt | **nur die Notes dieses Teils**, zum Aufklappen | Karte im Teil |
| Power-Zugriff, Modul „Notes“ | **alle Notes**, die des offenen Dokuments oben | Blitz und „Alle Notes“ |

Ein Note gehört dem Dokument, in dessen Panel es angelegt wurde; „Vorhandenes Note verknüpfen“ ordnet ein bestehendes zu, das Pin-Symbol mit Strich löst es wieder. Im Studio zeigt „Gehört zu“ alle Zuordnungen.

## Projekte

Ein **Projekt** ist ein Dashboard für ein Vorhaben: Es verknüpft Chats, Dokumente, Präsentationen, Notes und Romanwelten (auch einzelne Teile und Figuren, Orte …), ohne sie zu verschieben. In der Seitenleiste steht über den Ordnern die Kategorie **Collections** mit jedem Projekt, seinem eigenen Symbol in seiner Farbe und einem kleinen Fortschrittsring. Ein Chat oder Dokument, das man aus der Liste auf ein Projekt zieht, wird verknüpft und bleibt an seinem Platz. Ein neues Projekt (Plus in der Kategorie, Neu-Menü) beginnt mit einer Startseite.

Das Projekt hat zwei Reiter:

**Projektseite.** Kopf mit Symbol, Titel und Untertitel in der Schrift der Seite, Status, nächstem Meilenstein und Gesamtfortschritt. Darunter **Bausteine auf einem Raster mit 12 Spalten**. Unter „Gestalten“ fügt man Bausteine hinzu, zieht sie am Griff an einen anderen Platz und an der Ecke größer oder kleiner; was im Weg ist, rückt nach unten, und nichts überlappt. In schmalen Fenstern stehen die Bausteine untereinander. Die Seite hat eine Schrift, eine Akzentfarbe und einen Hintergrund (Schlicht, Papier, Farbverlauf, Punktraster, Blaupause); jeder Text-Baustein hat eigene Schrift, Größe, Farbe, fett, kursiv und Ausrichtung.

| Baustein | Zeigt |
|---|---|
| Text | Überschrift oder Absatz, frei formatiert |
| Fortschritt | Aufgaben, Akzeptanzkriterien, ToDos, Meilensteine oder alles zusammen als Bild: die zwölf Anzeigen von Notes und vier eigene – **Reise** (ein Weg durch die Meilensteine), **Sternbild** (jede Aufgabe ein Stern, erledigte leuchten und verbinden sich), **Sanduhr**, **Skyline** (die Fenster einer Stadt gehen an) |
| ToDo-Liste | eine der ToDo-Listen des Projekts (unabhängig von Notes), mit Fälligkeit und Verknüpfung je ToDo |
| Meilensteine | Termine auf einer Zeitleiste mit „heute“; ein Klick bearbeitet, hakt ab, färbt |
| Diagramm | **Gantt** (Aufgaben mit Terminen und Meilensteine, Abschnitte zwischen Meilensteinen oder eigene Zeilen), **Kreis** und **Balken** (Aufgaben je Spalte, Priorität, Etikett, ToDos offen/erledigt oder eigene Werte), **Verlauf** (Erledigtes gegen alles, Tag für Tag), **Ablauf** (die Spalten des Boards als Fluss oder eigene Schritte mit Entscheidungen) |
| Verknüpfungen | alles Verknüpfte als Kacheln; ein Klick öffnet, Gelöschtes ist markiert |
| Kennzahl | eine große Zahl: offene Aufgaben, erledigte, mit Hindernis, ToDos, Meilensteine, Tage bis zum nächsten Meilenstein oder eine eigene |
| Countdown | Tage bis zum nächsten Meilenstein oder einem Datum, im Ring |
| Haftnotiz | ein farbiger Zettel in Handschrift |
| Hindernisse | was die Aufgaben aufhält, mit Lösung; ein Klick hakt ab |
| Aufgaben-Überblick | die Spalten des Boards in klein |

**Aufgaben.** Ein **Kanban-Board** mit eigenen Spalten (anlegen, umbenennen, färben, verschieben, löschen; „gilt als erledigt“; WIP-Limit, das rot wird, wenn es überschritten ist). Karten zieht man zwischen und innerhalb der Spalten. Eine Karte zeigt Etiketten, Priorität, Fälligkeit, erfüllte Akzeptanzkriterien und Hindernisse. Ein Klick öffnet sie rechts: Titel, Spalte, Priorität, Start und Fälligkeit, Etiketten, Beschreibung, **Akzeptanzkriterien** („Woran erkennst du, dass die Aufgabe abgenommen werden kann?“, abhakbar), **Hindernisse** („Gibt es Hürden, und wie lassen sie sich beheben?“, mit Lösung, als behoben markierbar) und Verknüpfungen zu Chats, Dokumenten, Präsentationen, Notes und Stories-Elementen. Sind alle Kriterien erfüllt, bietet die Karte **„Abnehmen“** an und schiebt sie in die erledigte Spalte.

**Zuordnen aus den Studios.** Writer und Presenter haben in der Titelleiste das Projekt-Symbol (mit der Zahl der Projekte): Dort ordnet man das Dokument einem Projekt oder einer Aufgabe zu, legt eine neue Aufgabe dafür an oder ein neues Projekt damit. Dasselbe gibt es in Notes für das offene Note und im Stories Studio als Karte „Projekte“ bei der Welt, jedem Teil und jedem Element.

Alles lässt sich mit ⌘Z zurücknehmen. Projekte erreicht man auch im Power-Zugriff und über Actions.

## PodcastStudio

Ein **Podcast** ist ein Gespräch über eine Frage („Was ist Predictive Coding, und ist das ein zeitgemäßes Paradigma?“), 5, 10 oder 15 Minuten lang. Das Modell recherchiert, schreibt das Gespräch, und Qwen TTS spricht es mit einer Stimme je Person; heraus kommt eine M4A-Datei zum Anhören in der App oder zum Exportieren.

- **Teilnehmer**: eine Moderation und Diskutant:innen, jede Person mit Namen (die anderen sprechen sie damit an), Beschreibung (Biologin, Physiker, Taxifahrer …), Stimme aus der Liste von Qwen TTS und Standpunkt. „KI schlägt vor“ leitet eine Runde mit unterschiedlichen Standpunkten aus der Frage ab.
- **Referenzen**: Chats, Dokumente, Präsentationen, Romanwelten oder ihre Teile, auf die sich das Gespräch stützt. Writer, Presenter und Stories Studio haben dafür einen Knopf „Podcast daraus erzeugen“ in der Titelleiste (Stories: der offene Teil oder die ganze Welt), Chats einen Eintrag im Menü der Seitenleiste.
- **Erzeugen** läuft im Hintergrund: erst die **Recherche** (das Modell schlägt mit Denkmodus mehrmals in Wikipedia und im Web nach und schreibt ein Faktenblatt mit Quellen), dann **Gliederung und Skript** passend zur Länge (etwa 140 Wörter pro Minute), dann die **Sprachaufnahme** Zeile für Zeile. Es läuft immer ein Podcast; weitere warten. Jeder Podcast steht mit eigenem Symbol in der Seitenleiste, mit einem Ring für den Fortschritt, einer Uhr, wenn er wartet, und seiner Länge, wenn er fertig ist.
- **Anhören**: Abspielen, 15 Sekunden vor und zurück, Tempo; das Skript zeigt die laufende Zeile und läuft mit („Mitlaufen“ lässt sich ausschalten), ein Klick auf eine Zeit springt dorthin. **Exportieren …** speichert die M4A-Datei.
- **Nacharbeiten**: Ein Doppelklick bearbeitet eine Zeile, das Menü daneben gibt sie einer anderen Person oder löscht sie. „Audio aktualisieren“ spricht nur die geänderten Zeilen neu. „Neu erzeugen“ bietet alles neu, ein neues Skript auf derselben Recherche oder alle Zeilen neu gesprochen.
- **Sprachmodell**: Vorgabe ist das kleine Qwen-TTS-Modell; das große klingt natürlicher, erzeugte aber in längeren Aufnahmen gelegentlich Rauschen.
- **Denkmodus**: an (Vorgabe) denkt das Modell vor Recherche, Gliederung und Skript nach – gründlicher, aber langsamer. Aus geht es mit Kapitsa und Gemma; Qwen in LM Studio denkt immer.
- **Ton**: ein Regler in fünf Stufen von *sachlich* über *lebhaft*, *kontrovers* und *polemisch* bis *hitzig*. Hitzig klingt wie die Fernsehdebatten der 70er und 80er (etwa Alice Schwarzer gegen Esther Vilar): Man fällt sich ins Wort, wird persönlich, beschimpft und beleidigt sich, die Moderation schlichtet vergeblich. Die Beleidigungen gelten der Person, nicht Gruppen; Drohungen gibt es keine.
- **Eigene Quellen**: Webadressen und PDFs (das PDF wird in den Podcast kopiert). Das Modell liest sie zuerst; mit **„Nur aus diesen Quellen“** sucht es gar nicht im Web oder in Wikipedia, und Faktenblatt und Gespräch halten sich allein an sie.
- **Als Writer-Dokument** (über dem Skript und im Menü der Seitenleiste): ein neues Dokument mit Frage, Teilnehmern, dem Gespräch Zeile für Zeile, Faktenblatt und Quellen, im Ordner des Podcasts.

## Data Studio

**Datenblöcke** sammeln Angaben unter einem Namen, den man selbst wählt: „Absender“, „User 1“, „Finanzamt“, „Bank“. Jeder Block hat ein **Kürzel** (`absender`) und Felder mit eigenem Kürzel (`strasse`), Namen, Art (Text, mehrzeilig, Datum, Zahl, E-Mail, Telefon, Link) und Wert. Neue Blöcke beginnen mit den Feldern einer **Struktur** (Person, Firma/Behörde, Anschrift, Kontakt, Bankverbindung, frei); Felder kommen per „+ Feld“ dazu, lassen sich umbenennen, umsortieren (ziehen) und löschen. Die **Tabellenansicht** zeigt alle Blöcke einer Gruppe als Zeilen und ihre Felder als Spalten – wie eine kleine Datenbank.

- **Platzhalter**: `{{absender.strasse}}` setzt ein Feld ein, `{{absender}}` den ganzen Block in seiner **Darstellung** (`{vorname} {nachname}\n{strasse}\n{plz} {ort}`; leere Zeilen fallen weg), `{{heute}}` das Datum („12. November 2026“; `{{heute.kurz}}`, `{{heute.iso}}`, `{{heute.jahr}}`).
- **Writer und Presenter** zeigen ein Feld als Objekt mit dem aktuellen Wert (leicht getönt, gepunktet unterstrichen, dazu ein schmaler Strich am linken Rand der Zeile, damit man Felder beim Überfliegen findet); gespeichert wird der Platzhalter. Einsetzen mit **⌥⌘D**, „/daten“ oder dem Kontextmenü; Doppelklick wählt ein anderes Feld, das Kontextmenü zeigt den Block in Data Studio oder setzt den Wert als festen Text ein. Ändert man den Block, ändert sich jedes Dokument sofort mit. Export, Druck und Markdown setzen die Werte ein.
- **Notes, Projektseiten und Stories** zeigen in ihren Textfeldern die Werte, solange man nicht darin tippt; ein Klick bringt die Platzhalter zurück, an derselben Stelle.
- **Kürzel ändern** schreibt auf Wunsch alle Dokumente, Präsentationen, Notes, Projekte und Vorlagen mit um. „Verwendet in“ zeigt, wo ein Block steht.
- **Vorlagen**: mitgeliefert sind **Brief (DIN 5008)** (Absender, Rücksendeangabe, Anschriftfeld, Datum rechts, Betreff, Gruß) und **Lebenslauf (tabellarisch)** (persönliche Daten, Berufserfahrung und Ausbildung neueste zuerst, Kenntnisse, Ort und Datum) sowie die Masterfolie **Master: Klar**. Eine Vorlage nennt **Rollen** (`absender`, `empfaenger`, `person`); beim Erstellen wählt man für jede Rolle einen Datenblock (oder legt einen an), und aus `{{absender.strasse}}` wird `{{user1.strasse}}` – verknüpft, nicht kopiert. Erstellen über „Neu → Aus Vorlage“, das Kontextmenü der Vorlage oder `data.template.use`. Mitgelieferte Vorlagen lassen sich als Kopie anpassen; „Neu → Aus „…““ macht aus dem zuletzt offenen Dokument eine eigene Vorlage.
- **Masterfolien** legen Logo (Ecke, Größe), Kopf- und Fußzeile (mit `{{titel}}`, `{{folie}}`, `{{folien}}` und Datenfeldern), Seitenzahlen, eine Linie und auf Wunsch ein Design fest. Eine Präsentation mit Master zeigt ihn auf jeder Folie (außer der Titelfolie, wenn nicht gewünscht) – im Editor, in den Vorschaubildern, beim Vorführen und im PDF. Der Master bleibt verknüpft: Ein neues Logo erscheint in allen Präsentationen.
- **Power-Zugriff „Data“**: alle Blöcke; Felder und ganze Blöcke lassen sich in Texte ziehen, Werte direkt ändern.

## Rechercherista

Ein **Forschungsauftrag** an das lokale Modell, gründlicher als die Websuche im Chat (eine Art Deep Research für Qwen 3.5 9B):

1. **Orientierung**: Das Modell schlägt die Begriffe bei Wikipedia nach (Treffer und Artikelanfang).
2. **Rückfrage**: Kann der Auftrag ganz verschiedene Dinge meinen (ein juristischer gegenüber einem kognitionswissenschaftlichen Begriff), fragt Rechercherista „Was meinst du?“ mit Optionen und einem Feld für eigene Worte. Wer den Fokus vorher einträgt, wird nicht gefragt.
3. **Plan**: drei, fünf oder sieben Teilfragen (Überblick, gründlich, sehr gründlich) – der **Fragenbaum**.
4. **Recherche je Teilfrage** in den gewählten Quellen: **Wikipedia**, **Websuche** (die besten Seiten werden gelesen), **arXiv** und **OpenAlex** (Fachartikel mit Abstracts und Zitationszahlen; es gehen nur Suchwörter hinaus). Das Modell fasst jede Teilfrage mit Belegen [n] zusammen.
5. **Lücken**: Bei „gründlich“ und „sehr gründlich“ sucht es danach Folgefragen (Lücken, Widersprüche, fehlende Belege) und recherchiert auch diese.
6. **Bericht**: Kurzfassung, Abschnitte, Einordnung und Widersprüche, offene Fragen; das Quellenverzeichnis schreibt die App selbst, damit jede Nummer auf eine echte Quelle zeigt.

Jede Recherche steht in der **Seitenleiste** neben Chats und Dokumenten, mit einem Ring, solange sie läuft, und einem Zeichen, wenn sie fertig ist oder auf deine Antwort wartet. Die Recherche läuft im Hintergrund (eine nach der anderen), jeder Schritt wird gespeichert; angehalten geht sie dort weiter. Unter **Quellen** nimmt man Quellen an oder verwirft sie und lässt dann den Bericht neu schreiben. Aus dem Bericht wird mit einem Klick ein **Writer-Dokument**, eine **Präsentation** (über „Präsentation aus Dokument“), ein **Podcast** (der Bericht als Material) oder Fachquellen mit DOI/arXiv-Nummer kommen nach **Citation Studio**. Im Chat startet der Rechtsklick „Recherche dazu starten“ (die markierte Stelle oder die Nachricht) eine Recherche und wechselt nach Rechercherista; mit den Chat-Werkzeugen „Rechercherista“ kann das Modell es selbst (`research.start`, mit Rückfrage an dich). Kommt der Auftrag aus einem Chat, der private Persona-Dateien gelesen hat, sucht die Recherche nur in Wikipedia.

## Learning Studio

Eine Bibliothek kann **mehrere Learning Studios** haben – etwa eines für das Studium und eines für Sprachen. Jedes steht in den Collections der Seitenleiste, hat Namen, Symbol und Farbe, einen eigenen Garten mit Disziplinen und Kursen, eigene Lerneinstellungen, Pausen und ein eigenes Studium. Die Actions und der Chat beziehen sich auf das geöffnete (`learning.studios.list`, `learning.studios.select`); einen Kurs finden sie in allen.

Die Startseite ist ein **Garten**: Jede **Disziplin** (Psychologie, Informatik …) ist ein Baum – Eiche, Kirschbaum, Ahorn, Birke, Kiefer oder Magnolie –, der vom Keimling zum großen Baum wächst. Blätter kommen mit gelernten Karten, **Blüten** mit regelmäßigem Lernen (Tage in Folge, Behaltensrate), **Früchte** mit abgeschlossenen Kursen und guten Abfragen. Der Himmel folgt der Tageszeit, die Bäume wiegen sich leicht. Unter dem Garten stehen die **Kurse** der gewählten Disziplin mit Fortschrittsring, Fälligen und Prüfungs-Countdown.

- **Studium** (einschalten in den Einstellungen unter „Learning Studio“ oder im Regler des Learning Studios; gilt je Bibliothek): Neben dem **Garten** steht oben der Tab **Studium** für **IU · Angewandte Künstliche Intelligenz (B.Sc.)** nach Studienablaufplan und Modulhandbuch FS-BAAKI-01 (Stand 25. September 2026). Beim ersten Einschalten werden die 23 Pflichtmodule als Kurse einer eigenen Disziplin angelegt – mit Code, ECTS, Prüfungsform, einer Beschreibung „Was zu tun ist“ und den Lektionen des Skripts samt Abschnitten. Drei Ansichten:
  - **Module**: Semester für Semester als Kurskarten wie im Garten, mit Code, ECTS, Prüfungsform und geplantem Monat. Freie Plätze der **Wahlpflichtbereiche A, B und C** (je zwei Module) bieten ihre Module zur Wahl; im **Bereich D** wird zwischen den sechs Modulen und dem Praktikum entschieden. Eine zurückgenommene Wahl lässt den Kurs mit allem Gelernten im Garten.
  - **Stundenplan**: die Woche von Montag bis Sonntag, 6 bis 24 Uhr. Ein Klick in eine freie Stunde legt einen Block an (Modul, was – Lernen, Live-Session, Tutorium … –, Tag, Uhrzeit). Rechts die geplanten Stunden gegen das Studienmodell (Vollzeit etwa 35 h pro Woche), Stunden je Modul und die Module, die der Monatsplan für jetzt vorsieht.
  - **Monatsplan**: ein Feld je Monat vom Beginn bis zum Ende des Studienmodells; Module werden per Ziehen verschoben, ein Klick öffnet den Kurs. Beim Einrichten und auf Wunsch („Nach Studienmodell verteilen“) bekommt jedes Modul den Monat, in dem es bei gleichmäßigem Tempo dran ist; ein späterer Beginn verschiebt den ganzen Plan.
  „Kurs aus PDF erstellen“ in einem Modul übernimmt die angelegten Lektionen: Seiten und Titel des Skripts kommen in die Lektion an derselben Stelle, nichts entsteht doppelt.
- **Kursstruktur**: Die Übersicht eines Kurses beginnt mit seinem Titel samt Credit Points und Prüfungsform („Statistik (5 CP, Klausur)“) und einer Zeile je **Lektion**. Rechts steht „fällig/gesamt“ ihrer Karten (3/14: drei sind jetzt abzufragen, 14 gibt es); ein Klick darauf lernt nur diese Lektion. Ein Klick auf die Zeile öffnet den **Abstract** und vier Wege in die Lektion: **Inhaltsanalyse** (Themen und wie sie zusammenhängen, als Mindmap und Ablauf – Writer Studios Analyse der Zusammenfassung), **verknüpfte Dokumente und Präsentationen** (Zusammenfassung, Präsentation mit „KI präsentiert“, eigene Verknüpfungen), **URLs und Ressourcen** (die Seiten im Skript, Links, YouTube, Texte, PDFs, Quellen) und der **KI-Test**. Lektionen, Credit Points und Prüfungsform stehen in den **Kurseinstellungen**.
- **Kurs aus PDF erstellen** (auch „Neuer Kurs aus PDF …“ im Plus-Menü): Die Gliederung kommt aus der PDF selbst – zuerst aus ihren Lesezeichen (Lektion → 1.1, 1.2 …), sonst aus Überschriften wie „LEKTION 2“ und „2.1 …“ –, ohne Modell. Das Blatt zeigt die gefundenen Lektionen zum Prüfen (Inhaltsverzeichnis, Einleitung und Anhang sind abgewählt; Titel und Seiten lassen sich ändern) und die Lernziele kommen aus dem Skript. Danach arbeitet das lokale Modell Lektion für Lektion im Hintergrund: Es liest jeden Abschnitt in Stücken von etwa 7 000 Zeichen und schreibt **Lernnotizen**; daraus entstehen die **ausführliche Zusammenfassung** (Writer-Dokument im Ordner des Kurses, mit Abstract), die **Karteikarten** je Abschnitt, die **Inhaltsanalyse** und eine **Präsentation mit Moderatorenkarten**, die die KI mit Qwen TTS vortragen kann. Jeder Schritt bleibt erhalten; angehalten geht es mit „Fortsetzen“ weiter. Mit Qwen 3.5 9B dauert ein Skript von 230 Seiten etwa zwei Stunden.
- **Test und Einschätzung durch KI**: 15 bis 40 Fragen (Vorgabe 20) über alle Abschnitte der Lektion, etwa zwei Drittel offen (Wissen, Verständnis, Anwendung mit Rechen- oder Fallaufgaben) und ein Drittel mit Auswahl. Die Fragen entstehen im Hintergrund, der Test beginnt nach den ersten drei. Wie in einer Prüfung kommt die Rückmeldung erst am Ende: Die KI bewertet die offenen Antworten nebenher, die App gibt die **Note** (A ab 90 %, B ab 80, C ab 70, D ab 60, E ab 50 – bestanden –, darunter F; teilweise richtig zählt halb), die KI schreibt ihre **Einschätzung** (Stand, Stärken, Lücken, was zu wiederholen ist). Dazu Prozent je Abschnitt, alle Fragen mit Musterantwort und „Lücken als Karteikarten“. Die Noten der Lektionen ergeben den **Stand im Kurs**.
- **Karteikarten**: anlegen (Vorder- und Rückseite, auf Wunsch in einer Lektion), viele aus Text („Frage ; Antwort“ je Zeile, auch Tab, „–“ oder „F: … / A: …“), zurückstellen, zurücksetzen. **Lernen**: Leertaste zeigt die Antwort, **1–4** bewerten (Nochmal, Schwer, Gut, Leicht); die Knöpfe zeigen, wann die Karte wiederkommt.
- **Algorithmus** (Regler oben rechts): **FSRS** (empfohlen; Stabilität und Schwierigkeit je Karte, die gewünschte **Behaltensrate** von 80 bis 97 % bestimmt die Abstände) oder **SM-2** wie Anki (Faktor je Karte, Startfaktor und Intervall-Faktor einstellbar). Lernschritte in Minuten, neue Karten und Wiederholungen pro Tag und Kurs, längstes Intervall.
- **Lernpause** (Pause-Knopf): für alles, eine Disziplin oder einen Kurs, ab heute oder geplant, mit Ende oder offen. Während der Pause kommen keine Karten; endet sie, rücken alle Karten, die danach fällig waren, um die Pausenlänge weiter – nach zwei Wochen Urlaub wartet kein Berg. Pausentage unterbrechen die Tage in Folge nicht.
- **Material**: PDFs, eine **Probeklausur**, Text, Links und **YouTube**-Adressen (sie öffnen im Browser), Quellen aus **Citation Studio**. Das Modell schreibt daraus einen **Lernzettel** (Writer-Dokument, mit dem Kurs verknüpft), erstellt **Karten** oder fragt ab.
- **Abfrage**: Das Modell stellt eine Prüfungsfrage zum Material (eine Probeklausur dient als Vorbild), prüft die Antwort (richtig, teilweise, falsch), erklärt, was fehlt, und zeigt eine Musterantwort; frühere Abfragen bleiben mit ihrem Ergebnis.
- **Übersicht**: Fällige, neue, junge und gefestigte Karten, Behaltensrate, Antworten der letzten 30 Tage und Fälligkeiten der nächsten 14 Tage als Diagramme.
- **Verknüpft**: eigene Dokumente, Präsentationen, Notes, Projekte und Chats gehören zum Kurs; neue lassen sich direkt für ihn anlegen.
- **Power-Zugriff „Lernen“**: alle Kurse mit Fälligen und eine Lernsitzung direkt neben dem Dokument; Text dorthin ziehen legt Karten an.
- **Chat**: Mit den Werkzeugen „Learning Studio“ kennt das Modell deinen Lernfortschritt (`learning.overview`, `learning.lesson.list`, `learning.test.list`), fragt dich Karten ab (`learning.due`, auch je Lektion, dann `learning.review`), legt Karten an oder plant eine Pause.

## FinanceStudio

Ein FinanceStudio kann **mehrere Konten** führen (Girokonto, Tagesgeld, Gemeinschaftskonto …). Jedes Konto steht in den Collections der Seitenleiste und ist in sich abgeschlossen: eigene Buchungen, Kontostand, Planung, Kategorien und Regeln; ein neues beginnt mit den Kategorien und Regeln des geöffneten. Die Actions und der Chat beziehen sich auf das geöffnete Konto (`finance.accounts.list`, `finance.accounts.select`).

Neu → **FinanceStudio** zeigt das Konto: oben den **Kontostand** in großen Ziffern, daneben Einnahmen, Ausgaben und Saldo des gewählten Zeitraums, darunter ein **Diagramm** und die **Tabelle** aller Buchungen.

- **Buchungen** kommen aus dem **CSV-Export der Bank** (Pfeil in der Titelleiste oder „CSV importieren“ im leeren Studio; mehrere Dateien auf einmal) oder von Hand („+ → Buchung eintragen“, im Power-Zugriff mit Betrag, Empfänger, Return). Der Import erkennt Spalten, Trennzeichen und Kodierung selbst und überspringt, was schon da ist; mit einer Saldo-Spalte gleicht er auch den Kontostand ab. Sonst „Kontostand abgleichen“: den Stand eines Tages eintragen, alle anderen Tage rechnet die App aus den Buchungen.
- **Tabelle**: filtert nach **Tag, Woche, Monat, Jahr oder Alles** (Pfeile blättern, „Heute“ springt zurück), nach **Ausgaben oder Einnahmen**, nach **Kategorie** (auch „Ohne Kategorie“) und Gruppe, dazu eine Suche über Empfänger, Zweck, Notiz und Betrag. Spalten sortieren per Klick; Doppelklick bearbeitet, Rechtsklick ändert die Kategorie dieser Buchungen oder der ganzen Gruppe, zeigt nur die Gruppe, plant sie als Fixkosten, kopiert oder löscht (⌘Z nimmt alles zurück). Der Schalter rechts zeigt statt der Buchungen die **Gruppen** mit Anzahl, Ø Betrag, Summe und Rhythmus.
- **Ähnliche Posten** erkennt die App ohne Modell: Sie fasst Empfänger zusammen („REWE Markt GmbH“ und „REWE City 0815“ sind „REWE“, eine PayPal-Zahlung an Spotify ist „Spotify“) und findet **wiederkehrende** Zahlungen und Eingänge mit Rhythmus, üblichem Betrag und nächstem Termin. **Kategorien** kommen von dir (für eine Buchung oder ihre Gruppe), sonst aus Stichworten (Rewe → Lebensmittel, Gehalt → Gehalt & Lohn). „**Mit KI einordnen**“ lässt das lokale Modell Gruppen ohne Kategorie einordnen; es darf nur vorhandene Kategorien wählen, und jede Zuordnung lässt sich ändern (✦ markiert sie). Kategorien und Stichworte verwaltet „+ → Kategorien“. **Umbuchungen** (Tagesgeld, Sparplan) zählen weder als Einnahme noch als Ausgabe.
- **Diagramm**: Einnahmen nach oben, Ausgaben nach unten, um den Zeitraum der Tabelle herum (14 Tage, 12 Wochen, 12 Monate, alle Monate); der gewählte Zeitraum ist kräftig, ein Klick auf einen anderen Balken zeigt ihn in der Tabelle, Überfahren nennt die Summen. Umschaltbar auf den **Kontostand** als Linie.
- **Kontoauszug als PDF** (Dokument-Symbol): Zeitraum wählen (Schnellwahl: wie in der Tabelle, dieser oder letzter Monat, Quartal, Jahr), dann sichern. Der Auszug hat Kopf mit Konto und IBAN, Anfangssaldo, Gutschriften, Belastungen, Endsaldo und alle Buchungen mit dem Saldo danach; er entsteht ohne LaTeX und trägt den Hinweis, dass er aus der App stammt und kein Dokument der Bank ist.
- **Planung** (zweiter Reiter): **Monatsbudget** mit Einkommen, Fixkosten, übrigen Ausgaben (Ø der letzten drei vollen Monate, abschaltbar), Sparraten und dem, was für Projekte frei bleibt, als Balken. **Einkommen** und **Fixkosten** mit Rhythmus und Fälligkeit; „Erkannt in deinen Buchungen“ schlägt Wiederkehrendes zum Übernehmen vor. **Sparziele** mit Fortschritt, Monatsrate, „voll im …“ und der nötigen Rate bis zum Zieldatum; „Einzahlen …“ legt Geld hinein. **Ausgabeprojekte** (z. B. Mac mini M5 Pro, 3.500 €) nach Priorität: Jedes wartet auf die davor und zeigt, ab welchem Monat es mit dem frei verfügbaren Geld machbar ist und ob das vor dem Zieldatum liegt.
- **Beträge verbergen** (Auge in der Titelleiste und im Power-Zugriff) zeigt überall Punkte statt Zahlen.
- **Power-Zugriff „Finanzen“**: Kontostand, Einnahmen und Ausgaben des Monats, eine Buchung von Hand, die letzten Buchungen (suchbar; jede zieht als Textzeile in ein Dokument oder den Chat), Sparziele, Projekte und was im Monat frei ist.
- **Chat**: Mit den Werkzeugen „FinanceStudio“ beantwortet das Modell Fragen zu Kontostand, Ausgaben und Planung und legt Buchungen, Sparziele und Projekte an. Kontodaten sind privat: Über MCP sind sie gesperrt, und wer außerhalb der App Buchungen liest, wird gefragt. Katalog: [Finance-Actions](plan/Finance-Actions.md).

## Kalender

Eine Bibliothek kann **mehrere Kalender** haben – etwa „Privat“, „Arbeit“ und „Uni“. Jeder steht mit Symbol und Farbe in den Collections der Seitenleiste (die Zahl daneben: Termine heute); ein Klick öffnet ihn, das Plus der Collections oder Neu → **Kalender** legt einen an. Neue Termine kommen in den geöffneten; die Termine der anderen und die **Geburtstage** aus den Adressbüchern lassen sich dazuschalten (Filter in der Titelleiste), jeweils in der Farbe ihres Kalenders.

- **Monat**: das Raster der Wochen mit den Terminen jedes Tages; „+ n weitere“, wenn sie nicht passen. Rechts der gewählte Tag mit allen Terminen, Ort und Kalender. Doppelklick auf einen Tag legt dort einen Termin an.
- **Woche**: sieben Spalten mit Stunden, ganztägige oben; Termine, die sich überschneiden, stehen nebeneinander. Eine rote Linie zeigt die Uhrzeit. Doppelklick auf eine Stunde legt dort einen Termin zur halben Stunde an.
- **Liste**: Tag für Tag, was im Monat ansteht. Die **Suche** (Titel, Ort, Notiz) springt in die Liste und sucht ein Jahr zurück und zwei voraus.
- **Termin**: Titel, Kalender, ganztägig oder mit Uhrzeit, Beginn und Ende (verschiebt man den Beginn, wandert das Ende mit), Ort, Notiz und **Wiederholung**: täglich, wöchentlich (an gewählten Wochentagen), monatlich oder jährlich, alle n Tage/Wochen/Monate/Jahre, endet nie, an einem Tag oder nach n Terminen. Bei einer Serie fragt der Editor, ob die **ganze Serie** oder **nur dieser Tag** gemeint ist; „Löschen“ bietet beides an. Ein Geburtstag öffnet den Kontakt im Adressbuch.
- **Importieren und exportieren**: Kalenderdateien (`.ics`) aus Apple Kalender, Google oder Outlook (Pfeil nach unten, mehrere auf einmal); was schon da ist, wird aktualisiert statt verdoppelt. Der Pfeil nach oben sichert den Kalender als `.ics`.
- **Power-Zugriff „Kalender“**: die nächsten zwei Wochen aus allen Kalendern mit Geburtstagen (suchbar; jeder Termin zieht als Textzeile in ein Dokument oder den Chat) und ein neuer Termin mit Titel und Zeit.
- **Chat und Agenten**: Mit den Werkzeugen „Kalender“ beantwortet das Modell „Was steht morgen an?“ oder „Wann habe ich Donnerstag Zeit?“ und trägt Termine ein. Termine sind private Daten: Über MCP sind sie gesperrt. Katalog: [Kalender-Actions](plan/Kalender-Actions.md).

## Adressbuch

Wie Kalender gibt es **mehrere Adressbücher** („Privat“, „Arbeit“, „Verein“), jedes als Collection mit der Zahl seiner Kontakte.

- **Liste** links: Favoriten oben, dann nach dem Anfangsbuchstaben des Nachnamens (Firmen nach ihrem Namen); die Suche findet Namen, Firmen, E-Mail-Adressen, Orte, Etiketten und Nummern (auch ohne Leerzeichen: „01701234567“). Darunter filtern „Favoriten“ und ein **Etikett**.
- **Kontakt** rechts: Name, Position und Firma, beliebig viele **Telefonnummern** und **E-Mail-Adressen** mit Bezeichnung (mobil, privat, geschäftlich, Fax …), **Anschriften**, **Geburtstag** (mit oder ohne Jahr, mit dem Alter, das jemand wird), Webseite, Etiketten und Notiz. Jeder Wert lässt sich kopieren, E-Mail-Adressen und Webseiten öffnen per Klick. „Bearbeiten“ zeigt alles als Formular; „…“ exportiert den Kontakt, verschiebt ihn in ein anderes Adressbuch oder löscht ihn (⌘Z holt ihn zurück).
- Ist kein Kontakt gewählt, zeigt das Adressbuch die **Geburtstage der nächsten 60 Tage**. Der Kalender zeigt sie ebenfalls.
- **vCard** (`.vcf`, Version 2.1 bis 4.0, aus Apple Kontakte, Google, Outlook oder dem Telefon) importieren und exportieren; ein Kontakt, den es schon gibt, wird ergänzt statt verdoppelt.
- **Power-Zugriff „Kontakte“**: alle Adressbücher durchsuchbar, bald anstehende Geburtstage; ein Kontakt mit allen Nummern und Anschriften, jede Zeile zieht als Text ins Dokument (etwa als Briefkopf) oder in den Chat.
- **Chat und Agenten**: Mit den Werkzeugen „Adressbuch“ findet das Modell Nummern und Anschriften, legt Kontakte an und nennt die nächsten Geburtstage. Kontakte sind private Daten: Über MCP sind sie gesperrt. Katalog: [Adressbuch-Actions](plan/Adressbuch-Actions.md).

## CodeBakery

Eine **CodeBakery** ist ein Paket für ein kleines Web-Projekt: HTML, CSS, JavaScript und Grafiken, ohne Pakete aus dem Netz. Es kann beliebig viele geben, jede mit einem Projekt. „Neu → CodeBakery“ legt eine an.

- **In der Seitenleiste** steht sie neben Chats und Dokumenten. Der Pfeil fährt sie aus: Darunter stehen ihre Dateien, ein Klick öffnet sie. Ordner, Stapel, Suche und „Zuletzt geöffnet“ gelten wie für alles andere.
- **Ganz unten** beschreibt man der KI, was entstehen soll, oder bespricht das Projekt mit ihr. Sie legt Dateien an, ändert und löscht sie, und zwar **sofort**. Unter der Antwort stehen die betroffenen Dateien; **„Zurücknehmen“** stellt den Stand davor wieder her, „Wiederherstellen“ trägt die Änderung erneut ein. Wurde an einer der Dateien seitdem weitergearbeitet, fragt die App vorher. Passt eine Änderung nicht zum Text der Datei, fragt die App das Modell einmal von selbst nach.
- **Selbst schreiben**: Jede Datei steht in einem Editor mit Farben, Zeilennummern und automatischen Einzügen (Tab und ⇧Tab rücken ein und aus). „Leeres Web-Projekt anlegen“ beginnt mit `index.html`, `style.css` und `script.js`.
- **Formatieren**: eigene Formatierer für HTML, CSS und JavaScript, für eine Datei oder das ganze Projekt. Sie ändern nur Leerzeichen und Zeilenumbrüche und lassen Code, den sie nicht sicher lesen können, unverändert. Was die KI schreibt, ist schon formatiert.
- **Grafiken** (png, jpg, gif, webp, svg, avif, ico) kommen mit „+“ in den Ordner `Bilder` des Projekts; der Code nennt sie mit ihrem Pfad (`Bilder/logo.png`). Die KI kennt die Namen und Maße der Grafiken, nicht ihren Inhalt.
- **Starten** (⌘↩) öffnet das Projekt im Browser in einem neuen Fenster, mit dem Browser aus den Einstellungen unter „Code-Blöcke“. Agenten und Modelle können nichts starten: Es gibt keine Action dafür.

Alles liegt als echte Dateien in der Bibliothek, siehe [Speicherformate](speicherformate.md#codebakery).

## E-Mail

Das **Postfach** zeigt die Mails aus **Gmail**, **Apple Mail**, **Outlook/Exchange** und **iCloud-Mail** an einer Stelle und sendet neue. Öffnen: „Neu“ → E-Mail, eine Kachel der Startseite oder ein Konto unter Collections in der Seitenleiste (die Zahl daneben ist, was ungelesen ist).

- **Ordner**: Eingang, Erledigt, Entwürfe, Gesendet; darunter die Konten, einzeln oder alle zusammen. Das sind Ansichten in der Bibliothek, nicht die Ordner beim Anbieter.
- **Liste**: Absender, Betreff, Anfang des Textes, Zeit; ungelesene mit Punkt, dazu Zeichen für Anhang, beantwortet und „von einem Agenten“. Suche nach Absender, Betreff und Text, Filter „Ungelesen“, ↑ und ↓ zum Blättern, unten „Ältere Mails laden“.
- **Lesen**: Absender immer mit Adresse, alle Empfänger zum Aufklappen, die Mail so gestaltet wie gesendet oder als reiner Text.
  - **Bilder aus dem Internet** lädt die App erst auf „Bilder laden“, denn sie verraten dem Absender, dass die Mail geöffnet wurde. Skripte laufen nie.
  - Ein **Link** zeigt erst seine wirkliche Adresse und öffnet sich dann im Browser.
  - **Anhänge** sichert man einzeln oder alle zusammen; macOS prüft sie danach wie Dateien aus dem Internet.
- **Erledigt** nimmt eine Mail aus dem Eingang und zeigt die nächste. Gelesen und erledigt gelten nur hier; beim Anbieter bleibt alles, wie es ist.
- **Schreiben** (⇧⌘N), **Antworten** (⌘R), **Allen antworten** (⇧⌘R), **Weiterleiten**: mit Cc, Bcc, Anhängen (auch hineingezogen, zusammen höchstens 18 MB) und Vorschlägen aus den Adressbüchern und früheren Mails. **Senden** mit ⌘↩. Was man nicht sendet, bleibt als Entwurf liegen. Mails gehen als Text hinaus.
- **Abholen** geschieht beim Öffnen und danach alle fünf Minuten, solange das Postfach offen ist, oder mit dem Pfeil oben. Beim ersten Mal kommen die neuesten 50 Mails des Posteingangs.

In schmalen Fenstern werden die Ordner zum Menü über der Liste, ganz schmal steht entweder die Liste oder die Mail da.

**Konten** richtet man im Postfach oder in den Einstellungen unter „E-Mail“ ein, dort auch Absendername und Signatur:

| Anbieter | Was man braucht |
|---|---|
| **Gmail** | ein **App-Passwort** von myaccount.google.com/apppasswords; die Bestätigung in zwei Schritten muss an sein |
| **Apple Mail** | nichts weiter: Die App nimmt ein Postfach, das im Programm Apple Mail eingerichtet ist. macOS fragt einmal, ob sie Mail steuern darf. **Der einfachste Weg zu einem Exchange-Postfach einer Hochschule oder Firma**, weil deren Administratoren fremde Programme meist nicht zulassen |
| **Outlook / Exchange** | die Anmeldung bei Microsoft im Browser und die Client-ID einer eigenen App-Registrierung in Microsoft Entra; der Dialog erklärt die Schritte |
| **iCloud-Mail** | ein App-Passwort von account.apple.com |

Die App prüft ein App-Passwort beim Server, bevor sie es behält. Passwörter und Tokens liegen im **Schlüsselbund**, nie in der Bibliothek.

**Chats, Agenten und das Terminal** arbeiten mit denselben Mails (Werkzeuggruppe „E-Mail“, `llmd email …`): abholen, lesen, abhaken, **Entwürfe schreiben**. Ein Entwurf von einem Agenten ist im Postfach gekennzeichnet.

- **Senden braucht immer deine Bestätigung.** Entweder drückst du im Postfach selbst „Senden“, oder ein Dialog zeigt die ganze Mail mit allen Empfängern und fragt. Das gilt auch für Agenten und für Chats, die sonst alles ohne Rückfrage dürfen, und **lässt sich nirgends abschalten**.
- Wer außerhalb der App Mails liest, wird jedes Mal gefragt. Über MCP sind Mails gesperrt.
- Solange CometAPI die Quelle ist, erreicht keine Mail ein Modell, auch nicht als Bildschirmfoto.

Katalog: [E-Mail-Actions](plan/EMail-Actions.md).

## AgentSteps

Agenten, die allein arbeiten: Neu → **AgentSteps** öffnet das Dashboard. Links stehen, was gerade läuft, was auf dich wartet, die Aufgaben und Orchestratoren und die letzten Läufe; rechts der Baukasten einer Aufgabe, der Editor eines Orchestrators, die Zeitleiste eines Laufs oder der Chat für eine neue Aufgabe; unten läuft das **Agentenprotokoll** wie in einem Terminal mit. Jede Zeile nennt den Agenten mit seiner Nummer in eigener Farbe („Agent 1 · schritt · Recherche …“, „Agent 2 · schritt · Lernkurs …“), damit man auseinanderhält, wer was tut, wenn mehrere arbeiten; der Orchestrator steht in Orange. Neben den Läufen von AgentSteps stehen auch die übrigen KI-Agenten (Chat-Antworten, Recherchen, Podcasts …) mit Beginn und Ende im Protokoll.

- **Orchestrator:** Neue Aufgabe → **Orchestrator anlegen …** (oder `orchestrator ❯` im Terminal). Man gibt ein **Ziel** („Recherchiere die Photosynthese und mach daraus einen Lernkurs“), **Akzeptanzkriterien** (Quality Gates, z. B. „Mindestens 20 Karteikarten“) und wie viele **Runden** er höchstens braucht (Standard 3). Gestartet **denkt** er erst nach (seine Überlegung steht im Protokoll), zerlegt das Ziel in Aufträge für **nummerierte Agenten** in Wellen (wer das Ergebnis eines anderen braucht, kommt in eine spätere Welle) und schlägt eigene Kriterien vor. Diese gelten erst, wenn du sie übernimmst – per Häkchen im Power-Zugriff oder in AgentSteps, oder mit „ja“/„nein“ im Terminal; übernommene bleiben beim Orchestrator. Dann arbeiten seine Agenten; danach **prüft** er das Ergebnis gegen jedes Kriterium (er liest dazu den Text der angelegten Dokumente und Präsentationen) und schickt für Offenes neue Agenten. Sind nach der letzten Runde noch Kriterien offen, hält er an: „Eine Runde weiter“ oder „Beenden“. Mit **CometAPI** arbeiten die Agenten einer Welle gleichzeitig (höchstens drei), mit Kapitsa oder LM Studio nacheinander. Der Orchestrator hat einen Branch, seine Agenten arbeiten darauf, nach jedem Agenten ein Commit. Solange er arbeitet, ist das Maskottchen **orange**, und der Power-Zugriff zeigt oben eine orange Karte „Orchestrator am Werk“ mit Phase, Runde, Kriterien (✓/✗) und seinen Agenten.

- **Neue Aufgabe im Chat:** beschreiben, was ein Agent tun soll und wann. Der Entwurf zeigt Schritte, Werkzeuge und Zeitplan; „Speichern und starten“, „Speichern“ oder „Im Baukasten bearbeiten“. „Halt an“, „weiter“ und „brich ab“ wirken auf die laufenden Agenten.
- **Baukasten:** Ziel, Bausteine (KI-Schritt mit Auftrag und Werkzeuggruppen, oder eine Action aus dem Katalog mit Formular für ihre Parameter), Zeitplan (von Hand, einmalig, täglich, Wochentage, Abstand), Freigabe, eigener Branch, „Danach den Mac in den Ruhezustand versetzen“, Modell.
- **Lauf:** eine Aufgabe nach der anderen. Chattest du, wartet der Agent, bis die Antwort fertig ist. Will er etwas, das eine Freigabe braucht, wartet nur dieser Lauf, und die Frage steht im Dashboard, im Power-Zugriff und als Mitteilung. Solange ein Agent arbeitet, bleibt der Mac wach.
- **Git:** Jeder Lauf hat einen eigenen Branch und einen Commit pro Schritt; am Ende kommt alles in deinen Branch zurück. „Zurücknehmen“ macht einen Lauf mit einem Commit rückgängig.
- **Power-Zugriff:** Oben schaltet „Tools | AgentSteps“ um. Oben stehen offene Fragen, ein arbeitender Orchestrator (orange Karte) oder der laufende Lauf; darunter ein **großes geteiltes Terminal** über die ganze Höhe: über dem Strich das Maskottchen mit allen KI-Agenten und das Agentenprotokoll, darunter die Auftragszeile wie auf der Startseite.
- **AgentSteps greift ein:** Fragt man die KI etwas, während schon ein Agent arbeitet – im Chat, Mini-Chat, in der Suchleiste, in der Leiste von Writer und Presenter, im AgentSteps-Chat oder über einen Start-Knopf der Studios (Recherche, Podcast, Lernzettel, Karten, Inhaltsanalyse, Moderatorenkarten, Präsentation aus einem Dokument, Folienhintergründe, Buchungen einordnen) –, erscheint ein Fenster mit dem Maskottchen. Es zeigt, wer gerade arbeitet, und fragt: **Agent pausieren** (er hält an, deine Aufgabe läuft, danach arbeitet er weiter), **Aufgabe anhängen** (⏎; deine Aufgabe wartet und beginnt von selbst, wenn er fertig ist) oder **Aktuelle Aufgabe beenden** (er stoppt, deine Aufgabe beginnt sofort). „Abbrechen“ (Esc) gibt den Text zurück ins Eingabefeld. Eine Antwort, die gerade erscheint, und der Writer-Assistent lassen sich nicht pausieren, nur abwarten oder beenden; im Writer kann man deshalb auch senden, während der Assistent noch schreibt (Knopf „Aufgabe anhängen“ neben „Stopp“). Angehängte Aufgaben stehen auf der Startseite, im Power-Zugriff, links in AgentSteps unter „Angehängt“ und im Chat über dem Eingabefeld, jeweils mit „Jetzt starten“ und Verwerfen. Werden die Agenten fertig, während das Fenster offen ist, schließt es sich und deine Aufgabe beginnt. Hintergrundhelfer (Folgefragen, Inhaltsverzeichnis, Gedächtnis) zählen nicht, auch keine pausierten Agenten. Agenten, `llmd` und MCP fragt das Fenster nie; der Gesprächsmodus und die Dialoge für Bild, Diagramm und Commit-Nachricht gehen daran vorbei.
- **KI arbeitet:** Jede Anfrage an ein Modell ist ein Agent, gleich ob LM Studio, Kapitsa oder CometAPI antwortet: Chat-Antworten, Recherchen, Podcasts, Lektionen und Testfragen, Präsentationen, Handouts, Moderatorenkarten, Inhaltsanalysen, Writer-Assistent, Lernzettel und Karteikarten, das Gedächtnis und die kleinen Helfer (Folgefragen, Inhaltsverzeichnis, Commit-Nachricht …). Was zu einer Arbeit gehört, ist ein Agent mit all seinen Anfragen; eine einzelne Anfrage heißt nach ihrem Zweck. Links stehen sie unter „Jetzt“, darunter „KI zuletzt“, auf der Übersicht unter „KI arbeitet“; rechts steht, was er tut, Modell, Anfragen, Dauer und was er gerade schreibt. **Pausieren** hält ihn vor seiner nächsten Anfrage an: Eine Antwort, die gerade erscheint, schreibt er zu Ende; eine Anfrage ohne Mitschreiben bricht er ab und stellt sie nach „Fortsetzen“ neu. Eine einzelne Antwort, die gerade erscheint, lässt sich nur stoppen. **Stoppen** beendet ihn und nimmt ihn aus der Liste; was er fertig hat, bleibt. Ein Lauf ist zugleich ein Agent dieser Liste; Pause und Stopp wirken wie „Anhalten“ und „Abbrechen“. Die Liste gibt es nur, solange die App läuft. Bilder und gesprochene Sprache zählen nicht dazu.
- **Aktivitätsprotokoll:** Neben dem kurzen Protokoll jedes Laufs schreiben alle Agenten ausführlich in eine Textdatei pro Tag (`AgentSteps/Protokolle/Aktivitaet/` in der Bibliothek, nicht in Git): Beginn und Ende jedes Laufs mit Plan und Optionen, jede Runde eines KI-Schritts (gesendete Zeichen, Tokens, Dauer, Werkzeugaufrufe, Antworten ohne Werkzeug, gekürzter Verlauf), fehlgeschlagene Aufrufe mit ihren Parametern, jede fehlgeschlagene oder abgebrochene Modellanfrage mit Status und darunter liegendem Fehler, abgeschnittene Antworten (finish_reason), die Rückfrage „Agenten arbeiten“ samt Antwort, die Zeilen des Terminals und bei jedem Abbruch, wer ihn ausgelöst hat (Knopf, Rückfrage, Action über welchen Kanal, Schließen der Bibliothek, Absturz). API-Schlüssel werden herausgenommen. Einstellungen → **Aktivitätsprotokoll der Agenten** zeigt den Umfang, öffnet den Ordner im Finder und löscht es endgültig; nach 30 Tagen fällt ein Tag von selbst weg.

Einzelheiten: [AgentSteps](plan/AgentSteps.md).

## Voice-Chat mit den KI-Agenten

Der Knopf **Voice** auf der Startseite (neben „AgentSteps“), die Welle oben im Power-Zugriff oder Fenster → **Voice-Chat mit KI-Agenten** (⌃⌥⌘V) öffnen ein kleines **schwarzes Fenster** wie ein Terminal. Die **Nadel** hält es über allen Fenstern, auch über denen anderer Apps; die App merkt sich das.

- **Sprechen oder tippen:** Das Mikrofon hört zu wie im Gesprächsmodus (macOS 26); nach der eingestellten Pause gilt der Satz als fertig. Tippen geht jederzeit. Was man sagt oder tippt, ist ein **Auftrag an die Agenten** – derselbe Weg wie die Auftragszeile der Startseite, mit Planer, Freigabefrage von AgentSteps und „halt an“, „weiter“, „brich ab“. Der Avatar sagt sofort, dass er verstanden hat, dann die Antwort des Planers, und er **erzählt, was die Agenten tun**: jeden Schritt, das Ende, ein Scheitern. Werkzeugaufrufe stehen nur im Fenster. Gesprochen wird mit der **eingestellten Stimme** (Einstellungen → Vorlesen), das Mikrofon ist dabei aus. Ein Klick auf den Avatar sendet sofort, unterbricht ihn oder schaltet das Mikrofon wieder ein; das Mikrofon-Symbol oben schaltet es aus. Während der Agent spricht, bricht **Überspringen** (oder esc, oder ein Klick auf den Avatar) die Stimme ab und schaltet das Mikrofon sofort wieder an. Der **Lautsprecher** daneben schaltet den Agenten **stumm**: Er schreibt dann nur noch ins Fenster, das Mikrofon hört weiter zu; die App merkt sich das. Aufgaben aus dem Voice-Chat dürfen ohne Rückfrage ändern, **löschen und exportieren** (Stufe „Auch Löschen und Export erlauben“; aus dem Terminal bleibt es bei „Änderungen erlauben“). Die Schutzregel bleibt darüber: Hat ein Lauf fremde Inhalte gelesen (etwa eine Webseite), fragt er vor dem Löschen oder Hinausgeben trotzdem, und private Daten fragen immer. Braucht ein Lauf eine Freigabe, erscheinen **Einmal erlauben / Ablehnen** im Fenster – nur per Klick, nie per Zuruf, denn die Spracherkennung kann sich verhören.
- **Der Avatar** ist der Roboter der Startseite, größer. Er hört mit leuchtenden Ohren und Schallwellen zu, denkt mit Punkten, **bewegt den Mund mit der Lautstärke der Stimme** und reagiert auf das Gesagte: freut sich bei „danke“, ist begeistert bei „wow“, traurig bei „leider“, zerknirscht bei „Mist, klappt nicht“, staunt, ist neugierig bei Fragen, winkt bei „Hallo“, bekommt Herzaugen. Arbeitet ein Agent, zeigt er es: Er **schreibt** auf einem Blatt (Writer, Notes …), baut **Folien** an einer Staffelei, **sucht** mit der Lupe, **rechnet**, blättert im **Kalender** oder lässt Zahnräder drehen. Ist ein Lauf fertig, regnet Konfetti. Bei einer **weiblichen Stimme** trägt er eine **Schleife**, bei einer **männlichen** eine **Baseballcap** (Qwen nach der Stimmenliste, macOS nach der Stimme, die das Vorlesen wählt).
- **Persönlichkeit** (Masken-Symbol): Presets aus vier Zügen – neutral, frech, unterwürfig, clever. **Nova** (neutral, sachlich), **Frechdachs** (frech, Sprüche, hochgezogene Braue, Grinsen, zwinkert, Cap seitlich), **Butler Bit** (unterwürfig, siezt, errötet und verbeugt sich bei jedem Auftrag), **Professor Byte** (clever, Brille, Glühbirne beim Nachdenken), **Kobold** (frech und clever) und **Charmeur** (unterwürfig und clever, mit Komplimenten). Sie prägt den Ton der Antworten des Planers, die eigenen Sätze des Avatars und sein Aussehen; der Plan selbst bleibt sachlich.
- Der Agent weiß, wer er ist: der **KI-Agent der App LLM Designer**, und er kennt alle Module (die Liste kommt aus den Applikationen der App). Fragt man „Wer bist du?“ oder „Was kannst du?“, sagt er es.

## Terminal, MCP und Werkzeuge im Chat

Die App lässt sich aus dem Terminal (`llmd`) und über MCP steuern, und der Chat kann auf Wunsch selbst in den Studios arbeiten. Heikle Schritte fragt die App nach, und jeder Schritt ist im Aktivitätsfenster und in der Antwort sichtbar. Siehe [Action-Schicht](actions.md).

## Power-Zugriff

Der Blitz in der Titelleiste (⌥⌘J) verwandelt das rechte Panel in **kompakte Miniaturversionen aller Anwendungen** – neben dem, was in der Mitte offen ist. Das Panel ist dann breiter (400 pt). Den Blitz gibt es im Chat, in Writer und Presenter, in Stories, Notes, Projektseiten, PodcastStudio, Data Studio, Rechercherista, Learning Studio, FinanceStudio, Kalender, Adressbuch und CodeBakery sowie bei Skills und Personas. Die Module stehen oben in zwei Reihen. Darüber schaltet „Tools | AgentSteps“ auf die Agenten um (siehe [AgentSteps](#agentsteps)).

| Modul | Was es zeigt | Hinein ziehen | Heraus ziehen |
|---|---|---|---|
| Chats | Chats, Nachrichten als Blöcke | – | Antworten in Dokument oder Folie |
| Writer | Dokumente, ein Dokument als Blöcke (Überschriften, Absätze, Listen, Tabellen, Code, Kästen) | Text wird zu Blöcken an der Ablagestelle; Blöcke im Panel verschieben; „neues Dokument“ | Block mit Formatierung |
| Presenter | Präsentationen, Folien als Karten mit Miniatur und Text | auf eine Folie: unter ihren Text; „neue Folie“: erste Zeile wird Titel, der Rest Stichpunkte | ganze Folie oder einzelne Blöcke |
| Citation | Quellen, Zitate einer Quelle; DOI/ISBN-Import | Text wird ein neues Zitat; Eingabefeld mit Seite | Zitat mit Quellenangabe (im Dokument als Zitations-Pille) |
| Stories | Romanwelten, Figuren/Spezies/Orte/Events/Reasons/Purposes/Fakten | Text wird ein neues Element (erste Zeile = Name) | Name und Haupttext |
| Notes | alle Notes (die des offenen Dokuments oben), ein Note zum Abhaken | Text wird ein neues Note (Überschrift = Titel, jede Listenzeile ein ToDo); auf ein offenes Note: ToDos ans Ende | das Note als Aufgabenliste (`- [ ]`) |
| Projekte | alle Projekte mit Fortschritt; ein Projekt mit seinen Spalten, ToDo-Listen (zum Abhaken) und Verknüpfungen | Text wird ein neues Projekt (erste Zeile = Titel, weitere Zeilen Aufgaben); auf ein offenes Projekt: jede Zeile eine Aufgabe | eine Aufgabe mit Akzeptanzkriterien und Hindernissen als Text, ein ToDo als `- [ ]` |
| Podcasts | alle Podcasts mit Stand; ein Podcast mit Abspielen, Fortschritt und Skript; „Zum Dokument“ legt einen Podcast zum offenen Dokument an | Text wird die Frage eines neuen Podcasts (langer Text: seine Überschrift) | eine Zeile „Name: Text“ oder das ganze Skript |
| Finanzen | Kontostand, Monat, letzte Buchungen (suchbar), Sparziele, Projekte, was frei bleibt; Buchung von Hand | – | eine Buchung, den Kontostand oder ein Sparziel als Textzeile |
| Kalender | die nächsten zwei Wochen aus allen Kalendern mit Geburtstagen (Suche: ein Jahr zurück, zwei voraus); neuer Termin mit Titel und Zeit | – | ein Termin als Zeile „Fr, 04.12.2026, 09:30–10:15: Zahnarzt (Praxis)“ |
| Kontakte | alle Adressbücher, Geburtstage der nächsten zwei Wochen; ein Kontakt mit Nummern, E-Mail, Anschriften | – | eine Nummer, Adresse oder E-Mail; der ganze Kontakt als Briefkopf |
| E-Mail | die offenen Mails aller Konten (Suche: alle außer Entwürfen); eine Mail mit Absender und Text | – | den Text der Mail |
| Skills | alle Skills nach Ordnern (eingeschaltete hervorgehoben); ein Skill mit Kurzbeschreibung und Anweisungen, „Im Chat einschalten“, „Neuer Chat“ | – (ein Skill ist ein Systemprompt; gezogener Text kann aus fremden Quellen stammen) | Anweisungen als Text |
| Personas | alle Personas mit Bild; eine Persona mit Biografie und Verhalten, „Mit … chatten“ | – | Biografie oder Verhalten als Text |

Die **Suche** filtert in der Liste (Titel und Inhalt, mit Textausschnitt) und markiert im geöffneten Element die Treffer, mit Zähler und Pfeilen zum Springen. Jede Änderung aus dem Panel lässt sich unten mit **Rückgängig** zurücknehmen. Rechtsklick auf einen Block: Kopieren, **An der Schreibmarke einfügen**, Bearbeiten (Markdown), Löschen.

```mermaid
sequenceDiagram
    participant P as Power-Panel
    participant PB as Drag-Pasteboard
    participant E as Editor (Dokument/Folie/Chat)
    participant A as AppModel
    P->>PB: Writer-Markdown + Klartext (+ Herkunft des Blocks)
    PB->>E: Ablegen
    E->>E: Markdown einfügen (Zitat → Pille)
    E->>A: Text gemeldet, gespeichert
    Note over P,E: umgekehrt
    E->>PB: Auswahl als Markdown + Klartext
    PB->>P: Ablegen auf Block / Folie / Quelle / Welt
    P->>A: PowerText.inserting · powerAppend · powerAddQuote · powerAddStoryElement
    A-->>E: offener Editor lädt den neuen Text
```

## Bibliotheken

Alles – Chats, Dokumente, Bilder, Personas, Gedächtnis, Skills, Zitate, Romanwelten, Notes, Projekte, Podcasts, abgeholte Mails, Einstellungen – liegt in einer **Bibliothek** (`Name.llmdlibrary`). Unten links wechselt man zwischen Bibliotheken; sie sehen nichts voneinander. Details: [Speicherformate](speicherformate.md).

**Tresor**: Im Bibliotheksmenü unten links verschlüsselt „Als Tresor verschlüsseln …“ die ganze Bibliothek mit **AES-256**. Sie zieht in ein verschlüsseltes Disk-Image in einem Paket `Name.llmdtresor`; das unverschlüsselte Original kommt danach in den Papierkorb (leeren, damit der Klartext weg ist). Den Schlüssel leitet nur LLM Designer aus deinem Passwort ab: Außerhalb der App ist der Tresor nicht lesbar, auch der Finder öffnet ihn mit dem Passwort nicht. Beim Öffnen fragt die App nach dem Passwort; solange die Bibliothek offen ist, ist sie unsichtbar eingebunden, beim Wechseln oder Beenden wird sie wieder gesperrt. Im Menü stehen dann „Sicherung anlegen …“ (eine verschlüsselte Kopie, z. B. nach iCloud Drive), „Passwort ändern …“ und „Unverschlüsselte Kopie anlegen …“. Ein vergessenes Passwort lässt sich nicht wiederherstellen; kein Befehl, keine Action und kein Modell bekommt es je zu sehen.
