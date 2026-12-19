---
title: Speicherformate
mermaid: true
---

# Speicherformate

[← Übersicht](index.md) · [Funktionsweise](funktionen.md) · [Architektur](architektur.md) · [Code-Führer](code.md)

## Aufbau einer Bibliothek

Eine Bibliothek ist ein Ordner-Paket `Name.llmdlibrary` (im Finder ein einzelnes Objekt, Doppelklick öffnet es in LLM Designer). Alle Pfade darin sind relativ – die Bibliothek lässt sich frei verschieben.

```mermaid
flowchart LR
    L[("Name.llmdlibrary")] --> B["Bibliothek.json<br/>Kennung, Format"]
    L --> E["Einstellungen.plist<br/>Endpoint, Modell, Prompt …"]
    L --> CH["Chats/<br/>ein JSON pro Chat"]
    L --> CF["ChatFolders.json<br/>Ordner und Unterordner"]
    L --> ST["SidebarStacks.json<br/>Stapel, Öffnungstage"]
    L --> SK["Skills.json"]
    L --> D["Documents/"]
    D --> DM["‹id›.md<br/>Dokumente und Präsentationen"]
    D --> BI["Bilder/<br/>Bilder, Plots, Zeichnungen, Diagramme"]
    D --> IA["Inhaltsanalysen/"]
    L --> PE["Personas/‹id›/<br/>persona.json, Bild, files/, thalamus.json"]
    L --> AT["Attachments/<br/>Bilder und Dokumente aus Chats"]
    L --> Z["Zitate/"]
    Z --> ZQ["Quellen/‹id›.json<br/>Quelle mit Zitaten"]
    Z --> ZA["Anhänge/‹id›/"]
    Z --> ZO["Ordner.json"]
    L --> G["Geschichten/"]
    G --> GW["‹id›.json<br/>eine Romanwelt"]
    G --> GB["Bilder/‹id›/"]
    L --> N["Notizen/<br/>‹id›.json: ein Note"]
    L --> PJ["Projekte/<br/>‹id›.json: ein Projekt"]
    L --> PO["Podcasts/‹id›/<br/>podcast.json, Schnipsel/, Podcast.m4a"]
    L --> DA["Daten/<br/>‹id›.json: ein Datenblock"]
    L --> VO["Vorlagen/‹id›/<br/>vorlage.json, logo.png"]
    L --> RE["Recherchen/‹id›/<br/>recherche.json"]
    L --> LE["Lernen/<br/>lernen.json, ‹id›/kurs.json, ‹id›/Material/"]
    L --> FI["Finanzen/Konten/‹id›/<br/>finanzen.json, Buchungen/‹yyyy-MM›.json"]
    L --> KA["Kalender/<br/>‹id›.json: ein Kalender"]
    L --> AB["Adressbuecher/<br/>‹id›.json: ein Adressbuch"]
    L --> CB["CodeBakery/‹id›/<br/>bakery.json, Projekt/ mit echten Dateien"]
    L --> EM["E-Mail/‹id›/<br/>konto.json, Mails/‹id›.json und .eml"]
    L --> PD["Präsentationen/Designs/<br/>eigene CSS-Designs"]
    L --> AG["AgentSteps/<br/>Aufgaben/‹id›.json, Protokolle/‹id›.json,<br/>Protokolle/Aktivitaet/‹Tag›.log"]
```

Eine **verschlüsselte Bibliothek** (Tresor) liegt in einem Paket `Name.llmdtresor`, siehe [Tresor](#tresor).

`ChatFolders.json` ist eine Liste von Ordnern (`id`, `name`, `color`, `isCollapsed`). Ein Unterordner hat `parentID`, die ID eines Ordners der obersten Ebene; tiefer geht es nicht. Fehlt der Eltern-Ordner, steht der Unterordner oben.

`SidebarStacks.json` gehört zum automatischen Stapeln (Einstellung `sidebarArrangement` = `date` oder `stacks`, `sidebarStackMode` = `topics`, `types` oder `relevance`): `topics` sind die Themenstapel des Modells (`id`, `name`, `itemIDs`), `tidiedAt` das letzte Aufräumen, `expanded` die offenen Stapel, `activity` je Chat oder Dokument die Tage (`yyyy-MM-dd`), an denen es geöffnet wurde, höchstens 60 Tage zurück. Inhalte stehen darin nicht.

Die **Startseite** merkt sich in `Einstellungen.plist` unter `zuletztGeoeffnet`, was zuletzt offen war: eine Liste, das Neueste zuerst, höchstens 30 Einträge. Jeder Eintrag ist ein Dictionary mit `art`, `zeit` (Datum) und, wo es um ein einzelnes Ding geht, `id` (UUID). `art` ist `dokument` (Dokument oder Präsentation; was davon, steht im Dokument), `note`, `recherche`, `podcast`, `projekt`, `romanwelt`, `kalender`, `adressbuch`, `lernstudio`, `konto`, `citation`, `data`, `email`, `git` oder `agenten`. Ohne `id` steht ein Eintrag für ein Studio oder dessen Übersicht. Gelesen wird nachsichtig: Unbekannte Arten, kaputte IDs und doppelte Einträge fallen weg. Namen stehen nicht darin; die Startseite liest sie beim Zeichnen aus den Dingen selbst. Ob das Terminal „Agenten“ der Startseite aufgeklappt ist, steht als Bool unter `startseiteAgentenOffen` (fehlt es, ist es offen). Die Agenten selbst – jede Anfrage an ein Modell – speichert die App nicht.

Der Play-Knopf der **Code-Blöcke** liest dort `codeBrowser` (Bundle-ID des Browsers für HTML; fehlt sie, gilt der Standardbrowser) und `codePythonFragen` (Bool, Rückfrage vor Python; fehlt er, wird gefragt).

### Anhänge in Chats

`Attachments/` enthält die Bilder der Chats (`‹uuid›.jpg`, höchstens 1600 px) und die angehängten Dokumente. Eine Nachricht nennt sie in `images` und `documents` (beide optional; alte Chats bleiben lesbar). Zu einem Dokument gehören drei Arten von Dateien:

| Datei | Inhalt |
|---|---|
| `‹uuid›.pdf` (bzw. `.docx`, `.txt` …) | die Kopie des Originals |
| `‹uuid›.txt` | der Text, den das Modell liest: je Seite eine Marke `[Seite n]`, Scans per Texterkennung (Vision, Deutsch und Englisch) |
| `‹uuid›-abb‹n›.jpg` | die Abbildungen eines PDFs, ausgeschnitten mit ca. 180 dpi, höchstens 1600 px |

```json
"documents": [{
  "id": "…", "name": "Bericht.pdf", "fileName": "‹uuid›.pdf", "textFileName": "‹uuid›.txt",
  "pageCount": 12, "characterCount": 31450, "recognizedPages": [11, 12],
  "figures": [{ "id": "…", "number": 1, "page": 3, "caption": "Abb. 1: Umsatz 2020–2024",
                "imageFileName": "‹uuid›-abb1.jpg", "width": 1240, "height": 820,
                "description": "Balkendiagramm …", "describedBy": "qwen3.5-9b" }]
}]
```

Platzhalter (`[Abbildung 1, Seite 3: „…“]`) und Beschreibungen stehen nicht in der Textdatei, sondern werden beim Senden an die Bildunterschrift gesetzt; so lassen sich Abbildungen später beschreiben, ohne den Text neu zu lesen. Dateien, die kein Chat und kein Entwurf mehr nennt, räumt die App nach 15 Minuten weg.

Außerhalb der Bibliotheken merkt sich die App nur die Liste der zuletzt geöffneten Bibliotheken (Pfad + Bookmark) in ihren Voreinstellungen.

## Dokumente

Jedes Dokument ist eine Markdown-Datei mit kurzem Kopf:

```markdown
---
id: 3BC48041-12EC-4B73-87B7-BAA02A0AC3A3
title: Der Wasserkreislauf
customTitle: true
created: 2026-10-30T08:10:00Z
updated: 2026-10-30T08:12:00Z
font: serif
format: taschenbuch
---

# Der Wasserkreislauf

Text mit **fett**, <u>unterstrichen</u>, H<sub>2</sub>O und [@muster2020, S. 12].
```

Writer erweitert Markdown Pandoc-kompatibel:

| Element | Markdown |
|---|---|
| Kapitel | `# Titel {.chapter}` |
| Ausrichtung | `::: {.center}` … `:::` |
| Kasten | `::: {.box kind=merksatz position=right width=40 wrap=true}` … `:::` |
| Zwei Spalten | `::: {.columns count=2 gap=1cm rule=true}` … `\columnbreak` … `:::` |
| Hoch-/tiefgestellt | `<sup>…</sup>`, `<sub>…</sub>` |
| Farbe, Schrift, Größe | `<span style="color:#…; font-size:14pt">…</span>` |
| Lesezeichen | `<span id="lz-…" title="…">…</span>` |
| Kommentar | `<span class="comment" data-comment="k-…" data-thread="…">…</span>` |
| Bild, Plot, Abbildung | `![Unterschrift](Bilder/x.png){width=50%}`, `{.plot …}`, `{.chart}`, `{.drawing}`, `{.mermaid}` |
| Tabelle mit Formeln | Tabelle in `::: {#tab-… calc-3-1="SUMME(B2:B3)"}`; Spaltenbreiten als Anzahl der Striche |
| Zitation | `[@schluessel, S. 12]`, Literaturverzeichnis `[Literatur]` |
| Fußnote | `^[Text der Fußnote]` (Pandoc-Inline-Fußnote, Text als Inline-Markdown; nummeriert in der Reihenfolge im Text) |
| Inhaltsverzeichnis | `[TOC]` oder `[TOC]{.dynamic}` |
| Seitenumbruch | `\newpage` |

### Fassungen

Eine Fassung ist ein eigenes Dokument mit `fassungVon: <id>` im Kopf: der ID der Hauptfassung, aus der sie entstand (auch bei einer Fassung einer Fassung). Fehlt das Feld, ist das Dokument eine Hauptfassung. Fassungen lassen sich mit der Hauptfassung vergleichen und Absatz für Absatz in sie übernehmen.

### Herkunft

Der Kopf eines Dokuments kann `herkunft: fremd` oder `herkunft: intern` tragen. Fehlt das Feld, gilt der Text als eigener; so bleiben alle älteren Dokumente, wie sie sind. Skills haben dasselbe als optionales Feld `provenance`. Chats speichern ihre zugeschalteten Werkzeuggruppen in `actionGroups` und die Freigabestufe in `actionApproval`, den Werkzeugmodus in `actionMode` (`auto`, `selective`, `off`; fehlt er, gilt `selective`, sobald es Gruppen gibt), die Rechte je Gruppe in `actionRights` (z. B. `{"writer.core": ["read", "write"]}`; ohne Eintrag alles), die Grundparameter in `answerStyle` (`length`: `off`, `short`, `concise`, `long`; `structure`: `off`, `text`, `headings`, `bullets`, `tables`; `language`: `off`, `english`), ihre Hintergrundfarbe in `color` (`red`, `orange`, `yellow`, `green`, `teal`, `blue`, `purple`, `pink`; fehlt ohne Farbe). Was mit einem Chat verknüpft ist, steht in `links` (Liste aus `kind`: `document`, `presentation`, `note` oder `research`, und `id`); Verweise auf Gelöschtes werden übergangen. Eine Frage mit Grounding trägt `grounding` (`simple`, `extended`, `deep`, `thorough`). Beide Felder fehlen, wenn es nichts zu speichern gibt, ältere Chats bleiben also gültig. In den Einstellungen der Bibliothek liegen `defaultChatTools` und `defaultAnswerStyle` (Vorgaben für neue Chats, als JSON-Text), `actionApprovalLevels` und `actionExportFolder`. Siehe [Action-Schicht](actions.md).

## Präsentationen

Eine Präsentation ist ein Dokument mit `kind: presentation` und den Hintergründen im Kopf. Jede Folie beginnt mit einer Kommentarzeile, die ihre Metadaten als JSON trägt; die Moderatorenkarte folgt als eigener Kommentar. Andere Markdown-Programme zeigen nur den Text.

```markdown
---
id: 422A2BDC-…
title: Wetter
kind: presentation
backgrounds: {"folie":{"kind":"design","design":"seide"}}
---

<!-- folie {"id":"…","rolle":"titel"} -->

# Wetter und Klima {.chapter}

<!-- folie {"id":"…","rolle":"folie","textbereich":{"x":0.1,"y":0.08,"b":0.5,"h":0.8},"bilder":[
  {"id":"…","quelle":"Bilder/wolke.png","x":0.6,"y":0.2,"b":0.3,"h":0.4},
  {"id":"…","inhalt":"**Merksatz**\n\nWasser geht nicht verloren.","kasten":"merksatz","x":0.55,"y":0.55,"b":0.38,"h":0.28,"lage":"vorne"}
]} -->

# Wolken

- Entstehen durch Abkühlung

<!-- moderation
Was der Vortragende sagt.
-->
```

| Schlüssel | Bedeutung |
|---|---|
| `rolle` | `titel`, `kapitel`, `folie` |
| `hintergrund` | eigener Hintergrund der Folie (Design, Farbe, Verlauf, Bild) |
| `textbereich` | Rahmen des Folientexts in Anteilen der Folie; fehlt er, gelten die Standardränder |
| `bilder` | freie Elemente, das letzte liegt oben |
| `quelle` | Bild: Pfad in der Bibliothek |
| `inhalt` | Textfeld: Writer-Markdown (Text, Tabelle, Code, Abbildung …) |
| `kasten`, `rahmen` | Textfeld als Kasten: Art (`definition`, `merksatz`, `beispiel`, `hinweis`, `achtung`, `eigener`) und Rahmen (`bar`, `outline`, `filled`) |
| `x`, `y`, `b`, `h` | Rahmen in Anteilen der Folienbreite/-höhe (Ursprung oben links) |
| `lage` | `umfliessen` (Vorgabe), `vorne`, `hinten` |


Zusätzliche Felder (seit 2026-11-07, alle optional): Eine Folie trägt `"ohnePlatzhalter": true`, wenn ihr Hinweis („Folientitel“) ausgeblendet ist. Ein Bild in `bilder` kann `zuschnitt` (`{"left","top","right","bottom"}`, Anteile, die je Seite wegfallen; die Datei bleibt ganz), `rand` (Breite in Punkten der 720-pt-Folie), `randfarbe` (Hex, z. B. `"FFFFFF"`) und `schatten` (`true`) haben.

## Zitate

`Zitate/Quellen/<id>.json` enthält eine Quelle mit ihren Wissensbausteinen:

```json
{
  "format": 1,
  "source": {
    "id": "…", "citekey": "muster2020", "type": "book",
    "title": "Grundlagen der Meteorologie",
    "authors": [{"family": "Muster", "given": "Erika"}],
    "year": 2020, "publisher": "Testverlag", "place": "Berlin"
  },
  "quotes": [
    {"id": "…", "sourceID": "…", "exactText": "Wolken sind …", "page": "12", "tags": ["Wolken"]}
  ]
}
```

## Romanwelten

`Geschichten/<id>.json` enthält eine ganze Welt als `{"format": 1, "world": {…}}`: Titel, Kalender, Zeitleiste, Bücher mit Akten/Kapiteln/Abschnitten und die Listen `figures`, `places`, `events`, `reasons`, `purposes`, `species`, `facts` sowie `gallery` (Bilder mit `caption`; jedes Buch, jeder Akt, jedes Kapitel und jeder Abschnitt hat ebenfalls eine `gallery`). Welt und Teile haben `linkedDocuments`: IDs von Writer-Dokumenten und Präsentationen, die dazugehören („Dazugehörige Dokumente“); die Dokumente bleiben in ihren Ordnern. Verweise zwischen Elementen sind IDs innerhalb derselben Datei. Ein Teil kann mit `manuscriptID` auf das Writer-Dokument mit seinem Text zeigen; die Welt enthält den Plan, das Dokument den Text. Bilder liegen in `Geschichten/Bilder/<id>/`, die Videocards der Figuren (`videos`) in `Geschichten/Videos/<id>/`. Unbekannte oder fehlende Felder werden beim Lesen übergangen.

## Notes

`Notizen/<id>.json` enthält ein Note als `{"format": 1, "note": {…}}`. Die Schlüssel sind deutsch; leere Felder (`text`, `gehoertZu`, `zu`, `dokumente`, `unter`) werden nicht geschrieben.

```json
{
  "format": 1,
  "note": {
    "id": "…",
    "titel": "Bachelorarbeit",
    "anzeige": "glas",
    "text": "Abgabe am 20.11.",
    "gehoertZu": [
      {"art": "dokument", "id": "…"},
      {"art": "romanwelt", "welt": "…", "teil": "…"}
    ],
    "todos": [
      {"id": "…", "text": "Konzept ausarbeiten", "erledigt": false, "dokumente": ["…"],
       "unter": [{"id": "…", "text": "Gliederung", "erledigt": true}]},
      {"id": "…", "text": "Literatur", "erledigt": false, "zu": true, "unter": [ … ]}
    ],
    "ordner": "…",
    "erstellt": "2026-11-11T09:00:00Z",
    "geaendert": "2026-11-11T09:30:00Z"
  }
}
```

| Schlüssel | Bedeutung |
|---|---|
| `ordner` | Ordner der Seitenleiste (aus `ChatFolders.json`), in dem das Note neben Chats und Dokumenten steht; fehlt: außerhalb aller Ordner |
| `anzeige` | Fortschrittsanzeige: `balken`, `ringe`, `glas`, `pflanze`, `rakete`, `gipfel`, `akku`, `mond`, `pizza`, `schnecke`, `tacho`, `pixel`; Unbekanntes wird `balken` |
| `gehoertZu` | Zugehörigkeiten: `dokument` (Writer-Dokument oder Präsentation) mit `id`; `romanwelt` mit `welt` und optional `teil` (ohne: die ganze Welt). Unbekannte Arten werden beim Lesen übergangen |
| `todos`, `unter` | ToDos und ihre Unter-ToDos, beliebig tief |
| `erledigt` | ein ToDo mit Unter-ToDos ist erledigt, wenn alle erledigt sind; die App gleicht das beim Ändern an |
| `zu` | Unter-ToDos eingeklappt |
| `dokumente` | IDs verknüpfter Writer-Dokumente und Präsentationen; die Dokumente bleiben in ihren Ordnern |

Die Dokumente, Präsentationen und Romanwelten selbst ändern sich durch eine Zuordnung nicht. Ein gelöschtes Note kommt in den Papierkorb. Die zuletzt gewählte Anzeige (`notesDefaultStyle`) und das zuletzt offene Note (`notesLastNote`) stehen in den Einstellungen der Bibliothek.

## Podcasts

Jeder Podcast hat einen eigenen Ordner `Podcasts/<id>/`:

| Datei | Inhalt |
|---|---|
| `podcast.json` | `{"format": 1, "podcast": {…}}` mit deutschen Schlüsseln |
| `Schnipsel/<zeilen-id>.wav` | die gesprochene Zeile (24 kHz mono, wie Qwen TTS sie liefert); lange Zeilen sind aus mehreren Stücken zusammengesetzt |
| `Podcast.m4a` | das fertige Gespräch (AAC), mit 0,25 s Pause zwischen Zeilen derselben Person und 0,45 s beim Sprecherwechsel |
| `Quellen/<name>.pdf` | Kopien der PDFs, die als eigene Quellen mitgegeben wurden |

```json
{
  "format": 1,
  "podcast": {
    "id": "…",
    "titel": "Predictive Coding",
    "frage": "Was ist Predictive Coding, und ist das ein zeitgemäßes Paradigma?",
    "laenge": 10,
    "sprache": "de",
    "sprachmodell": "klein",
    "denkmodus": true,
    "ton": "sachlich",
    "eigeneQuellen": {
      "nurDiese": false,
      "eintraege": [
        {"art": "url", "url": "https://…"},
        {"art": "pdf", "titel": "Studie", "datei": "Quellen/studie.pdf"}
      ]
    },
    "ordner": "…",
    "teilnehmer": [
      {"id": "…", "rolle": "moderator", "name": "Lena", "beschreibung": "Wissenschaftsjournalistin",
       "stimme": "serena", "position": "neugierig und unparteiisch"},
      {"id": "…", "rolle": "diskutant", "name": "Jonas", "beschreibung": "Neurowissenschaftler",
       "stimme": "aiden", "position": "hält Predictive Coding für das tragende Paradigma"}
    ],
    "referenzen": [
      {"art": "chat", "id": "…"},
      {"art": "dokument", "id": "…"},
      {"art": "romanwelt", "welt": "…", "teil": "…"}
    ],
    "recherche": {"notizen": "## Kernaussagen\n- …", "quellen": [{"titel": "Predictive Coding", "url": "https://de.wikipedia.org/wiki/…"}]},
    "gliederung": [{"titel": "Einstieg", "punkte": ["Begrüßung", "Die Frage"]}],
    "skript": [{"id": "…", "sprecher": "<teilnehmer-id>", "text": "Herzlich willkommen …", "dauer": 4.21}],
    "phase": "fertig",
    "dauer": 612.4,
    "erstellt": "2026-11-11T09:00:00Z",
    "geaendert": "2026-11-11T09:30:00Z"
  }
}
```

| Schlüssel | Bedeutung |
|---|---|
| `laenge` | Minuten: 5, 10 oder 15; anderes wird 10. Das Skript zielt auf etwa 140 Wörter pro Minute |
| `sprachmodell` | `klein` (Qwen TTS 0.6B, Vorgabe) oder `gross` (1.7B, natürlicher, aber mit gelegentlichem Rauschen) |
| `denkmodus` | das Modell denkt vor Recherche, Gliederung und Skript nach; fehlt der Schlüssel: an |
| `ton` | `sachlich`, `lebhaft`, `kontrovers`, `polemisch`, `hitzig`; fehlt er oder ist er unbekannt: `sachlich` |
| `eigeneQuellen` | Webseiten (`url`) und PDFs (`datei` unterhalb des Podcast-Ordners) der Person; `nurDiese`: keine Web- und Wikipedia-Suche, Faktenblatt und Gespräch stützen sich nur darauf. Wird nicht geschrieben, solange leer |
| `ordner` | Ordner der Seitenleiste, wie bei Chats und Dokumenten |
| `rolle` | `moderator` oder `diskutant`; genau eine Moderation |
| `stimme` | Stimme von Qwen TTS (`serena`, `aiden`, `sohee` …) |
| `referenzen` | Material: `chat` oder `dokument` (auch Präsentation) mit `id`; `romanwelt` mit `welt` und optional `teil`. Unbekannte Arten werden beim Lesen übergangen |
| `recherche` | Faktenblatt (`notizen`, Markdown) und die Seiten und Wikipedia-Artikel, die das Modell gelesen hat (`quellen`) |
| `gliederung` | die geplanten Abschnitte mit ihren Punkten |
| `skript` | die Beiträge in Reihenfolge; `dauer` (Sekunden) steht erst, wenn die Zeile gesprochen ist |
| `phase` | `entwurf`, `wartet`, `recherche`, `skript`, `audio`, `fertig`, `gestoppt`, `fehler` (dann mit `fehler`) |
| `dauer` | Sekunden der fertigen Audiodatei |

Ändert man den Text oder die Person einer Zeile, verliert sie ihren Schnipsel und ihre `dauer`; die Audiodatei gilt dann als veraltet, bis „Audio aktualisieren“ nur diese Zeilen neu spricht. Was beim Beenden der App gerade lief, steht nach dem Start als `gestoppt` da und lässt sich fortsetzen. Ein gelöschter Podcast kommt mit seinem ganzen Ordner in den Papierkorb.

## Projekte

`Projekte/<id>.json` enthält ein Projekt als `{"format": 1, "projekt": {…}}`: Seite, Aufgaben-Board, ToDo-Listen, Meilensteine, Verknüpfungen und Verlauf in einer Datei. Die Schlüssel sind deutsch; Tage stehen als `"2026-11-20"` (Kalender des Macs). Alles wird nachsichtig gelesen: Unbekanntes oder Fehlendes behält seinen Standard, ein Baustein unbekannter Art fällt weg, eine Aufgabe ohne bekannte Spalte kommt in die erste, ein Projekt ohne Spalten bekommt die fünf Standardspalten.

```json
{
  "format": 1,
  "projekt": {
    "id": "…", "titel": "Hausarbeit Statistik", "untertitel": "Regression an offenen Daten",
    "symbol": "graduationcap", "farbe": "teal", "status": "laeuft",
    "gestaltung": {"schrift": "georgia", "akzent": "pink", "hintergrund": "papier"},
    "bausteine": [
      {"id": "…", "art": "text", "x": 0, "y": 0, "b": 8, "h": 2, "text": "Ziel …",
       "stil": {"schrift": "didot", "groesse": 22, "farbe": "blue", "fett": true, "kursiv": true, "ausrichtung": "mitte"}},
      {"id": "…", "art": "fortschritt", "x": 8, "y": 0, "b": 4, "h": 4, "anzeige": "reise", "quelle": "alles"},
      {"id": "…", "art": "todos", "x": 0, "y": 4, "b": 6, "h": 5, "liste": "…"},
      {"id": "…", "art": "diagramm", "x": 0, "y": 9, "b": 12, "h": 5,
       "diagramm": {"art": "gantt", "quelle": "manuell", "werte": [{"id": "…", "titel": "Lesen", "wert": 1, "start": "2026-11-12", "ende": "2026-11-18"}]}},
      {"id": "…", "art": "haftnotiz", "x": 0, "y": 14, "b": 3, "h": 4, "text": "…", "farbe": "yellow"}
    ],
    "verknuepft": [
      {"art": "dokument", "id": "…"}, {"art": "chat", "id": "…"}, {"art": "note", "id": "…"},
      {"art": "romanwelt", "id": "…", "teil": "…"}, {"art": "romanwelt", "id": "…", "element": {"art": "figure", "id": "…"}}
    ],
    "todoListen": [{"id": "…", "titel": "Nächste Schritte", "todos": [{"id": "…", "text": "Mail ans Institut", "erledigt": false, "faellig": "2026-11-15", "verweis": {"art": "dokument", "id": "…"}}]}],
    "meilensteine": [{"id": "…", "titel": "Abgabe", "datum": "2026-11-20", "erledigt": false, "farbe": "red"}],
    "spalten": [{"id": "…", "titel": "Offen", "farbe": "blue"}, {"id": "…", "titel": "In Arbeit", "limit": 3}, {"id": "…", "titel": "Erledigt", "fertig": true}],
    "aufgaben": [
      {"id": "…", "titel": "Kapitel 3", "beschreibung": "…", "spalte": "…", "prioritaet": "hoch", "start": "2026-11-12", "faellig": "2026-11-15",
       "etiketten": ["Schreiben"],
       "akzeptanz": [{"id": "…", "text": "Quellen geprüft", "erfuellt": true}],
       "hindernisse": [{"id": "…", "text": "Daten fehlen", "loesung": "Beim Institut anfragen", "behoben": false}],
       "verweise": [{"art": "dokument", "id": "…"}],
       "erstellt": "…", "geaendert": "…"}
    ],
    "verlauf": [{"tag": "2026-11-12", "offen": 8, "erledigt": 12}],
    "erstellt": "2026-11-12T09:00:00Z", "geaendert": "2026-11-12T09:30:00Z"
  }
}
```

| Schlüssel | Bedeutung |
|---|---|
| `status` | `geplant`, `laeuft`, `pausiert`, `fertig` |
| `farbe`, `akzent`, Farben überall | die Ordnerfarben: `red`, `orange`, `yellow`, `green`, `teal`, `blue`, `purple`, `pink` |
| `gestaltung` | Schrift der Seite (Writer-Schriften, z. B. `georgia`, `didot`, `sans`), Akzent (ohne: Farbe des Projekts), Hintergrund `standard`, `papier`, `verlauf`, `punkte`, `blaupause` |
| `bausteine` | Platz im Raster mit 12 Spalten: `x` (Spalte 0–11), `y` (Zeile), `b` (Breite in Spalten), `h` (Höhe in Zeilen). Arten: `text`, `fortschritt`, `todos`, `meilensteine`, `diagramm`, `verknuepfungen`, `kennzahl`, `countdown`, `haftnotiz`, `hindernisse`, `board` |
| `stil` | nur, was vom Standard abweicht: `schrift`, `groesse` (8–96), `farbe`, `fett`, `kursiv`, `ausrichtung` (`links`, `mitte`, `rechts`) |
| `anzeige` | Fortschrittsanzeige: die zwölf von Notes und `reise`, `sternbild`, `sanduhr`, `skyline` |
| `quelle` | was Fortschritt oder Kennzahl zählt: `aufgaben`, `akzeptanz`, `todos`, `meilensteine`, `alles`; Kennzahlen auch `offeneAufgaben`, `hindernisse`, `verknuepfungen`, `restTage`, `manuell` (mit `wert` und `text`) |
| `liste`, `datum` | die ToDo-Liste eines ToDo-Bausteins; der Tag eines Countdowns (ohne: der nächste offene Meilenstein) |
| `diagramm` | `art`: `gantt`, `kreis`, `balken`, `verlauf`, `ablauf`; `quelle`: `aufgaben`, `meilensteine`, `spalten`, `prioritaet`, `etiketten`, `todos`, `verlauf`, `manuell`; `werte` nur bei eigenen Werten (`titel`, `wert`, `farbe`, `start`, `ende`, `erledigt`, `form`: `schritt`, `entscheidung`, `start`) |
| `verknuepft`, `verweise`, `verweis` | Chats, Dokumente/Präsentationen, Notes, Romanwelten mit optionalem `teil` oder `element`. Das Verknüpfte bleibt, wo es ist; ein gelöschtes hinterlässt einen Hinweis statt eines Fehlers |
| `spalten` | eigene Spalten des Boards; `fertig`: Aufgaben darin gelten als erledigt; `limit`: WIP-Grenze |
| `aufgaben` | in Board-Reihenfolge; `prioritaet`: `niedrig`, `mittel`, `hoch`, `dringend`; `akzeptanz`: woran man die Abnahme erkennt; `hindernisse` mit `loesung` |
| `verlauf` | ein Eintrag je Tag, an dem sich etwas geändert hat: offene und erledigte Aufgaben und ToDos zusammen, nie Text; höchstens 400 Tage |

Ein gelöschtes Projekt kommt in den Papierkorb. Ob die Kategorie „Projekte“ in der Seitenleiste eingeklappt ist (`projectsSectionCollapsed`), steht in den Einstellungen der Bibliothek.

## Data Studio

Ein **Datenblock** liegt in `Daten/<id>.json`:

```json
{
  "datenblock" : {
    "darstellung" : "{vorname} {nachname}\n{strasse}\n{plz} {ort}",
    "erstellt" : "2026-11-12T09:00:00Z",
    "farbe" : "blue",
    "felder" : [
      { "art" : "text", "id" : "…", "kuerzel" : "vorname", "name" : "Vorname", "wert" : "Mara" },
      { "art" : "datum", "id" : "…", "kuerzel" : "geburtsdatum", "name" : "Geburtsdatum", "wert" : "2001-02-03" }
    ],
    "geaendert" : "2026-11-12T09:05:00Z",
    "gruppe" : "Personen",
    "id" : "…",
    "kuerzel" : "absender",
    "name" : "Absender",
    "notiz" : "",
    "symbol" : "person.crop.rectangle"
  },
  "format" : 1
}
```

`art` ist `text`, `mehrzeilig`, `datum` (gespeichert `yyyy-MM-dd`, eingesetzt `dd.MM.yyyy`), `zahl`, `email`, `telefon` oder `link`. Kürzel bestehen aus Buchstaben, Ziffern, `-` und `_`; die App macht sie aus dem Namen („Straße“ → `strasse`, „User 1“ → `user1`) und hält sie eindeutig. `heute`, `titel`, `folie`, `folien` sind keine Blöcke.

**Platzhalter** in Texten: `{{kuerzel}}` (der ganze Block nach `darstellung`; leer: alle gefüllten Felder untereinander) und `{{kuerzel.feld}}`. Writer, Presenter, Notes und Projekte speichern sie so im Markdown bzw. Text; Export und Druck setzen die Werte ein (mehrzeilige Werte als Zeilen desselben Absatzes).

Eine **Vorlage** liegt in `Vorlagen/<id>/vorlage.json` (eigene Dateien wie `logo.png` daneben):

```json
{
  "format" : 1,
  "vorlage" : {
    "art" : "presenter",
    "beschreibung" : "…",
    "hintergruende" : { "folie" : { "design" : "…", "kind" : "design" }, "kapitel" : null, "titel" : null },
    "id" : "…",
    "master" : { "aufTitelfolie" : false, "fusszeile" : "{{titel}} · {{heute.kurz}}", "kopfzeile" : "", "linie" : true,
                 "logo" : "logo.png", "logoEcke" : "obenRechts", "logoGroesse" : 0.12, "seitenzahlen" : true },
    "name" : "Firmenmaster",
    "rollen" : [ { "kuerzel" : "firma", "name" : "Firma", "struktur" : "organisation" } ],
    "symbol" : "rectangle.on.rectangle"
  }
}
```

Eine Writer-Vorlage (`"art": "writer"`) hat statt `master`, `hintergruende` und `folien` die Schlüssel `text` (Markdown mit Platzhaltern), `schrift` und `seitenformat`. `rollen` sind die Platzhalter, die beim Erstellen einen Datenblock bekommen; `struktur` ist `person`, `organisation`, `anschrift`, `kontakt`, `bank` oder `frei`. Die mitgelieferten Vorlagen (Brief DIN 5008, Lebenslauf, Master: Klar) liegen nicht in der Bibliothek, sondern im Code (`eingebaut`).

Eine **Präsentation mit Master** trägt im Kopf ihres Dokuments `master: <id der Vorlage>`; Logo, Kopf- und Fußzeile kommen bei jedem Zeichnen aus der Vorlage.

## Rechercherista

Eine **Recherche** liegt in `Recherchen/<id>/recherche.json` (`{"format": 1, "recherche": {…}}`):

| Schlüssel | Inhalt |
|---|---|
| `titel`, `frage` | Titel und Forschungsauftrag |
| `quellenarten` | `wikipedia`, `web`, `arxiv`, `openalex` |
| `tiefe` | `ueberblick`, `gruendlich`, `sehrGruendlich` |
| `sprache`, `denkmodus` | `de`/`en`, Denkmodus an/aus |
| `phase` | `entwurf`, `orientierung`, `rueckfrage`, `planen`, `recherchieren`, `luecken`, `bericht`, `fertig`, `gestoppt`, `fehler` (eine laufende Phase wird beim Laden `gestoppt`) |
| `orientierung` | was Wikipedia zu den Begriffen sagte |
| `rueckfrage` | `{frage, optionen, antwort}`; `antwort` ist der Fokus (leere Frage mit leerer Antwort: nichts zu fragen) |
| `baum` | Fragen `{id, eltern, frage, status (offen/laeuft/fertig/uebersprungen), zusammenfassung, suchen, quellen, grund}`; die Wurzel hat kein `eltern` |
| `quellen` | `{id, nummer, art, titel, url, autoren, jahr, doi, auszug, zitationen, angenommen}`; `angenommen` fehlt (offen), `true` oder `false` (verworfen) |
| `bericht` | Markdown mit Belegen [n] und Quellenverzeichnis |
| `protokoll` | jede Suche und gelesene Seite |
| `chat`, `nurWikipedia` | der Chat, aus dem sie kam; nur Wikipedia, weil er private Dateien gelesen hatte |
| `ordner` | Ordner der Seitenleiste, in dem die Recherche neben Chats und Dokumenten steht; fehlt: außerhalb aller Ordner |

Die zuletzt offene Recherche steht unter `researchLast` in den Einstellungen der Bibliothek.

## Learning Studio

Eine Bibliothek kann mehrere **Learning Studios** haben (etwa „Studium“ und „Sprachen“), jedes mit eigenem Garten, eigenen Einstellungen, Pausen und eigenem Studium. `Lernen/lernen.json` (Format 2) listet sie unter `lernstudios`; die Kurse liegen für alle gemeinsam in `Lernen/<id>/` und gehören über ihre Disziplin zu einem Studio. Ein Kurs ohne Disziplin hat `lernstudio` (die ID seines Studios); fehlt auch das, gehört er zum ersten. Welches Studio offen ist, steht unter `learningStudio` in den Einstellungen der Bibliothek.

```json
{
  "format" : 2,
  "lernstudios" : [
    { "id" : "…", "name" : "Studium", "symbol" : "graduationcap", "farbe" : "blue", "erstellt" : "…",
      "disziplinen" : [ … ], "einstellungen" : { … }, "pausen" : [ … ], "studium" : { … } },
    { "id" : "…", "name" : "Sprachen", "symbol" : "character.bubble", "farbe" : "orange", "erstellt" : "…",
      "disziplinen" : [ … ], "einstellungen" : { … }, "pausen" : [ ] }
  ]
}
```

Eine Datei im **Format 1** (bis November 2026) hatte die Schlüssel eines einzigen Studios oben; die App liest sie als erstes Studio „Learning Studio“ und schreibt sie sofort als Format 2. Was ein Studio enthält, sieht so aus (Format 1, ein Studio):

```json
{
  "disziplinen" : [ { "baum" : "kirsche", "erstellt" : "…", "farbe" : "pink", "id" : "…", "name" : "Psychologie", "symbol" : "leaf" } ],
  "einstellungen" : { "algorithmus" : "fsrs", "behaltensrate" : 0.9, "intervallFaktor" : 1, "leichtBonus" : 1.3, "lernschritte" : [ 1, 10 ],
                      "maxIntervall" : 365, "neueProTag" : 20, "neulernschritte" : [ 10 ], "startfaktor" : 2.5, "wiederholungenProTag" : 200,
                      "studiumAnzeigen" : true },
  "format" : 1,
  "pausen" : [ { "angewandt" : false, "beginn" : "…", "bereich" : "alles", "ende" : "…", "grund" : "Urlaub", "id" : "…" } ],
  "studium" : {
    "angelegt" : "…", "beginn" : "2026-10", "disziplin" : "…", "format" : 1, "modell" : "vollzeit", "programm" : "iu-baaki-180", "wahlpflichtD" : "module",
    "module" : [ { "code" : "DLBDSEAIS01-01_D", "kurs" : "…", "monat" : "2026-10" } ],
    "stundenplan" : [ { "bis" : "20:00", "id" : "…", "kurs" : "…", "tag" : 1, "titel" : "Lernen", "von" : "18:30" } ]
  }
}
```

`studiumAnzeigen` fehlt, solange die Bibliothek das Studium nicht zeigt. **`studium`** ist der Studiengang im Tab „Studium“ und bleibt erhalten, wenn er ausgeblendet wird:

| Schlüssel | Inhalt |
|---|---|
| `programm` | der eingebaute Katalog (`iu-baaki-180`: IU, Angewandte Künstliche Intelligenz B.Sc., 180 ECTS); Module, Prüfungsformen und Lektionen stehen im Code (`StudyCatalogIU.swift`), nicht in der Bibliothek |
| `disziplin` | die Disziplin, in der die Kurse der Module liegen |
| `beginn` | erster Monat des Studiums, `yyyy-MM` |
| `modell` | `vollzeit` (36 Monate), `teilzeit1` (48) oder `teilzeit2` (72) |
| `wahlpflichtD` | `module` oder `praktikum`; fehlt, solange nicht entschieden |
| `module` | die belegten Module: `code` aus dem Studienablaufplan, `kurs` (ID des Kurses), `monat` (`yyyy-MM`, Monatsplan; fehlt: nicht eingeplant) |
| `stundenplan` | Blöcke der Woche: `tag` 1 (Montag) bis 7, `von`/`bis` als `HH:mm`, `kurs` (fehlt: ohne Modul), `titel` |

`bereich` ist `alles` (alle Kurse **dieses** Studios), `disziplin` (mit `disziplin`) oder `kurs` (mit `kurs`); `ende` fehlt bei einer offenen Pause. Ist eine Pause vorbei, verschiebt die App alle Karten im Bereich, die ab `beginn` fällig waren, um ihre Länge und setzt `angewandt`.

Ein **Kurs** liegt in `Lernen/<id>/kurs.json` (`{"format": 1, "kurs": {…}}`), seine PDFs in `Lernen/<id>/Material/`:

| Schlüssel | Inhalt |
|---|---|
| `disziplin`, `name`, `beschreibung`, `symbol`, `farbe` | Zuordnung und Aussehen |
| `pruefung` | Prüfungstag `yyyy-MM-dd` |
| `karten` | `{id, vorne, hinten, schlagwoerter, material, zustand (neu/lernen/wiederholen/neulernen), faellig, stabilitaet, schwierigkeit, faktor, intervall, schritt, wiederholungen, vergessen, zuletzt, zurueckgestellt, verlauf, erstellt}`; `verlauf` ist `[{datum, bewertung 1–4, zustand, intervall}]` |
| `material` | `{id, art (pdf/probeklausur/link/youtube/quelle/text), titel, datei, url, zitat (Citekey), text, zusammenfassung, hinzugefuegt}` |
| `verknuepft`, `projekte` | Verweise wie bei Projekten (`chat`, `dokument`, `note`, `romanwelt`) und Projekt-IDs |
| `cp`, `pruefungsform` | Credit Points und Prüfungsform („Klausur“), hinter dem Namen gezeigt |
| `lektionen` | `{id, titel, abstract, lernziele, abschnitte: [{id, titel, von, bis}], material, von, bis, zusammenfassung, praesentation, verknuepft, erstellt, angelegt}` in ihrer Reihenfolge; `material` ist die PDF, `von`/`bis` sind ihre Seiten (ab 1), `zusammenfassung` und `praesentation` Dokument-IDs, `erstellt` die fertigen Schritte der Erstellung (`lesen`, `zusammenfassung`, `karten`, `analyse`, `praesentation`) |
| `abfragen` | `{id, art (abfrage/test), datum, material, lektion, geplant, fragen: [{id, art (offen/auswahl), frage, stufe, abschnitt, optionen, richtig, gewaehlt, erwartung, antwort, beantwortet, bewertung (richtig/teilweise/falsch), rueckmeldung, loesung}], note (A–F), einschaetzung, beendet}`; ein Test (`art: test`) gehört zu einer Lektion, `richtig` und `gewaehlt` sind Stellen in `optionen` |
| `ordner` | Ordner der Seitenleiste, in den die Erstellung die Dokumente des Kurses legt |
| `erstellung` | Was die Erstellung je Lektion macht: `{zusammenfassung, karten, kartenJeAbschnitt, analyse, praesentation, moderatorenkarten}` |
| `abgeschlossen` | Kurs abgeschlossen (trägt Früchte am Baum) |
| `lernstudio` | nur ohne `disziplin`: das Learning Studio des Kurses |

Karten und Material haben zusätzlich `lektion` (die ID ihrer Lektion; fehlt: der ganze Kurs).

Die **Lesenotizen** einer Lektion liegen in `Lernen/<kurs-id>/Lesenotizen/<lektion-id>.json` (`{"format": 1, "lektion": "…", "abschnitte": [{abschnitt, titel, stuecke, notizen}]}`): je Abschnitt in wie viele Stücke sein Text geteilt wurde und was das Modell zu jedem Stück notiert hat (Markdown). Sie stehen nicht in `kurs.json`, weil der bei jeder beantworteten Karte geschrieben wird; die Zusammenfassung, die Karten und die Testfragen entstehen aus ihnen.

## FinanceStudio

Jedes **Konto** ist ein eigener Ordner `Finanzen/Konten/<id>/` mit `finanzen.json` und `Buchungen/` – in sich abgeschlossen mit Kategorien, Regeln, Planung, Kontostand und Buchungen. Ein neues Konto beginnt mit den Kategorien und Regeln des geöffneten. Welches Konto offen ist, steht unter `financeAccount` in den Einstellungen der Bibliothek. Bis November 2026 gab es nur ein Konto direkt in `Finanzen/`; beim ersten Start zieht es in einen eigenen Ordner um (Umbenennen auf demselben Laufwerk, nichts wird kopiert).

`finanzen.json` eines Kontos hält alles außer den Buchungen. Beträge sind überall **ganze Cent** (`cent`), damit Summen tausender Buchungen auf den Cent stimmen; Tage sind `yyyy-MM-dd` ohne Uhrzeit.

```json
{
  "format" : 1,
  "kategorien" : [ { "art" : "ausgabe", "farbe" : "green", "kuerzel" : "lebensmittel", "name" : "Lebensmittel", "stichworte" : [ "rewe", "edeka" ], "symbol" : "cart" } ],
  "konto" : { "bank" : "Beispielbank", "iban" : "DE00…", "inhaber" : "Mara Beispiel", "name" : "Girokonto",
              "saldo" : { "cent" : 481237, "datum" : "2026-11-20" }, "waehrung" : "EUR" },
  "planung" : {
    "einkommen" : [ { "cent" : 320000, "gruppe" : "beispiel", "id" : "…", "intervall" : "monatlich", "name" : "Gehalt", "tag" : 27 } ],
    "fixkosten" : [ { "cent" : 95000, "gruppe" : "wohnbau", "id" : "…", "intervall" : "monatlich", "kategorie" : "wohnen", "name" : "Miete", "tag" : 1 } ],
    "projekte" : [ { "angespart" : 60000, "cent" : 350000, "erstellt" : "…", "id" : "…", "name" : "Mac mini M5 Pro", "prioritaet" : 1, "zieldatum" : "2027-04-01" } ],
    "sparziele" : [ { "angespart" : 180000, "erstellt" : "…", "farbe" : "blue", "id" : "…", "monatlich" : 25000, "name" : "Notgroschen", "symbol" : "target", "ziel" : 600000 } ],
    "variableEinrechnen" : true
  },
  "zuordnungen" : [ { "gruppe" : "rewe", "kategorie" : "lebensmittel", "quelle" : "person" } ]
}
```

- `konto.saldo` ist der Kontostand **am Ende** von `datum`, wie die Bank ihn zeigte (von Hand abgeglichen oder aus der Saldo-Spalte einer CSV). Jeder andere Tag folgt daraus und aus den Buchungen, vor- und rückwärts; ohne `saldo` ist der Stand die Summe aller Buchungen.
- `kategorien` fehlt, solange die mitgelieferten gelten. `art` ist `ausgabe`, `einnahme` oder `umbuchung` (zählt weder als Einnahme noch als Ausgabe). Eine Kategorie nimmt nur Buchungen ihres Vorzeichens. `stichworte` sind klein und ohne Umlaute; kurze (`dm`, `o2`) passen nur als ganzes Wort.
- `zuordnungen` legen eine Kategorie für alle Buchungen einer **Gruppe** fest; `quelle` ist `person` oder `ki` (vom Modell vorgeschlagen; die Person gewinnt). Die Gruppe ist der Schlüssel, den die App aus dem Empfänger bildet (ohne Rechtsform, Filialnummer und Füllwörter, bei PayPal und ähnlichen aus dem Verwendungszweck): „REWE Markt GmbH“ und „REWE City 0815“ sind beide `rewe`.
- `intervall` ist `woechentlich`, `monatlich`, `vierteljaehrlich`, `halbjaehrlich` oder `jaehrlich`; `tag` der Tag im Monat. `gruppe` verbindet einen Eintrag mit seinen Buchungen: Sie zählen dann nicht zu den übrigen Ausgaben. `prioritaet` ist 1 (hoch), 2 (mittel) oder 3 (niedrig); ein gekauftes Projekt hat `erledigt: true`.
- `verbergen: true` zeigt Beträge als Punkte.

Die **Buchungen** liegen je Monat in `Finanzen/Konten/<id>/Buchungen/<yyyy-MM>.json`, damit ein Import alter Monate und Git nur die betroffenen Dateien ändern:

```json
{
  "buchungen" : [
    { "art" : "LASTSCHRIFT", "cent" : -1399, "datum" : "2026-11-03", "erstellt" : "…", "gegenpartei" : "Netflix International B.V.",
      "iban" : "…", "id" : "…", "importiert" : "…", "quelle" : "csv", "zweck" : "Abo" }
  ],
  "format" : 1,
  "monat" : "2026-11"
}
```

`kategorie` steht nur an einer Buchung, der die Person selbst eine gegeben hat; sonst kommt sie aus der Gruppe oder den Stichworten und wird nie gespeichert, damit eine neue Regel sofort für alle gilt. `quelle` ist `manuell` oder `csv`. Zwei Buchungen mit gleichem Tag, Betrag, Empfänger und Anfang des Zwecks gelten beim Import als dieselbe, so oft sie schon da sind: Ein überlappender Export fügt nur Neues hinzu, zwei gleiche Kaffees an einem Tag bleiben zwei.

Der **CSV-Import** erkennt Kodierung (UTF-8 oder Windows-1252), Trennzeichen, Zeilen vor der Kopfzeile und die Spalten an ihren Namen: Buchungstag/Datum (sonst Wertstellung), Betrag/Umsatz oder Soll und Haben (auch mit S/H-Spalte), Empfänger, Zahlungspflichtige*r (bei Eingängen), Verwendungszweck, Buchungstext, IBAN, Saldo, Währung. Dezimalkomma oder -punkt entscheidet die Mehrheit der Beträge.

## Kalender

`Kalender/<id>.json` enthält einen Kalender mit allen Terminen als `{"format": 1, "kalender": {…}}`. Mehrere Kalender („Privat“, „Arbeit“, „Uni“) sind mehrere Dateien; jeder erscheint als Collection in der Seitenleiste. Welcher offen ist, steht unter `calendarOpen` in den Einstellungen der Bibliothek, wie er gezeigt wird unter `calendarMode` (`monat`, `woche`, `liste`), `calendarShowsAll` und `calendarBirthdays`.

```json
{
  "format": 1,
  "kalender": {
    "id": "…", "name": "Privat", "symbol": "house", "farbe": "blue",
    "termine": [
      {"id": "…", "titel": "Zahnarzt", "start": "2026-12-04T09:30", "ende": "2026-12-04T10:15", "ort": "Praxis Beispiel",
       "notiz": "Karte mitnehmen", "quelle": "manuell", "erstellt": "…", "geaendert": "…"},
      {"id": "…", "titel": "Lauftreff", "start": "2026-12-07T18:30", "ende": "2026-12-07T19:30", "quelle": "manuell",
       "wiederholung": {"art": "woechentlich", "intervall": 2, "wochentage": [1, 4], "bis": "2027-03-31", "ausnahmen": ["2026-12-21"]},
       "erstellt": "…", "geaendert": "…"},
      {"id": "…", "titel": "Weihnachten", "start": "2026-12-24", "ende": "2026-12-26", "quelle": "ics", "uid": "…@beispiel.de",
       "erstellt": "…", "geaendert": "…"}
    ],
    "erstellt": "…", "geaendert": "…"
  }
}
```

- Zeiten sind **Ortszeit ohne Zeitzone** (`yyyy-MM-ddTHH:mm`), so wie ein Mensch „um halb zehn“ sagt. Ein Termin ohne Uhrzeit ist **ganztägig**; dann ist `ende` sein **letzter** Tag (24. bis 26. Dezember), nicht der Tag danach wie in iCalendar. Ein Ende um 24:00 steht als `00:00` des nächsten Tages.
- `wiederholung.art` ist `taeglich`, `woechentlich`, `monatlich` oder `jaehrlich`; `wochentage` zählen von 1 = Montag bis 7 = Sonntag. Es endet mit `bis` (letzter möglicher Tag) oder `anzahl` (so viele Vorkommen, die Ausnahmen mitgezählt) oder nie. Ein monatlicher Termin am 31. fällt in kürzeren Monaten aus, ein jährlicher am 29. Februar in Jahren ohne ihn. `ausnahmen` sind Tage, an denen die Serie nicht stattfindet: gelöschte und einzeln geänderte Vorkommen; ein einzeln geändertes steht als eigener Termin daneben.
- `quelle` ist `manuell` oder `ics` (aus einer Kalenderdatei); `uid` ist die UID der Datei, an der ein erneuter Import den Termin wiedererkennt. Ein in der Datei verschobenes Vorkommen einer Serie (`RECURRENCE-ID`) bekommt `<UID>/<Tag>`.
- Die Termine stehen nach Beginn sortiert, damit ein Git-Diff zeigt, was sich verschoben hat. Gelesen wird nachsichtig: Ein Termin ohne lesbaren Beginn fällt weg, die anderen bleiben.

**Geburtstage** stehen nicht im Kalender, sondern an den Kontakten der Adressbücher; der Kalender zeigt sie beim Anzeigen dazu.

Der **iCalendar-Import** (`.ics` aus Apple Kalender, Google, Outlook) liest UTF-8, UTF-16 und Windows-1252, gefaltete Zeilen, `VEVENT` mit `DTSTART`/`DTEND` oder `DURATION`, `TZID` (auch Windows-Namen wie „W. Europe Standard Time“) und UTC-Zeiten (beides wird Ortszeit), `RRULE` mit `FREQ`, `INTERVAL`, `BYDAY`, `UNTIL`, `COUNT` (weitere Regelteile wie „jeder zweite Dienstag“ gehen verloren), `EXDATE` und `RECURRENCE-ID`. Abgesagte Termine (`STATUS:CANCELLED`) und Erinnerungen (`VALARM`) bleiben draußen. Der Export schreibt iCalendar 2.0 mit Ortszeit ohne Zeitzone und `X-WR-CALNAME`.

## Adressbücher

`Adressbuecher/<id>.json` enthält ein Adressbuch mit allen Kontakten als `{"format": 1, "adressbuch": {…}}`; mehrere Adressbücher sind mehrere Dateien und Collections. Das offene steht unter `addressBookOpen` in den Einstellungen der Bibliothek.

```json
{
  "format": 1,
  "adressbuch": {
    "id": "…", "name": "Privat", "symbol": "person.crop.rectangle.stack", "farbe": "teal",
    "kontakte": [
      {"id": "…", "vorname": "Mara", "nachname": "Beispiel", "firma": "Beispiel GmbH", "position": "Leiterin",
       "emails": [{"bezeichnung": "geschäftlich", "wert": "mara@beispiel.de"}],
       "telefone": [{"bezeichnung": "mobil", "wert": "0170 1234567"}, {"bezeichnung": "Fax", "wert": "030 1234-99"}],
       "adressen": [{"bezeichnung": "privat", "strasse": "Musterweg 1", "plz": "12345", "ort": "Neustadt", "land": "Deutschland"}],
       "geburtstag": "1990-05-17", "webseite": "beispiel.de", "notiz": "…", "etiketten": ["Verein"], "favorit": true,
       "quelle": "manuell", "erstellt": "…", "geaendert": "…"}
    ],
    "erstellt": "…", "geaendert": "…"
  }
}
```

- Leere Felder fehlen. `geburtstag` ist `yyyy-MM-dd` oder ohne Jahr `--MM-dd` (wie vCard); am 29. Februar fällt er in anderen Jahren auf den 28.
- Die `bezeichnung` einer Nummer ist frei; die App bietet `mobil`, `privat`, `geschäftlich`, `Fax`, `andere` an (E-Mail und Adresse: `privat`, `geschäftlich`, `andere`) und übersetzt sie beim Ex- und Import in vCard-Typen.
- `quelle` ist `manuell` oder `vcard`; `uid` die UID der vCard.
- Die Kontakte stehen nach Nachname sortiert (Firmen nach ihrem Namen). Ein kaputter Eintrag kostet nur diesen Kontakt.

Der **vCard-Import** (`.vcf`, Version 2.1, 3.0 und 4.0) liest `N`/`FN`, `ORG`, `TITLE`, `EMAIL`, `TEL` (auch `tel:`-URIs), `ADR`, `BDAY`, `URL`, `NOTE`, `CATEGORIES`, `UID`, Gruppenvorsilben wie `item1.` und Quoted-Printable. Ein Kontakt mit derselben UID, oder demselben Namen und einer gemeinsamen Nummer oder E-Mail-Adresse (oder wo eine Seite keine hat), wird aktualisiert statt verdoppelt; der Favorit bleibt, Etiketten kommen hinzu, Notiz und Geburtstag bleiben, wenn die Karte keine mitbringt. Der Export schreibt vCard 3.0, einen Geburtstag ohne Jahr als `--MMDD`.

## CodeBakery

Eine **CodeBakery** ist ein Ordner `CodeBakery/<id>/` mit echten Dateien: `bakery.json` und `Projekt/` mit dem Web-Projekt, wie es auch ein Browser oder ein anderer Editor öffnet (`index.html`, `style.css`, `script.js`, `Bilder/logo.png` …). Welche Dateien es gibt, steht nur im Ordner, nicht in `bakery.json`.

```json
{
  "format" : 1,
  "bakery" : {
    "id" : "…", "titel" : "Memory Spiel", "offeneDatei" : "script.js",
    "erstellt" : "…", "geaendert" : "…",
    "gespraech" : [
      { "id" : "…", "rolle" : "person", "text" : "Ein Memory-Spiel mit acht Paaren.", "zeit" : "…" },
      { "id" : "…", "rolle" : "ki", "text" : "Das Spiel steht …", "zeit" : "…",
        "aenderungen" : [{ "datei" : "index.html", "art" : "neu" }] }
    ]
  }
}
```

`rolle` ist `person` oder `ki`, `art` ist `neu`, `geaendert` oder `geloescht`. `problem` (optional) sagt, was sich nicht eintragen ließ. Den Code einer Antwort speichert das Gespräch nicht, er steht in den Dateien. `ordner` (optional) ist der Ordner der Seitenleiste.

Erlaubt sind `html`, `htm`, `css`, `js`, `json`, `txt`, `md`, `csv` (je bis 1 MB) und `png`, `jpg`, `jpeg`, `gif`, `webp`, `svg`, `avif`, `ico` (je bis 20 MB), höchstens vier Ebenen tief. Andere, versteckte und verlinkte Dateien (Symlinks) zeigt die App nicht und fasst sie nicht an. Der Stand vor einer Änderung der KI („Zurücknehmen“) liegt nur im Speicher und gilt, bis die Bibliothek geschlossen wird.

In den Einstellungen der Bibliothek stehen `codeBakeryLast` (zuletzt offen) und `codeBakeryAusgeklappt` (in der Seitenleiste ausgefahren). In Git bekommen neue Bibliotheken für `CodeBakery/*/Projekt/**` die Attribute `!diff !merge`: Projektdateien führt Git zeilenweise zusammen, auch `.json`.

## E-Mail

Jedes **Konto** ist ein Ordner `E-Mail/<id>/` mit `konto.json` (`{"format":1,"konto":…}`). Ein Konto enthält kein Geheimnis: App-Passwort oder Microsoft-Refresh-Token liegen im **Schlüsselbund** (generisches Passwort, Dienst `app.llmdesigner.LLMDesigner.email`, Konto = die ID, Inhalt `{"art":"app-passwort"|"oauth","geheimnis":…}`) und gehen beim Entfernen des Kontos mit.

```json
{
  "format" : 1,
  "konto" : {
    "abgeholt" : "2026-12-03T09:15:00Z",
    "abgleich" : { "INBOX" : { "letzteUID" : 4711, "uidValidity" : 41 } },
    "absender" : "Mara Beispiel",
    "adresse" : "mara@icloud.com",
    "anbieter" : "icloud",
    "erstellt" : "…", "geaendert" : "…", "id" : "…",
    "name" : "Privat",
    "signatur" : "Viele Grüße\nMara"
  }
}
```

- `anbieter` ist `gmail`, `applemail`, `outlook` oder `icloud`.
- `mailKonto` gibt es nur bei `applemail`: die ID des Kontos im Programm Apple Mail. Ein Geheimnis gibt es dann nicht, auch nicht im Schlüsselbund.
- `benutzer` steht nur da, wenn der Login nicht die Adresse ist (iCloud nimmt manchmal nur den Teil vor dem „@“).
- `clientID` und `mandant` gibt es nur bei Outlook (Vorgabe `common`).
- `abgleich` merkt sich je Server-Ordner die `uidValidity` und die letzte abgeholte UID. Nummeriert der Server den Ordner neu, beginnt das Abholen wieder bei den neuesten Mails.

Jede **Mail** liegt in `E-Mail/<konto>/Mails/` zweimal: als `<id>.eml`, genau wie sie vom Server kam oder hinausging, und als `<id>.json` (`{"format":1,"mail":…}`) mit dem, was die App daraus gelesen hat:

```json
{
  "format" : 1,
  "mail" : {
    "an" : ["mara@icloud.com"], "antwortAn" : ["Eva Liste <liste@example.org>"], "cc" : ["tom@example.org"],
    "anhaenge" : [{ "groesse" : 48213, "name" : "Rechnung.pdf", "typ" : "application/pdf" }],
    "betreff" : "Ausflug", "datum" : "…", "empfangen" : "…", "erstellt" : "…", "geaendert" : "…",
    "groesse" : 61234, "id" : "…", "konto" : "…", "messageID" : "<t3@example.org>",
    "ordner" : "INBOX", "richtung" : "eingang", "text" : "Wer kommt mit?",
    "uid" : 4711, "uidValidity" : 41, "verweise" : ["<t0@example.org>"], "von" : "Eva <eva@example.org>"
  }
}
```

- Adressen stehen als eine Zeile `Name <adresse>`.
- `richtung` ist `eingang`, `ausgang` oder `entwurf`. Ein Entwurf hat `ordner: "Entwürfe"`, die ID der Mail, auf die er antwortet, in `beantwortetMail` und `vonAgent: true`, wenn ihn ein Agent, ein Chat oder das Terminal geschrieben hat; Anhänge stecken wie sonst in seiner `.eml`. Beim Senden verschwindet er, die gesendete Mail tritt an seine Stelle. Gesendetes hat `ordner: "Gesendet"`, `bcc` und `erledigt: true`.
- `text` ist der Klartext der Mail. Hatte sie nur HTML, ist er daraus gewonnen (`ausHTML: true`), ohne Web-Ansicht und ohne etwas nachzuladen.
- `anhaenge` nennt nur Namen, Typ und Größe; die Anhänge selbst stecken in der `.eml`.
- `erledigt`, `gelesen` und `beantwortet` (die ID der Antwort) gelten nur in der Bibliothek; beim Anbieter bleibt die Mail, wie sie ist. War sie dort beim Abholen schon gelesen, kommt sie mit `gelesen: true`. Fehlt `gelesen` (ältere Mails), zählt Erledigtes und Gesendetes als gelesen.
- Bei `applemail` ist `uid` die Nummer, die Apple Mail der Mail gibt, und `uidValidity` 0. Baut Mail seinen Index neu auf, erkennt die App Mails an der `messageID`.
- `antwortAuf` und `verweise` halten den Verlauf zusammen.
- Von einer Mail über 25 MB steht nur der Kopf in der `.eml`, und `text` sagt das.

Mit Git bleiben die Mails außerhalb des Verlaufs (`/E-Mail/*/Mails/` in `.gitignore`), die Konten nicht.

## Tresor

Ein **Tresor** ist eine mit AES-256 verschlüsselte Bibliothek, für Sicherungen in iCloud oder auf Laufwerken, die andere lesen können. Er ist ein Paket `Name.llmdtresor` (Typ `app.llmdesigner.vault`) mit zwei Dingen:

| Datei | Inhalt |
|---|---|
| `Tresor.json` | `{format, id, salt, rounds, created, encryption}` – nichts Geheimes; `salt` sind 32 Zufallsbytes (Base64), `rounds` die PBKDF2-Runden (600 000) |
| `Bibliothek.sparsebundle` | ein verschlüsseltes macOS-Disk-Image (Sparse Bundle, AES-256, APFS), darin die Bibliothek `Name.llmdlibrary` mit allen Dateien wie gewohnt und `.metadata_never_index` |

Das Passwort ist **nicht** die Passphrase des Images: Die App leitet daraus mit PBKDF2-HMAC-SHA256 und dem Salz 32 Bytes ab (als Hex die Passphrase). Deshalb öffnet auch der Finder das Image mit dem Passwort nicht; nur LLM Designer kann es. Solange die Bibliothek offen ist, ist das Image unter dem temporären Ordner des Benutzers eingebunden (`$TMPDIR/LLMDesigner-Tresor/<id>`, Rechte 0700, `-nobrowse`, nicht im Finder sichtbar); Schließen, Wechseln oder Beenden hängt es aus. Die Passphrase bleibt nur im Speicher (für das erneute Einbinden nach Umbenennen oder Sichern), nie auf der Platte, in einem Protokoll oder einer Action. Ein vergessenes Passwort lässt sich nicht wiederherstellen.

Verschlüsseln kopiert die Bibliothek mit `ditto` in das Image, prüft Anzahl und Größe aller Dateien und legt erst dann das unverschlüsselte Original in den Papierkorb. Die Sicherung („Sicherung anlegen …“) hängt das Image kurz aus und kopiert das ganze Paket verschlüsselt an den gewählten Ort; iCloud lädt bei späteren Sicherungen nur geänderte 8-MB-Stücke hoch. `recentLibraries` merkt sich den Ort des Tresors, nicht den des Images.

## AgentSteps

`AgentSteps/Aufgaben/‹id›.json` ist eine agentische Aufgabe (`{"format":1,"aufgabe":…}`): `titel`, `ziel`, `schritte` (je Schritt `art` = `agent` mit `auftrag`, `werkzeuge`, `runden`, `nachdenken`, oder `action` mit `action` und `parameter`; dazu `beiFehler`), `zeitplan` (`art` = `manuell`, `einmalig`, `taeglich`, `woechentlich`, `intervall`; `uhrzeit`, `wochentage` 1 = Montag, `alleMinuten`, `zeitpunkt`, `nachholen`, `aktiv`, `seit`), `optionen` (`freigabe`, `branch`, `danachRuhezustand`, `modell`) und `herkunft` (`eigen` oder `fremd`). `art` ist `aufgabe` (Standard, fehlt bei älteren) oder `orchestrator`; ein Orchestrator hat statt Schritten `kriterien` (je `id`, `text`, `herkunft` = `person` oder `orchestrator`, `bestaetigt`) und `runden` (1–10, Standard 3). Nur bestätigte Kriterien zählen; die eines Chats oder MCP-Clients und die Vorschläge des Orchestrators werden es erst durch die Person. Aufgaben sind in Git.

`AgentSteps/Protokolle/‹id›.json` ist ein Lauf (`{"format":1,"lauf":…}`): der `plan` beim Start, die `schritte` mit `zustand`, `satz`, kurzer `ausgabe`, `aufrufe` (Action, Ziel, ok) und `commit`, die `ergebnisse`, eine offene `frage`, `branch`, `ausgangsbranch`, `ausgangscommit`, `mergecommit`, `agent` (die Nummer des Agenten, solange er arbeitete) und das `protokoll` (Zeit, Art, Satz; höchstens 600 Zeilen). Der Lauf eines Orchestrators hat `orchestrierung`: `phase` (`denkt`, `kriterien`, `agenten`, `prueft`, `haengt`, `fertig`), `runde`, `hoechstens`, `ueberlegung`, die geltenden `kriterien`, einen offenen `vorschlag`, die `agenten` (je `titel`, `auftrag`, `werkzeuge`, `welle`, `runde`, `lauf`, `agent`) und die `pruefungen` (je `runde`, `urteile` mit `kriterium`, `erfuellt`, `begruendung`, und `zusammenfassung`). Jeder seiner Agenten ist ein eigener Lauf mit `orchestrator` = ID des Orchestrator-Laufs. Inhalte stehen nicht darin. Protokolle sind nicht in Git, weil sie sich bei jedem Schritt ändern. Es bleiben die letzten 120. Einzelheiten: [AgentSteps](plan/AgentSteps.md).

`AgentSteps/Protokolle/Aktivitaet/‹JJJJ-MM-TT›.log` ist das Aktivitätsprotokoll aller Agenten, reiner Text (UTF-8), eine Datei pro Tag, nur angehängt. Kopf: drei Zeilen mit `#` (Datum, App- und macOS-Version, Zeitzone der Uhrzeiten, Spalten). Danach ein Eintrag pro Zeile: `JJJJ-MM-TT HH:MM:SS.mmm  STUFE  bereich  [Agent n · lauf ‹8 Zeichen der ID› · schritt n · job ‹8 Zeichen›]  Text`, Stufe `INFO`, `WARNUNG`, `FEHLER` oder `ABBRUCH`; Bereiche u. a. `lauf`, `lauf/‹art›` (die Zeilen des Laufprotokolls), `ki-schritt`, `werkzeug`, `action`, `anfrage`, `job`, `rückfrage`, `terminal`, `planer`, `app`. Zeilenumbrüche im Text werden zu ` ⏎ `; Einzelheiten folgen eingerückt mit `    ↳ `. Er kann Auszüge aus Antworten des Modells und Parametern von Aufrufen enthalten (fremder Text), nie API-Schlüssel; keine Action liest ihn, kein Modell bekommt ihn. Ein Tag hört bei 20 MB auf; Tage älter als 30 Tage löscht die App beim Öffnen der Bibliothek. Liegt im Ordner der Protokolle und ist damit nicht in Git.

## Git

Ist Git eingeschaltet, ist die Bibliothek selbst das Repository (`.git/` im Paket). Die App legt `.gitignore` und `.gitattributes` an; beide darf man ändern. Nicht versioniert werden `Einstellungen.plist` (enthält API-Schlüssel), `Chats/`, `ChatFolders.json`, `Attachments/`, `Personas/`, die Mails unter `E-Mail/*/Mails/` (auch in Repositories von vorher: die App trägt die Regel beim Start einmal nach), `SidebarStacks.json`, `llmd.token`/`llmd.sock`, `Podcasts/*/Schnipsel/`, `AgentSteps/Protokolle/`, die Schnappschüsse von Aufträgen und Dateien über 50 MB (die App trägt sie unter einer eigenen Überschrift in `.gitignore` ein). Commits der App haben unter dem Betreff eine Zeile je Ding (`- Dokument „Hausarbeit“: 2 Absätze geändert`); Commits von Agenten (AgentSteps) zusätzlich die Trailer `Auftrag:`, `Schritt:` und `Lauf:`; jeder Lauf arbeitet auf einem Branch `agent/‹titel›-‹kurz-id›`, der am Ende mit einem Merge-Commit zurückkommt. Ein optionaler `pre-commit`-Hook ruft `llmd git flush` auf; die App selbst ruft Git immer ohne Hooks auf. In `.git/config` steht der Merge-Treiber der App (`merge.llmd.driver = "…/Contents/Helpers/llmd" git merge-file %O %A %B %P`), den `.gitattributes` für `Documents/*.md` und `*.json` nennt; fehlt er (Klon auf einem anderen Mac), führt Git zeilenweise zusammen, und die App repariert Dateien mit Konfliktmarken beim nächsten Lesen. Den Wert schreibt die App bei jedem Start selbst; andere Programme startende Einstellungen in `.git/config` lehnt sie ab.
