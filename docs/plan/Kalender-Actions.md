# Kalender-Actions

Kalender: mehrere Kalender (Privat, Arbeit, Uni …), jeder mit Terminen, Serien und Ausnahmen. Ohne `calendar` nimmt jede Action den zuletzt geöffneten; `calendar.events.list` und `calendar.free` ohne `calendar` alle. Geburtstage stehen nicht im Kalender, sondern kommen aus den Adressbüchern ([Adressbuch-Actions](Adressbuch-Actions.md)). Speicherformat: [Speicherformate › Kalender](../speicherformate.md#kalender).

**Sicherheit.** Termine zu lesen gilt als **private Daten** (B) und ist über MCP gesperrt, wie Kontodaten. Termine, die aus einer `.ics`-Datei kommen, hat jemand anderes geschrieben (Einladungen, abonnierte Kalender): Wer sie liest, liest zugleich **Fremdes** (A), und ein Lauf, der das getan hat, fragt vor allem, was nach außen wirkt oder zerstört. Der Kalender weiß das je Termin (`quelle`), selbst angelegte Termine sind nur privat. Eine `.ics`-Datei einzulesen fragt über Chat, MCP und bei Agenten immer, weil sonst jede Datei der Festplatte in die App käme; ein Export schreibt in den Exportordner und zählt als Wirkung nach außen.

Tage nehmen `2026-12-04`, `04.12.2026`, `heute`, `morgen`, `übermorgen`; Uhrzeiten `09:30`. Ohne `time` ist ein Termin ganztägig, ohne Ende dauert er eine Stunde. Zeiträume: `--from`/`--to`, `--days` ab `--from` oder `--period tag|woche|monat|jahr` um `--date`. Wiederholung: `--repeat taeglich|woechentlich|monatlich|jaehrlich|nie`, `--interval`, `--weekdays mo,mi`, `--until` oder `--count`. Ein Termin ist seine ID oder sein eindeutiger Titel; `--occurrence` nennt den Tag eines Vorkommens, wenn nur dieser eine Tag einer Serie gemeint ist.

| Action | Was sie tut | Art | Sicherheit |
|---|---|---|---|
| `calendar.calendars.list` | Listet die Kalender mit Farbe und Zahl der Termine; `open` ist der zuletzt geöffnete | read | `.plainRead` |
| `calendar.calendars.create` | Legt einen weiteren Kalender an; er steht in den Collections der Seitenleiste | write | `.localWrite` |
| `calendar.calendars.update` | Benennt um, ändert Farbe und Symbol | write | `.localWrite` |
| `calendar.calendars.delete` | Legt einen Kalender mit allen Terminen in den Papierkorb (rückgängig machbar) | destructive | `.destructive` |
| `calendar.events.list` | Termine eines Zeitraums (Vorgabe: 14 Tage) aus allen Kalendern oder einem, Serien aufgelöst, mit `--query`, auf Wunsch mit Geburtstagen | read | `.sensitiveRead` (B); A, wenn ein gewählter Kalender importierte Termine hat |
| `calendar.event.read` | Ein Termin mit Ort, Notiz, Wiederholung und Ausnahmen | read | `.sensitiveRead` (B); A bei importierten Terminen |
| `calendar.event.add` | Trägt einen Termin ein, auch als Serie | write | `.localWrite` |
| `calendar.event.update` | Ändert nur, was angegeben ist; mit `occurrence` nur diesen Tag einer Serie (er wird ein eigener Termin), mit `moveTo` in einen anderen Kalender | write | `.localWrite` |
| `calendar.event.delete` | Löscht einen Termin; mit `occurrence` nur diesen Tag einer Serie | destructive | `.destructive` |
| `calendar.free` | Freie Zeiten zwischen den Terminen (Vorgabe: 7 Tage, 08:00–18:00, mindestens 30 Minuten, ohne Wochenende) | read | `.sensitiveRead` (B) |
| `calendar.import.ics` | Liest eine `.ics`-Datei (`file`) oder ihren Inhalt (`text`) in einen Kalender; vorhandene Termine (gleiche UID) werden aktualisiert | write | A, lokal; eine Datei, die Chat, MCP oder ein Agent nennen, fragt immer |
| `calendar.export.ics` | Schreibt einen Kalender als `.ics` (iCalendar 2.0) | destructive | `.outbound`, im Exportordner wie die anderen Exporte |
| `calendar.studio.open` | Zeigt einen Kalender in der App: Monat, Woche oder Liste um einen Tag, auf Wunsch mit einem Termin im Editor | read | `.plainRead` |

Chat-Werkzeuggruppe `calendar.core`: `calendar.calendars.list`, `calendar.events.list`, `calendar.event.read`, `calendar.event.add`, `calendar.event.update`, `calendar.event.delete`, `calendar.free`, `calendar.studio.open`.

MCP-Profil `calendar`: nur, was keine Termine liest (Kalender verwalten, eintragen, ändern, importieren, exportieren, anzeigen). Wie bei `finance` weist MCP alles Private vor der Prüfung ab.

```bash
llmd calendar calendars create --name Arbeit --color orange
llmd calendar events list --period woche
llmd calendar events list --from heute --days 30 --birthdays true
llmd calendar event add --title Zahnarzt --date 2026-12-04 --time 09:30 --duration 45 --location Praxis
llmd calendar event add --title Seminar --date 2027-04-12 --time 10:00 --end-time 11:30 --repeat woechentlich --weekdays mo,mi --until 2027-07-16
llmd calendar event update --event Seminar --occurrence 2027-05-03 --time 14:00
llmd calendar event delete --event Seminar --occurrence 2027-05-24
llmd calendar free --days 5 --minutes 60
llmd calendar import ics --file ~/Downloads/Feiertage.ics --calendar Privat
llmd calendar export ics --calendar Arbeit
llmd calendar studio open --mode woche --date morgen
```
