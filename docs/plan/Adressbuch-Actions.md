# Adressbuch-Actions

Adressbuch: mehrere Adressbücher (Privat, Arbeit, Verein …), jedes mit Kontakten. Ohne `book` nimmt jede Action das zuletzt geöffnete; `contacts.contact.list` und `contacts.birthdays` ohne `book` alle. Den Kalender gibt es als eigenes Modul ([Kalender-Actions](Kalender-Actions.md)); er zeigt die Geburtstage der Kontakte mit an. Speicherformat: [Speicherformate › Adressbücher](../speicherformate.md#adressbücher).

**Sicherheit.** Kontakte zu lesen gilt als **private Daten** (B) und ist über MCP gesperrt: Nummern, Anschriften und Geburtstage anderer Menschen gehören nicht in fremde Werkzeuge. Kontakte aus einer `.vcf`-Datei hat jemand anderes geschrieben (eine Karte aus einer Mail, ein Export vom Telefon), und eine Notiz darin kann Anweisungen enthalten: Wer sie liest, liest zugleich **Fremdes** (A). Das Adressbuch weiß das je Kontakt (`quelle`). Eine `.vcf`-Datei einzulesen fragt über Chat, MCP und bei Agenten immer; ein Export schreibt in den Exportordner und zählt als Wirkung nach außen.

Ein Kontakt ist seine ID oder sein eindeutiger Name (auch nur die Firma). `--name "Mara Beispiel"` teilt am letzten Leerzeichen in Vor- und Nachname; `--first-name` und `--last-name` setzen beides genau. Telefonnummern und E-Mail-Adressen nehmen eine Bezeichnung vor einem Doppelpunkt (`"mobil: 0170 1234567"`); `--phones` und `--emails` ersetzen die Liste, `--add-phones` und `--add-emails` ergänzen sie. Eine Anschrift geht als eine Zeile (`--address "Musterweg 1, 12345 Neustadt"`) oder in Teilen. Geburtstage nehmen `1990-05-17`, `17.05.1990` oder ohne Jahr `17.05.`.

| Action | Was sie tut | Art | Sicherheit |
|---|---|---|---|
| `contacts.books.list` | Listet die Adressbücher mit der Zahl ihrer Kontakte; `open` ist das zuletzt geöffnete | read | `.plainRead` |
| `contacts.books.create` | Legt ein weiteres Adressbuch an; es steht in den Collections der Seitenleiste | write | `.localWrite` |
| `contacts.books.update` | Benennt um, ändert Farbe und Symbol | write | `.localWrite` |
| `contacts.books.delete` | Legt ein Adressbuch mit allen Kontakten in den Papierkorb (rückgängig machbar) | destructive | `.destructive` |
| `contacts.contact.list` | Sucht nach Name, Firma, E-Mail, Nummer (auch ohne Leerzeichen), Ort oder Gruppe; `--favorites`, `--label` | read | `.sensitiveRead` (B); A, wenn ein Adressbuch importierte Kontakte hat |
| `contacts.contact.read` | Ein Kontakt mit allen Nummern, E-Mail-Adressen, Anschriften, Geburtstag und Notiz | read | `.sensitiveRead` (B); A bei importierten Kontakten |
| `contacts.contact.add` | Legt einen Kontakt an (Name oder Firma genügt) | write | `.localWrite` |
| `contacts.contact.update` | Ändert nur, was angegeben ist; `moveTo` verschiebt in ein anderes Adressbuch | write | `.localWrite` |
| `contacts.contact.delete` | Löscht einen Kontakt (rückgängig machbar) | destructive | `.destructive` |
| `contacts.birthdays` | Die nächsten Geburtstage (Vorgabe: 30 Tage) mit dem Alter, das jemand wird | read | `.sensitiveRead` (B); A wie bei `contact.list` |
| `contacts.import.vcf` | Liest vCards 2.1, 3.0 oder 4.0 (`file` oder `text`); ein Kontakt, den es schon gibt (gleiche UID, oder gleicher Name und eine gemeinsame Nummer oder Adresse), wird ergänzt | write | A, lokal; eine Datei, die Chat, MCP oder ein Agent nennen, fragt immer |
| `contacts.export.vcf` | Schreibt ein Adressbuch oder einzelne Kontakte (`contacts`) als vCard 3.0 | destructive | `.outbound`, im Exportordner wie die anderen Exporte |
| `contacts.studio.open` | Zeigt ein Adressbuch in der App, auf Wunsch mit einem Kontakt oder einer Suche | read | `.plainRead` |

Chat-Werkzeuggruppe `contacts.core`: `contacts.books.list`, `contacts.contact.list`, `contacts.contact.read`, `contacts.contact.add`, `contacts.contact.update`, `contacts.birthdays`, `contacts.studio.open`.

MCP-Profil `contacts`: nur, was keine Kontakte liest (Adressbücher verwalten, Kontakte anlegen, ändern, importieren, exportieren, anzeigen). MCP weist alles Private vor der Prüfung ab.

```bash
llmd contacts books create --name Verein --color green
llmd contacts contact add --name "Mara Beispiel" --phones "mobil: 0170 1234567" --emails "privat: mara@example.org" --birthday 17.05.1990
llmd contacts contact add --company "Beispiel Bäckerei" --address "Hauptstraße 3, 12345 Neustadt" --labels Einkauf
llmd contacts contact update --contact "Mara Beispiel" --add-phones "privat: 030 123456" --move-to Verein
llmd contacts contact list --query Neustadt
llmd contacts birthdays --days 14
llmd contacts import vcf --file ~/Downloads/Kontakte.vcf
llmd contacts export vcf --book Arbeit
llmd contacts studio open --contact "Mara Beispiel"
```
