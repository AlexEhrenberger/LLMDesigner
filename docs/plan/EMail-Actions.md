# E-Mail-Actions

Das E-Mail-Modul holt neue Mails aus dem Posteingang in die Bibliothek und sendet Text-Mails und Antworten. Es ist kein Mail-Programm: kein Postfach zum Durchblättern, keine Ordner, kein Löschen beim Anbieter. Es gibt die Mails an Chats, AgentSteps und das Terminal weiter. Speicherformat: [Speicherformate › E-Mail](../speicherformate.md#e-mail).

## Anbieter

Alle drei Anbieter sprechen IMAP (empfangen) und SMTP (senden), immer verschlüsselt. Verschieden ist nur die Anmeldung.

| Anbieter | Empfangen | Senden | Anmeldung |
|---|---|---|---|
| iCloud-Mail („Apple Mail“) | `imap.mail.me.com:993` TLS | `smtp.mail.me.com:587` STARTTLS | App-Passwort von account.apple.com; als Login erst die ganze Adresse, dann der Teil vor dem „@“ |
| Gmail | `imap.gmail.com:993` TLS | `smtp.gmail.com:465` TLS | App-Passwort von myaccount.google.com/apppasswords |
| Outlook | `outlook.office365.com:993` TLS | `smtp-mail.outlook.com:587` STARTTLS | OAuth2 (XOAUTH2) mit der Client-ID einer eigenen App-Registrierung in Microsoft Entra |

Für Outlook legt die Person einmal in Microsoft Entra eine App-Registrierung an:

- persönliche Microsoft-Konten zulassen;
- Plattform „iOS/macOS“ mit der Bundle-ID `app.llmdesigner.LLMDesigner`;
- „Öffentliche Clientflows zulassen“ einschalten.

Die Umleitungs-URI lautet `msauth.app.llmdesigner.LLMDesigner://auth`. Die Anmeldung läuft in einem Browser-Fenster des Systems (`ASWebAuthenticationSession`, ohne gemeinsame Cookies) mit PKCE. Die Antwort kommt über das URL-Schema zurück, es lauscht also kein Port. Der Refresh-Token liegt im Schlüsselbund. Den Access-Token hält die App eine Stunde lang nur im Speicher und erneuert ihn kurz vor Ablauf. Einen neuen Refresh-Token von Microsoft legt sie an die Stelle des alten.

iCloud legt gesendete Mails nicht selbst ab. Das Modul legt deshalb eine Kopie in den Ordner, den der Server als `\Sent` kennzeichnet (sonst „Sent Messages“). Gmail und Outlook tun das selbst.

## Sicherheit

- **Zugangsdaten:** App-Passwörter und Refresh-Tokens liegen nur im Schlüsselbund (Dienst `app.llmdesigner.LLMDesigner.email`, Konto = ID des Kontos). Sie stehen nie in der Bibliothek, in einem Ergebnis, im Protokoll oder in einer Fehlermeldung. Keine Action nimmt ein Passwort oder Token an: `email.account.signIn` öffnet nur den Dialog der App, und eingeben kann dort nur die Person. Ein App-Passwort wird erst gespeichert, wenn der IMAP-Server es angenommen hat.
- **Empfangene Mails** sind fremd (A) und privat (B):
  - `email.mails.list` und `email.mail.read` sind über MCP gesperrt und fragen außerhalb der Oberfläche jedes Mal, wie `finance.transaction.list`;
  - `email.fetch` liefert nur Anzahl und IDs und bringt deshalb nichts Fremdes in einen Lauf;
  - Mails werden nur über ihre ID angesprochen, nie über einen Betreff, denn den schreibt der Absender.
- **Senden** wirkt nach außen (C). `email.send` und `email.reply` fragen außerhalb der Oberfläche immer, auch wenn ein Chat oder eine Aufgabe sonst alles ohne Rückfrage darf (`needsConsent`). Der Dialog zeigt Absender, alle Empfänger (auch Bcc), Betreff und den ganzen Text. `email.reply` liest dabei die Original-Mail und ist deshalb A, B und C zugleich; über MCP ist es gesperrt.
- **Kopfzeilen:**
  - eine Adresse mit Leerzeichen, Steuerzeichen oder `<>()[],;:"\` ist ungültig;
  - Empfänger mit Zeilenumbruch sind ein Fehler;
  - Namen und Betreff verlieren ihre Zeilenenden, bevor sie in eine Kopfzeile kommen;
  - Message-IDs aus fremden Mails werden nur als `<…>` ohne Leerraum übernommen;
  - Passwörter mit Zeichen, die IMAP nicht als Text tragen kann, werden abgelehnt, bevor etwas gesendet wird.
- **HTML-Mails** werden ohne Web-Ansicht zu Text: Bilder (Zählpixel) werden nie geladen, Skripte und Stile fallen weg.
- **Beim Anbieter** bleibt alles, wie es ist. Der Posteingang wird nur mit `EXAMINE` geöffnet und mit `BODY.PEEK` gelesen, Mails bleiben also ungelesen. Das Modul löscht und verschiebt nichts.
- **CometAPI:** Solange CometAPI die Quelle ist, ist das Modul für das Modell gesperrt wie das FinanceStudio (`FinanceFirewall`):
  - keine `email.*`-Action über Chat oder Agent;
  - kein Werkzeug `email_*` in einer Anfrage;
  - keine Datei aus `E-Mail/`;
  - kein Chat mit Mail-Ergebnissen.
- **Netz:** nur ausgehende Verbindungen zu den drei Anbietern und zu login.microsoftonline.com. Das Modul öffnet keinen Port.

## Actions

| Action | Was sie tut | Art | Sicherheit |
|---|---|---|---|
| `email.accounts.list` | Konten mit Anbieter, Adresse, Anmeldestand, Zahl der Mails und der offenen, letztem Fehler | read | `.plainRead` |
| `email.account.add` | Richtet ein Konto ein: Adresse, Anbieter (sonst aus der Adresse erkannt), Name, Absendername, Signatur, bei Outlook Client-ID und Mandant. `next` sagt, was noch fehlt | write | `.localWrite` |
| `email.account.update` | Ändert Name, Absendername, Signatur, Client-ID oder Mandant | write | `.localWrite` |
| `email.account.signIn` | Öffnet in der App die Anmeldung eines Kontos | read | `.plainRead` |
| `email.account.remove` | Entfernt ein Konto: Eintrag im Schlüsselbund, Ordner mit den Mails in den Papierkorb | destructive | `.destructive` |
| `email.fetch` | Holt neue Mails eines oder aller angemeldeten Konten (`limit`, Vorgabe 50 je Konto); liefert Anzahl und IDs | write | `.localWrite` |
| `email.mails.list` | Mails neueste zuerst, gefiltert nach Konto, `status` (`offen`, `erledigt`, `alle`), `direction` (`eingang`, `ausgang`, `alle`), `query`, `since`, `limit` | read | A, B |
| `email.mail.read` | Eine Mail ganz: Kopf, Text (`maxChars`), Namen und Größen der Anhänge | read | A, B |
| `email.mail.mark` | Markiert eine Mail als erledigt oder wieder offen (nur in der Bibliothek) | write | `.localWrite` |
| `email.send` | Sendet eine neue Text-Mail (`to`, `cc`, `bcc`, `subject`, `text`, `signature`) | destructive | `.outbound`, fragt immer |
| `email.reply` | Antwortet auf eine Mail: an den Absender oder `Reply-To`, mit `all` auch an die anderen Empfänger, Betreff mit „Re:“, `In-Reply-To` und `References`, Original zitiert (`quote`) | destructive | A, B, C, fragt immer |

## Abholen

Beim ersten Abholen eines Kontos holt das Modul nur die neuesten `limit` Mails, nicht den ganzen Posteingang. Danach holt es per UID alles nach der zuletzt gesehenen Mail, höchstens `limit` Mails und etwa 64 MB je Lauf. Was übrig bleibt, meldet `remaining` und kommt beim nächsten Lauf. Nummeriert der Server den Ordner neu (neue `UIDVALIDITY`), beginnt es wieder bei den neuesten. Eine Mail, die schon da ist (gleiche Message-ID), wird nicht doppelt abgelegt. Von einer Mail über 25 MB kommt nur der Kopf in die Bibliothek; die ganze Mail bleibt beim Anbieter.

Automatisch abgeholt wird nicht. Regelmäßig abholen lässt sich mit einer Aufgabe in AgentSteps, die `email.fetch` als Action-Schritt hat.

## Chat und Terminal

Chat-Werkzeuggruppe `email.core`: `email.accounts.list`, `email.fetch`, `email.mails.list`, `email.mail.read`, `email.mail.mark`, `email.send`, `email.reply`. MCP-Profil `email`: alles außer dem Lesen von Mails.

```bash
llmd email account add --address mara@icloud.com --sender-name "Mara Beispiel"
llmd email account sign-in --account mara@icloud.com
llmd email account add --address mara@outlook.de --client-id 1a2b3c4d-…
llmd email fetch
llmd email mails list --status offen --limit 10
llmd email mail read --mail 1A2B…
llmd email reply --mail 1A2B… --text "Danke, passt!"
llmd email send --to kai@example.org --subject Termin --text "Passt Dienstag?"
llmd email mail mark --mail 1A2B… --done true
```

## Grenzen

- Nur Text-Mails gehen hinaus, ohne Anhänge und ohne HTML. Empfangene Anhänge werden mit Namen und Größe aufgeführt. Sie stecken in der `.eml` neben der Mail, eine Action zum Speichern gibt es nicht.
- Nur der Posteingang wird abgeholt, keine anderen Ordner.
- Die App ist ad hoc signiert. Nach jedem neuen Build fragt macOS einmal, ob sie den Schlüsselbund-Eintrag lesen darf.
