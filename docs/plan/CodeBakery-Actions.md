# CodeBakery-Actions

Eine CodeBakery enthält ein Web-Projekt aus HTML, CSS, JavaScript und Grafiken. Inhalte lesen gilt als fremd, weil Code und Antworten des Modells von überall stammen können. **Es gibt keine Action, die ein Projekt startet**: Der Play-Knopf gehört dem Menschen. Dateinamen prüft `BakeryPath.checked`: nur Web-Dateien, nichts außerhalb von `Projekt/`, keine versteckten Dateien. Code, der Pakete oder Skripte aus dem Netz lädt, lehnt `BakeryRules.externalPackage` ab. Speicherformat: [Speicherformate › CodeBakery](../speicherformate.md#codebakery).

| Action | Was sie tut | Art | Sicherheit |
|---|---|---|---|
| `bakery.list` | Listet die CodeBakerys mit ihren Dateien | read | `.plainRead` |
| `bakery.read` | Zeigt eine CodeBakery: ihre Dateien und das Gespräch mit der KI | read | `.foreignRead` |
| `bakery.create` | Legt eine leere CodeBakery an | write | `.localWrite` |
| `bakery.rename` | Benennt eine CodeBakery um | write | `.localWrite` |
| `bakery.delete` | Legt eine CodeBakery mit allen Dateien in den Papierkorb | destructive | `.destructive` |
| `bakery.file.read` | Liest eine Code- oder Textdatei | read | `.foreignRead` |
| `bakery.file.write` | Schreibt eine ganze Datei, neu oder als Ersatz; Code wird dabei formatiert | write | `.localWrite` |
| `bakery.file.replace` | Ersetzt ganze Zeilen einer Datei; der Suchtext muss genau einmal vorkommen | write | `.localWrite` |
| `bakery.file.rename` | Benennt eine Datei um oder verschiebt sie; Verweise in anderen Dateien bleiben unverändert | write | `.localWrite` |
| `bakery.file.delete` | Legt eine Datei in den Papierkorb | destructive | `.destructive` |
| `bakery.image.add` | Kopiert eine Grafik in den Ordner `Bilder`; die Antwort nennt den Pfad für den Code | write | `.localWrite` |
| `bakery.format` | Formatiert HTML, CSS und JavaScript (nur Leerraum) | write | `.localWrite` |
| `bakery.studio.open` | Öffnet CodeBakery, auf Wunsch bei einem Projekt und einer Datei | read | `.plainRead` |
| `bakery.studio.close` | Schließt CodeBakery | read | `.plainRead` |
