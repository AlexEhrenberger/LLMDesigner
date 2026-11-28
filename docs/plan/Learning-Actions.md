# Learning-Actions

Learning Studio: Learning Studios, Disziplinen, Kurse, Karten, Lernen, Pausen, Material, Modell-Hilfe. Disziplinen, Pausen, Einstellungen und Studium gehören zum **geöffneten** Learning Studio; Kurse findet jede Action in allen Studios. Kurse lesen gilt als fremd (Material aus PDFs, Karten von Agenten). Speicherformat: [Speicherformate › Learning Studio](../speicherformate.md#learning-studio).

| Action | Was sie tut | Art | Sicherheit |
|---|---|---|---|
| `learning.overview` | Lernfortschritt des geöffneten Learning Studios im Überblick (`studio`, `otherStudios`): Disziplinen mit Wachstum ihres Baums, Kurse mit fälligen und gelernten Karten, Tage in Folge, Pausen | read | `learningRead` |
| `learning.studios.list` | Listet die Learning Studios (z. B. Studium, Sprachen) mit Disziplinen und Kursen; `open` ist das geöffnete | read | `.plainRead` |
| `learning.studios.create` | Legt ein weiteres Learning Studio an (eigener Garten, Einstellungen, Pausen) und macht es zum geöffneten | write | `.localWrite` |
| `learning.studios.select` | Macht ein Learning Studio zum geöffneten, auf Wunsch auch in der App (`open`) | write | `.localWrite` |
| `learning.discipline.create` | Legt eine Disziplin an (ein Baum im Garten), z. B. Psychologie | write | `.localWrite` |
| `learning.discipline.update` | Ändert Name, Baumart oder Farbe einer Disziplin | write | `.localWrite` |
| `learning.discipline.delete` | Entfernt eine Disziplin; ihre Kurse bleiben ohne Disziplin erhalten | destructive | `.destructive` |
| `learning.course.list` | Listet Kurse mit Karten, Fälligen, Fortschritt und Prüfungstermin | read | `learningRead` |
| `learning.course.create` | Legt einen Kurs an, auf Wunsch in einer Disziplin (die es noch nicht gibt, entsteht) und mit Prüfungstermin | write | `.localWrite` |
| `learning.course.read` | Liest einen Kurs: Statistik, Material, Verknüpfungen und (mit cards) die Karten | read | `learningRead` |
| `learning.course.update` | Ändert Name, Beschreibung, Disziplin, Credit Points, Prüfungsform, Prüfungstermin oder Abschluss eines Kurses | write | `.localWrite` |
| `learning.course.delete` | Legt einen Kurs mit Karten und Material in den Papierkorb | destructive | `.destructive` |
| `learning.lesson.list` | Listet die Lektionen eines Kurses: Abschnitte, Seiten, fällige und alle Karten, was erstellt ist und die letzte Testnote | read | `learningRead` |
| `learning.lesson.create` | Legt eine Lektion in einem Kurs an (am Ende oder an einer Stelle ab 1) | write | `.localWrite` |
| `learning.lesson.update` | Ändert Titel oder Abstract einer Lektion oder verschiebt sie an eine andere Stelle | write | `.localWrite` |
| `learning.lesson.delete` | Entfernt eine Lektion; ihre Karten und ihr Material bleiben im Kurs, ihre Dokumente in der Seitenleiste | destructive | `.destructive` |
| `learning.build.start` | Erstellt Lektionen aus dem Skript (PDF-Material des Kurses): Gliederung aus der PDF, dann je Lektion Lernnotizen, Zusammenfassung, Karten, Inhaltsanalyse und Präsentation mit Moderatorenkarten; läuft im Hintergrund | write | `ActionSecurity(readsUntrusted: true` |
| `learning.build.status` | Zeigt, woran die Kurserstellung gerade arbeitet: Lektion, Schritt, Fortschritt, wartende Lektionen und Fehler | read | `.plainRead` |
| `learning.build.cancel` | Hält die Kurserstellung an (eines Kurses oder ganz); Fertiges bleibt | write | `.localWrite` |
| `learning.test.list` | Ergebnisse der KI-Tests eines Kurses oder einer Lektion: Note A–F, Prozent, Einschätzung und (mit details) die Fragen | read | `learningRead` |
| `learning.card.add` | Legt eine Karteikarte an (Vorderseite: Frage, Rückseite: Antwort), auf Wunsch in einer Lektion | write | `.localWrite` |
| `learning.card.addMany` | Legt viele Karten an: als Liste {front, back} oder als Text mit einer Karte je Zeile (Frage ; Antwort) | write | `.localWrite` |
| `learning.card.update` | Ändert eine Karte, stellt sie zurück (suspended) oder setzt ihren Lernstand zurück (reset) | write | `.localWrite` |
| `learning.card.delete` | Löscht eine Karte mit ihrem Lernverlauf | destructive | `.destructive` |
| `learning.due` | Was jetzt zu lernen ist (in Reihenfolge, auch nur einer Lektion); ohne answers nur die Vorderseiten, so kann der Chat abfragen und dann mit learning.review bewerten | read | `learningRead` |
| `learning.review` | Bewertet die Antwort auf eine Karte (nochmal, schwer, gut, leicht oder 1–4) und plant sie neu | write | `.localWrite` |
| `learning.stats` | Statistik eines Kurses: Karten je Stand, Behaltensrate, Antworten der letzten 30 Tage, Fälligkeiten der nächsten 14 | read | `learningRead` |
| `learning.pause` | Plant eine Lernpause (Urlaub) für alles, eine Disziplin oder einen Kurs; danach rücken die Karten um die Pausenlänge weiter | write | `.localWrite` |
| `learning.resume` | Beendet alle laufenden Lernpausen jetzt; die Karten rücken um die Pausenlänge weiter | write | `.localWrite` |
| `learning.settings` | Zeigt oder ändert den Lernalgorithmus (fsrs, sm2), die Behaltensrate, die Tagesgrenzen und ob die Bibliothek das Studium zeigt (`showsStudy`; beim ersten Mal werden die Pflichtmodule angelegt) | write | `.localWrite` |
| `learning.material.add` | Hinterlegt Material: einen Link (YouTube wird erkannt), eigenen Text oder eine Quelle aus Citation Studio (Citekey) | write | `.localWrite` |
| `learning.link.add` | Verknüpft ein Dokument, eine Präsentation, ein Note, einen Chat, ein Projekt oder einen Teil einer Romanwelt mit einem Kurs | write | `.localWrite` |
| `learning.ai.cards` | Lässt das lokale Modell Karteikarten aus Material des Kurses (oder dem ganzen Kurs) erstellen | write | `ActionSecurity(readsUntrusted: true` |
| `learning.ai.sheet` | Lässt das lokale Modell einen Lernzettel (Writer-Dokument) aus Material des Kurses schreiben; er wird mit dem Kurs verknüpft | write | `ActionSecurity(readsUntrusted: true` |
| `learning.studio.open` | Öffnet Learning Studio: den Garten, einen Kurs oder eine Lektion (Inhaltsanalyse, Dokumente, Ressourcen, Test), auf Wunsch gleich zum Lernen, oder das Studium (`study`: `module`, `stundenplan`, `monatsplan`) | read | `.plainRead` |
| `learning.studio.close` | Schließt Learning Studio | read | `.plainRead` |
