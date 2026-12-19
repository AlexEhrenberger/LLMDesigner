---
title: Action-Schicht
mermaid: true
---

# Action-Schicht: Terminal, MCP, Chat-Werkzeuge

[← Übersicht](index.md) · [Funktionsweise](funktionen.md) · [Architektur](architektur.md) · [Code-Führer](code.md) · [Speicherformate](speicherformate.md)

Was die App kann, ist als **Action** erreichbar: aus dem Terminal (`llmd`), über MCP und aus dem eigenen Chat. Alle Wege laufen durch dieselbe Registry und dieselben Sicherheitsregeln.

```mermaid
flowchart LR
    CLI["llmd (Terminal)"] -->|"Unix-Socket, JSON-RPC"| SRV["ActionServer"]
    MCP["MCP-Client"] -->|stdio| AD["llmd mcp<br/>MCPAdapter"] -->|"Unix-Socket"| SRV
    CHAT["Chat mit Werkzeugen<br/>ChatActionTools"] --> REG
    SRV --> REG["ActionRegistry<br/>Schema, Regel, Undo, Protokoll"]
    REG --> POL["ActionPolicy<br/>Rule of Two"]
    REG --> APP["ActionApproval<br/>Dialog oder Eingang des Laufs"]
    AG["AgentSteps-Lauf"] --> REG
    REG --> ACT["Actions<br/>Writer, Presenter, Citation, Stories, Notes, Projekte, Podcast,<br/>Data, Rechercherista, Learning, Finance,<br/>Kalender, Adressbuch, CodeBakery, Chat"]
    ACT --> AM["AppModel und Bibliothek"]
```

## Terminal

Das Werkzeug liegt in der App unter `Contents/Helpers/llmd`. Die Einstellungen legen unter „Terminal und Agenten“ einen Link nach `~/.local/bin` an.

```bash
llmd status
llmd actions --module writer
llmd describe writer.format.bold
```

Befehle entstehen aus den Schemas: Punkte werden Wörter, `camelCase` wird `--kebab-case`, Pflichtparameter dürfen ohne Namen stehen.

```bash
llmd writer text insert-markdown --doc Bericht --markdown "# Titel"
llmd writer format bold --doc Bericht --match "Wort" --state on
llmd writer export --doc Bericht --format pdf
cat kapitel.md | llmd writer text insert-markdown --doc Bericht --stdin
llmd batch < schritte.jsonl
llmd watch
llmd completion zsh > "${fpath[1]}/_llmd"
```

Optionen: `--json`, `--quiet`, `--stdin`, `--stdin-to NAME`, `--no-launch`, `--run ID`. Läuft die App nicht, startet `llmd` sie. Exit-Codes: 0 Erfolg, 1 Fehler, 2 falscher Aufruf, 3 App nicht erreichbar, 4 verweigert, 5 nicht gefunden oder mehrdeutig, 6 Versionskonflikt.

Beispielskripte: [`docs/plan/beispiele/`](https://github.com/AlexEhrenberger/LLMDesigner/tree/main/docs/plan/beispiele).

## Adressen

Writer-Actions arbeiten auf dem Markdown, auch wenn das Dokument nicht offen ist. Nur der betroffene Block wird umgewandelt; alles andere bleibt, wie es geschrieben ist.

| Adresse | Bedeutung |
|---|---|
| `--match "Text" [--occurrence 2]` | eine Fundstelle; bei mehreren Treffern ohne `occurrence` ein Fehler |
| `--block b3-ab12cd` | ein Block aus `writer.blocks.list`; die ID veraltet, wenn sich der Block ändert |
| `--heading "Kapitel 2/Einleitung"` | eine Überschrift über ihren Pfad |
| `--range 120:15` | Zeichenbereich im Markdown |
| `--all` | der ganze Text |

Tabellen, Kästen, Spalten, Bilder, Formeln und Code-Blöcke haben eigene Parameter (`--table`, `--box`, `--section`, `--image`, `--formula`, `--plot`, `--code-block`): eine Nummer im Text ab 1 oder eine Block-ID, ohne Angabe das einzige Objekt dieser Art. Zellen heißen wie in Formeln: `A1` ist links oben, Zeile 1 die Kopfzeile. Bilder und Kästen werden auch in Kästen und Spaltenabschnitten gefunden; Tabellen und Code-Blöcke nur als eigener Block.

Schreibmarke, Auswahl, Sprünge und Seitenleisten (`writer.select`, `writer.caret.set`, `writer.jump.*`, `writer.view.*`) wirken auf den offenen Editor, weil es sie nur dort gibt; alles andere arbeitet auch auf geschlossenen Dokumenten. Listen und Objekte übergibt man als JSON: `--widths '[2,1]'`.

`--doc` nimmt ID oder Titel. `--deck` mit `--slide` oder `--slide-index` (und `--field`, `--notes`) wendet dieselben Actions auf Folien an. Lesen liefert eine `version`; Schreiben nimmt sie als `--if-version` und bricht bei fremden Änderungen ab.

## Sicherheit

Die Regeln stehen im [Sicherheitskonzept](plan/Sicherheitskonzept-Prompt-Injection.md) und im Code (`ActionPolicy`), nicht im Prompt. Ein **Lauf** merkt sich, ob er Fremdes (A) oder Sensibles (B) gelesen hat. Jede Action erklärt, was sie liest und bewirkt (C).

```mermaid
flowchart TB
    S["Action soll laufen"] --> U{"Kanal Oberfläche?"}
    U -->|ja| OK["erlauben"]
    U -->|nein| M{"MCP und sensibel?"}
    M -->|ja| NO["verweigern"]
    M -->|nein| T{"A und B und C?"}
    T -->|ja| ASK["Mensch fragen"]
    T -->|nein| O{"nach außen, und A oder B?<br/>zerstört, und A?<br/>sensibel, und A?"}
    O -->|ja| ASK
    O -->|nein| L["Stufe aus den Einstellungen"]
```

- **Herkunft:** Dokumente tragen `herkunft: fremd` im Kopf, wenn sie von außen kommen. Was ein markierter Lauf schreibt, wird ebenfalls fremd. „Als geprüft bestätigen“ fragt immer, einzeln.
- **Socket:** nur für den eigenen Benutzer (Ordner 0700, Socket 0600), Peer-UID-Prüfung, neues Token je Start. Kein Netzwerkport.
- **Export:** ohne Rückfrage nur in den Exportordner, und nur wenn der Lauf nichts Fremdes gelesen hat.
- **Web-Ansichten:** laden nichts aus dem Netz (`WKContentRuleList`). Folien-Designs sind reines CSS: ihre Seiten führen kein JavaScript aus, und „</“ im CSS kann den `<style>`-Block nicht schließen.
- **LaTeX:** Formeln, die Dateien lesen oder Befehle zusammenbauen könnten, werden als Code gesetzt (`LaTeXSafety`).
- **Anhänge:** Ein Chat mit angehängtem Dokument gilt als fremd und sensibel zugleich (A und B): Inhalt von Dritten, Datei der Person. Websuche und Seitenaufrufe fragen dann wie bei Persona-Dateien, Actions mit Wirkung nach außen ebenso. `chat.document.read` ist über MCP gesperrt.
- **Immer mit Rückfrage außerhalb der Oberfläche:** Mikrofon, Bildschirmfoto, Vollbild und Vortrag mit Stimme, Modellserver umstellen, Bibliothek wechseln, Anhang in einem anderen Programm öffnen, eine Mail senden oder beantworten. Über Chat, MCP und Agenten auch jede Datei, deren Pfad der Aufrufer nennt (`ActionChannel.asksBeforeReadingFiles`): Bilder, Dokumente, PDFs, Videos, Skills, Persona-Dateien und CSV-Exporte der Bank kommen erst nach dem Ja in die Bibliothek oder vor das Modell, auch wenn die Aufgabe eines Agenten sonst „Änderungen erlauben“ hat.
- **Verknüpftes:** Nennt ein Aufruf des Chats nur Inhalte, die die Person mit ihm verknüpft hat, gilt die Stufe „erlauben“ (`linksCover`). Die Regeln über Fremdes und Sensibles und die Rückfrage bei Art D bleiben davor.
- **Agenten (AgentSteps):** Kanal „Agent“, Standard lesen erlaubt, schreiben und destruktiv fragen; jede Aufgabe stellt ein, wie viel sie ohne Rückfrage darf („Änderungen erlauben“ als Vorgabe). Fragen halten nur ihren Lauf an.
- **Protokoll:** Fenster → „Aktivität von Terminal und Agenten“ zeigt Zeit, Kanal, Lauf, Action, A/B, Entscheidung und Ergebnis, aber keine Inhalte.
- **Katalog:** Fenster → „Action-Katalog für Agenten“ zeigt alle Actions mit Parametern, Art, A/B, Wirkung und Aufruf.

## Folien, die passen

Folien-Actions (`presenter.slide.add`, `setText`, `addFromText`, `field.addText`) messen den Text wie der Editor und liefern `fit`: `fits`, `overflowPercent`, `overflowingFields` und einen Hinweis. Mit `splitOverflow` wandert, was nicht passt, auf Folgefolien „(Forts.)“; `presenter.slide.split` tut das nachträglich, `presenter.slides.checkFit` prüft alle Folien. Hintergründe wählt man nach Namen (`design`) oder nur nach Helligkeit (`background: hell|dunkel`) in `presenter.deck.create`, `presenter.design.apply`, `presenter.ai.createDeck` und `presenter.fromDocument`; `presenter.designs.list` zeigt die Helligkeit jedes Designs. `presenter.slide.add --blank` legt eine leere Folie an, `presenter.slide.placeholder` blendet den Hinweis aus oder ein; `presenter.field.crop` beschneidet ein Bild (je Seite oder `--aspect 1:1`), `presenter.field.pictureStyle` gibt Rahmen und Schlagschatten. `presenter.ai.createDeck --with-notes --present` schreibt Folien und Karten und trägt danach selbst vor (fragt außerhalb der Oberfläche nach).

## Dokumente im Chat

`chat.document.attach --chat X --files ~/Bericht.pdf` liest Dokumente ins Eingabefeld (Text, Texterkennung, Abbildungen), `chat.send --with-draft` schickt Eingabefeld-Bilder und -Dokumente mit. `chat.document.list` zeigt die Dokumente eines Chats, `chat.document.read --document Bericht.pdf --part 2` den Text, wie das Modell ihn bekommt, `chat.document.describe` lässt die Abbildungen einmal beschreiben, `chat.document.removeDraft` nimmt eines aus dem Eingabefeld. `chat.read` nennt bei jeder Frage die Namen ihrer Anhänge.

## Grounding

`chat.ask --chat X --text '…' --grounding deep` (ebenso `chat.send`) lässt die App vor der Antwort nachschlagen, nur für diese Frage: `simple` (Wikipedia), `extended` (+ Websuche), `deep` (+ mehrere gelesene Quellen), `thorough` (+ Denken und kritische Diskussion). `chat.read` und `chat.message.read` nennen die Stufe bei der Frage (`grounding`), die Schritte stehen mit `--with-tools` bei der Antwort. Der Lauf gilt danach als fremd (A). Hat er vorher schon Fremdes oder Privates gelesen, fragt die App, weil aus dem Text Suchbegriffe werden.

## Verknüpfungen eines Chats

`chat.links.add --chat X --doc Bericht` (oder `--deck`, `--note`, `--research`) verknüpft Inhalte mit einem Chat, `chat.links.list` zeigt sie, `chat.links.remove` löst sie. Der Chat darf Verknüpftes ohne Rückfrage lesen und ändern. Deshalb geht Hinzufügen und Lösen nur durch die Person (Oberfläche, Terminal; im Terminal mit Rückfrage beim Hinzufügen), nicht über MCP, Chats oder Agenten.

## Notes

Notes und ToDos werden über ihren Titel bzw. ihre Nummer in der Liste angesprochen (`--todo 2.1`, `--todo "Konzept/Zielgruppe"`). Ein Note gehört mit `--doc` zu einem Dokument oder mit `--world`/`--part` zu einer Romanwelt; `notes.note.list --doc Bachelorarbeit` zeigt genau dessen Notes. Katalog: [Notes-Actions](plan/Notes-Actions.md).

```bash
llmd notes note create --doc Bachelorarbeit --markdown $'- [ ] Einleitung\n- [ ] Methodik'
llmd notes todo check --note Bachelorarbeit --todo 1
llmd notes note progress --note Bachelorarbeit
```

## Projekte

Projekte, Aufgaben, Spalten, Bausteine, ToDos und Meilensteine nimmt jede Action als ID, Nummer (wie in der Ausgabe) oder eindeutigen Titel. Verknüpft wird mit `--chat`, `--doc`, `--note` oder `--world` (mit `--part` oder `--element figure:Mara`). `projects.link.find --doc …` sagt, zu welchen Projekten und Aufgaben ein Dokument gehört. Katalog: [Projekte-Actions](plan/Projekte-Actions.md).

```bash
llmd projects project create --title "Hausarbeit Statistik" --columns Offen --columns "In Arbeit" --columns Fertig
llmd projects task add --project "Hausarbeit Statistik" --title "Kapitel 3" --criteria "Quellen geprüft" --doc Hausarbeit
llmd projects task move --project "Hausarbeit Statistik" --task "Kapitel 3" --column Fertig
llmd projects block add --project "Hausarbeit Statistik" --kind diagramm --chart gantt --source aufgaben --width 12
```

## Podcasts

`podcast.generate` startet die Recherche, das Skript und die Sprachaufnahme im Hintergrund und kehrt sofort zurück; `podcast.status` zeigt Phase und Prozent. `--from fortsetzen` (Vorgabe) macht nur, was fehlt – nach geänderten Zeilen (`podcast.line.update`) also nur deren Aufnahme. Katalog: [Podcast-Actions](plan/Podcast-Actions.md).

```bash
llmd podcast create --question "Was ist Predictive Coding?" --minutes 10
llmd podcast participants suggest --podcast "Was ist Predictive Coding?"
llmd podcast generate --podcast "Was ist Predictive Coding?"
llmd podcast export --podcast "Was ist Predictive Coding?"
```

## Data Studio, Rechercherista, Learning Studio

Datenblöcke nimmt jede Action als ID, Kürzel oder Name; ihre Werte zu lesen (`data.block.read`, `data.resolve`) gilt als **privat** und ist über MCP gesperrt. Recherchen und Kurse lesen gilt als fremd (Webseiten, PDFs). `research.start` und `research.answer` wirken nach außen (Suchwörter verlassen den Mac) und fragen deshalb nach. `learning.build.start` liest das Skript eines Kurses (fremd) und arbeitet danach im Hintergrund; `learning.build.status` zeigt den Stand, `learning.test.list` die Noten der KI-Tests. Kataloge: [Data-Actions](plan/Data-Actions.md), [Rechercherista-Actions](plan/Rechercherista-Actions.md), [Learning-Actions](plan/Learning-Actions.md).

```bash
llmd data block create --name Absender --structure person --values '{"vorname":"Mara","ort":"Neustadt"}'
llmd data template use --template brief-din5008 --blocks '{"absender":"absender","empfaenger":"finanzamt"}' --title "Brief ans Finanzamt"
llmd research start --question "Predictive Coding" --focus Kognitionswissenschaft --depth gruendlich
llmd learning course create --name "Statistik 2" --discipline Psychologie --exam 2027-02-10
llmd learning card addMany --course "Statistik 2" --text "Was ist Varianz? ; Mittlere quadratische Abweichung"
llmd learning build start --course "Statistik 2" --material Skript --cardsPerSection 4
llmd learning lesson list --course "Statistik 2"
llmd learning pause --until 2026-12-28 --reason Urlaub
```

## FinanceStudio

Kontostand, Buchungen und Planung. Alles mit Beträgen ist **privat** und über MCP gesperrt; Buchungen zu lesen (`finance.transaction.list`, `finance.groups.list`, `finance.recurring.list`) gilt zusätzlich als fremd, weil Empfänger und Zweck von Banken und Händlern stammen, und fragt deshalb außerhalb der Oberfläche nach. `finance.overview` und `finance.plan.read` nennen nur Zahlen. Ein Import mit einer Datei fragt über Chat, MCP und bei Agenten immer. Katalog: [Finance-Actions](plan/Finance-Actions.md).

```bash
llmd finance import csv --file ~/Downloads/Umsaetze.csv
llmd finance overview --period monat
llmd finance groups list --period jahr --direction ausgaben
llmd finance project add --name "Mac mini M5 Pro" --amount 3500 --priority hoch
llmd finance statement export --from 2026-10-01 --to 2026-10-31
```

## Kalender und Adressbuch

Beide Module haben mehrere Bücher (Kalender, Adressbücher); ohne `--calendar` oder `--book` nimmt eine Action das zuletzt geöffnete. Termine und Kontakte zu lesen ist **privat** und über MCP gesperrt; wer importierte Termine (`.ics`) oder Kontakte (`.vcf`) liest, liest zugleich Fremdes, weil andere sie geschrieben haben. Eine Datei einzulesen fragt über Chat, MCP und bei Agenten immer. Serien lassen sich als Ganzes oder an einem Tag ändern (`--occurrence`). Geburtstage stehen an den Kontakten; `calendar.events.list --birthdays true` zeigt sie im Kalender. Kataloge: [Kalender-Actions](plan/Kalender-Actions.md), [Adressbuch-Actions](plan/Adressbuch-Actions.md).

```bash
llmd calendar event add --title Zahnarzt --date 2026-12-04 --time 09:30 --duration 45 --location Praxis
llmd calendar events list --period woche --birthdays true
llmd calendar free --days 5 --minutes 60
llmd calendar import ics --file ~/Downloads/Feiertage.ics --calendar Privat
llmd contacts contact add --name "Mara Beispiel" --phones "mobil: 0170 1234567" --birthday 17.05.1990
llmd contacts contact list --query Neustadt
llmd contacts birthdays --days 14
llmd contacts import vcf --file ~/Downloads/Kontakte.vcf
```

## CodeBakery

Web-Projekte aus HTML, CSS, JavaScript und Grafiken. `bakery` nimmt ID oder Titel, `file` den Pfad im Projekt. Dateien zu lesen gilt als fremd. Pakete und Skripte aus dem Netz lehnt die App ab, und starten kann ein Projekt nur der Mensch: Dafür gibt es keine Action. Katalog: [CodeBakery-Actions](plan/CodeBakery-Actions.md).

```bash
llmd bakery create --title "Memory Spiel" --open
llmd bakery file write --bakery "Memory Spiel" --file index.html --stdin-to text < index.html
llmd bakery image add --bakery "Memory Spiel" --path ~/Desktop/logo.png
llmd bakery format --bakery "Memory Spiel"
```

## E-Mail

Das Postfach mit Konten bei Gmail, Apple Mail (dem Programm), Outlook/Exchange und iCloud-Mail: Mails abholen, lesen, abhaken, Entwürfe schreiben. Empfangene Mails sind **fremd und privat** (A und B): `email.mails.list` und `email.mail.read` sind über MCP gesperrt und fragen außerhalb der Oberfläche jedes Mal. `email.fetch` liefert nur Anzahl und IDs.

**Senden fragt immer** (`email.send`, `email.reply`, `email.draft.send`): auf jedem Kanal, auch in der Oberfläche, auch wenn Stufe, Chat oder Aufgabe alles erlauben. Keine Einstellung schaltet das ab. Der Dialog zeigt die ganze Mail, und die Zustimmung gilt nur für genau diese Mail (`EmailSendGate`). Ohne Rückfrage sendet allein der Knopf „Senden“ im Editor des Postfachs, den die Person drückt. Agenten schreiben besser einen Entwurf (`email.draft.create`), der im Postfach wartet.

App-Passwörter und Microsoft-Tokens gibt nur die Person in der App ein (`email.account.signIn` öffnet den Dialog). Sie liegen im Schlüsselbund und erscheinen nie in einem Ergebnis. Solange CometAPI die Quelle ist, ist das Modul für das Modell gesperrt wie das FinanceStudio. Katalog: [E-Mail-Actions](plan/EMail-Actions.md).

```bash
llmd email account add --address mara@icloud.com --sender-name "Mara Beispiel"
llmd email account sign-in --account mara@icloud.com
llmd email fetch
llmd email mails list --status offen
llmd email draft create --answers 1A2B… --text "Danke, passt!"
llmd email studio open --folder entwuerfe
```

## Git

Ist Git für die Bibliothek eingeschaltet (Power-Zugriff → Git oder `llmd git enable`), nennen alle Git-Actions Dinge mit Titel statt Pfad. `git.commit` nimmt alles oder nur die genannten Dinge, `git.restore` committet vorher den jetzigen Stand. `git.push` wirkt nach außen und fragt deshalb immer nach; den Remote setzt nur die Oberfläche, nie ein Agent. Git läuft ohne Hooks und prüft die Konfiguration der Bibliothek, bevor es etwas tut. Konzept: [Git-Modul](plan/Git-Modul.md).

```bash
llmd git status
llmd git commit --message "Kapitel 3 überarbeitet" --items Hausarbeit
llmd git log --item Hausarbeit --limit 10
llmd git restore --item Hausarbeit --commit HEAD~2
llmd git push
llmd git flush        # schreibt Ausstehendes, z. B. vor einem Commit im Terminal
llmd git branch create --name experiment
llmd git branch switch --name main
llmd git merge --branch experiment
llmd git conflicts
llmd git conflict resolve --path Documents/….md --choice theirs
llmd git merge finish
llmd git tag --name Abgabe-Hausarbeit
```

`git.merge` führt nach Absätzen, Folien und Einträgen zusammen; Konflikte warten, bis jemand sie löst, und jede Datei bleibt dabei lesbar (keine `<<<<<<<`). Für `git merge` im Terminal trägt die App `llmd git merge-file` als Merge-Treiber in `.git/config` ein.

## AgentSteps

Aufgaben und Läufe von [AgentSteps](plan/AgentSteps.md). Ein Lauf ruft Actions über den Kanal **Agent** auf; Fragen landen im Eingang des Laufs, beantworten kann sie nur die Person in der App. Agenten selbst können keine `agents.*`-Actions aufrufen. Was ein Chat oder MCP-Client als Aufgabe anlegt, gilt als fremd und fragt vor jeder Änderung; einen Lauf von dort zu starten, fragt immer.

```bash
llmd agents status
llmd agents catalog
llmd agents task create --title Morgenbericht --goal "Überblick über offene ToDos" \
  --steps '[{"kind":"agent","title":"Sammeln","instruction":"Lies alle Notes und liste offene ToDos.","tools":["notes.core"]},
            {"kind":"action","title":"Anlegen","action":"writer.doc.create","arguments":{"title":"Bericht {{heute}}","markdown":"{{schritt1.satz}}"}}]'
llmd agents schedule set --task Morgenbericht --schedule '{"kind":"woechentlich","time":"07:30","weekdays":[1,2,3,4,5]}'
llmd agents task update --task Morgenbericht --sleep-after true
llmd agents run start --task Morgenbericht
llmd agents run read            # der laufende oder letzte Lauf, mit Protokoll
llmd agents run pause --id 1a2b3c4d
llmd agents run undo --id 1a2b3c4d
llmd agents halt --halted true
llmd agents plan --description "Jeden Freitag um 17 Uhr einen Wochenrückblick aus meinen Notes"
llmd agents orchestrator create --title Lernkurs --goal "Recherchiere die Photosynthese und mach daraus einen Lernkurs" \
  --criteria '["Mindestens 20 Karteikarten"]' --rounds 3
llmd agents run start --task Lernkurs
```

`agents.orchestrator.create` legt einen Orchestrator an: Ziel, Akzeptanzkriterien, höchstens so viele Runden. Er plant seine Agenten selbst; ihre Läufe nennen ihn in `orchestrator`, `agents.run.read` zeigt `agent` („Agent 2“, „Orchestrator“), `phase`, `round` und `criteriaMet`. Kriterien, die ein Chat oder MCP-Client mitgibt, gelten wie die Vorschläge des Orchestrators erst, wenn die Person sie in der App bestätigt.

`agents.activity.list` zeigt, wofür die KI gerade arbeitet – jede Anfrage an ein Modell, ob Chat-Antwort, Recherche oder Lauf –, mit `--ended true` auch, was zuletzt endete: ID, Name, Zustand (`läuft`, `pausiert`, `fertig`, `fehler`, `gestoppt`), was er gerade tut, Anfragen, Modell, Quelle und bei einem Lauf dessen ID (`run`). `agents.activity.pause`, `agents.activity.resume` und `agents.activity.stop` wirken auf einen davon über `--id`, wie Pause und Mülleimer auf der Startseite. Agenten können das nicht; `resume` fragt aus Chat und MCP nach, weil der Agent danach wieder selbstständig arbeitet. Eine einzelne Antwort, die gerade erscheint, lässt sich nicht pausieren, nur stoppen. Unter `waiting` stehen die Aufgaben, die die Person an einer Eingabestelle angehängt hat, während Agenten arbeiten: ID, Name, Quelle („Chat“, „Writer Studio“ …), worauf sie warten und seit wann. Actions selbst gehen nicht durch diese Frage; sie arbeiten sofort.

```bash
llmd agents activity list --ended true
llmd agents activity pause --id 6F1C…
llmd agents activity stop --id 6F1C…
```

## Startseite

`view.home` schließt, was offen ist, und zeigt die Startseite, wie das X einer Applikation. `view.recent.list` liest die Liste „Zuletzt geöffnet“ (Nummer, Art, ID, heutiger Name, Applikation, Zeitpunkt); steht darin ein fremdes Dokument, zählt der Aufruf als Lesen von Fremdem. `view.recent.open` öffnet einen Eintrag über `--index` oder `--id` (bei Studios ohne Einträge die Art, etwa `git`); ein Konto ist gesperrt, solange CometAPI die Quelle ist. `view.recent.clear` leert nur die Liste und lässt sich mit `writer.edit.undo` zurücknehmen.

```bash
llmd view home
llmd view recent list --limit 5
llmd view recent open --index 1
```

## MCP

`llmd mcp` ist ein stdio-Server nach Spezifikation 2026-07-28 und versteht auch das ältere `initialize`.

```bash
claude mcp add llmd -- "/Pfad/LLM Designer.app/Contents/Helpers/llmd" mcp --profile core
```

| Profil | Inhalt |
|---|---|
| `core` | der kleine Satz zum Lesen, Schreiben, Präsentieren, Zitieren und Fragen |
| `writer`, `presenter`, `citation`, `stories`, `notes`, `projects`, `podcast`, `data`, `research`, `learning`, `finance`, `calendar`, `contacts`, `email`, `bakery`, `chat`, `agents` | ein Studio (bei `finance`, `calendar`, `contacts` und `email` nur, was keine privaten Daten liest) |
| `full` | alles außer privaten Daten |

Jedes Profil hat zusätzlich `llmd_search_actions` und `llmd_run_action`, damit kleine Modelle nicht alle Tools laden müssen. Dazu kommen Resources (`llmd://writer/doc/{id}`, `llmd://presenter/deck/{id}`, `llmd://citation/source/{key}`, `llmd://stories/world/{id}`, `llmd://notes/note/{id}`, `llmd://projects/project/{id}`, `llmd://podcast/podcast/{id}`), Prompts aus Skills und `subscriptions/listen`.

Der Kanal gilt immer als fremd. `memory.*` und `persona.files.*` sind gesperrt, Chats mit privaten Dateien ebenso. Eine Runde, die von hier ausgeht, läuft in einem Chat ohne dessen Werkzeuge.

## Werkzeuge im Chat

Der Blitz im Eingabefeld kennt drei Einstellungen (`ChatToolSettings`):

| Modus | Was der Chat darf |
|---|---|
| **AUTO** | alle Gruppen, alle Arten, ohne Rückfrage. Mit einem Modell von CometAPI ruht AUTO: Der Chat hat dann nur die Werkzeuge für Verknüpftes. |
| **SELEKTIV** | die angehakten Gruppen, je Gruppe lesen, schreiben und destruktiv. Was nicht angehakt ist, wird dem Modell nicht angeboten und beim Aufruf abgelehnt. „Vor jeder Änderung nachfragen“ ist die Stufe `ask`. |
| **AUS** | nichts; Verknüpftes bleibt erreichbar. |

Die Regeln über Fremdes und Privates, die Rückfrage beim Gedächtnis und das Senden von Mails stehen über jedem Modus. Geprüft wird bei jedem Aufruf gegen den Stand von jetzt, ein Entzug gilt also auch mitten in einer Antwort.

In AUTO gehen nicht alle Schemas mit, weil ein lokales Modell über eine Minute daran läse: Mit kommen die Gruppen, die die Fragen nennen oder die der Chat schon benutzt hat (`autoToolGroups`), und das Werkzeug `modul_laden`, mit dem das Modell weitere Gruppen holt.

```bash
llmd chat tools mode --chat X --mode off
llmd chat tools enable --chat X --groups '["notes.core"]' --rights '["read","write"]'
llmd chat style set --chat X --length short --structure text --language english
```

`chat.tools.*` ändert nur die Person (Oberfläche, Terminal); AUTO fragt im Terminal nach. Jede Gruppe enthält nur den Minimalsatz, weil ihre Schemas bei jeder Frage den Kontext belegen. Über `llmd` und die MCP-Profile der Studios sind alle Actions erreichbar. Jeder Schritt erscheint in der Antwort, und der Pfeil unter der Antwort nimmt alle ihre Änderungen zurück, solange die App läuft.

Fremde Ergebnisse kommen in einem Rahmen mit zufälliger Kennung zum Modell. Das hilft dem Modell, schützt aber nicht: Geschützt wird durch die Registry. Ein Chat kann sich keine Nachrichten schicken und seine eigenen Freigaben nicht ändern.

## Eine Action hinzufügen

```swift
struct WriterDocStatsAction: LLMDAction {
    static let descriptor = ActionDescriptor(
        id: "writer.doc.stats", summary: "Zählt Wörter", kind: .read, security: .plainRead,
        input: .object(["doc": .string("Dokument")], required: ["doc"]), output: .freeObject()
    )
    static func run(_ args: Args, context: ActionContext) async throws -> Output { … }
}
```

Sie wird in `register…Actions()` eingetragen und bekommt einen Test über die Registry. `kind` und `security` haben absichtlich keine Vorgaben. Liest sie je nach Ziel Fremdes oder Privates, sagt das `preflight`.
