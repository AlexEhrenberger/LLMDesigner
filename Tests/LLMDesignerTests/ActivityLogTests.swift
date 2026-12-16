import Foundation
import LLMDProtocol
import Testing
@testable import LLMDesigner

/// The agents' activity log on its own: a file per day, keys taken out, old days gone, errors with their details,
/// and the runs' lines and stops as AgentSteps hands them over. Each test writes into a folder of its own.
@Suite("Aktivitätsprotokoll")
struct ActivityLogTests {
    private static let day = ISO8601DateFormatter().date(from: "2026-12-16T09:30:00Z")!

    private func root() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ActivityLogTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func text(_ log: ActivityLog) throws -> String {
        log.flush()
        return try log.files.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
    }

    @Test func writesADayFileWithHeaderContextAndDetails() throws {
        let log = ActivityLog(root: root(), now: { Self.day })
        let run = UUID()
        log.info("lauf", "Beginnt: „Neutral“", ActivityLog.Context(agent: "Agent 2", run: run, step: 3))
        log.error("anfrage", "Modellanfrage fehlgeschlagen\nzweite Zeile", details: ["Fehler: kaputt", "mehr\nund mehr"])

        let files = log.files
        #expect(files.map(\.lastPathComponent).count == 1)
        #expect(files.first?.path.contains("AgentSteps/Protokolle/Aktivitaet/") == true, "im Ordner, den Git auslässt")
        let content = try text(log)
        #expect(content.hasPrefix("# LLM Designer – Aktivitätsprotokoll der Agenten"))
        #expect(content.contains("INFO     lauf       [Agent 2 · lauf \(ActivityLog.short(run)) · schritt 3]  Beginnt: „Neutral“"))
        #expect(content.contains("FEHLER   anfrage    Modellanfrage fehlgeschlagen ⏎ zweite Zeile"), "ein Eintrag bleibt eine Zeile")
        #expect(content.contains("\n    ↳ Fehler: kaputt\n"))
        #expect(content.contains("\n    ↳ mehr\n      und mehr\n"))
        #expect(content.components(separatedBy: "# LLM Designer").count == 2, "der Kopf steht einmal am Anfang des Tages")
    }

    @Test func keysNeverReachTheFile() throws {
        let log = ActivityLog(root: root(), now: { Self.day })
        log.addSecret("neutral-geheim-4711")
        log.error("anfrage", "Schlüssel neutral-geheim-4711 abgelehnt", details: [
            "Authorization: Bearer abcdefghijklmnop",
            "api_key=zyxwvutsrqponmlk1234",
            "sk-abcdefghijklmnopqrstuvwx",
        ])
        let content = try text(log)
        for secret in ["neutral-geheim-4711", "abcdefghijklmnop", "zyxwvutsrqponmlk1234", "sk-abcdefghijklmnopqrstuvwx"] {
            #expect(!content.contains(secret), "\(secret)")
        }
        #expect(content.contains("«schlüssel»"))
    }

    @Test func oldDaysGoAndDeletingEmptiesIt() throws {
        let base = root()
        let folder = base.appendingPathComponent(ActivityLog.folderPath)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "alt\n".write(to: folder.appendingPathComponent("2026-10-01.log"), atomically: true, encoding: .utf8)
        try "neu\n".write(to: folder.appendingPathComponent("2026-12-10.log"), atomically: true, encoding: .utf8)
        try "fremd\n".write(to: folder.appendingPathComponent("notiz.txt"), atomically: true, encoding: .utf8)

        let log = ActivityLog(root: base, now: { Self.day })
        log.info("app", "Bibliothek geöffnet")
        #expect(log.files.map(\.lastPathComponent) == ["2026-12-10.log", "2026-12-16.log"], "älter als \(ActivityLog.keptDays) Tage geht")
        #expect(log.summary().files == 2)
        #expect(log.summary().bytes > 0)

        try log.deleteAll()
        #expect(log.summary() == ActivityLog.Summary(files: 0, bytes: 0))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("notiz.txt").path), "nur die Tage des Protokolls")

        log.info("app", "Danach")
        let content = try text(log)
        #expect(content.hasPrefix("# LLM Designer"), "ein neuer Tag beginnt mit seinem Kopf")
        #expect(content.contains("Danach"))
    }

    @Test func errorsTellTheirStatusAndWhatLiesUnder() {
        let http = ActivityLog.describe(LLMError.http(.kapitsa, 500, "model crashed"))
        #expect(http.contains("HTTP 500 von \(LLMProvider.kapitsa.label): model crashed"))
        #expect(http.contains { $0.hasPrefix("Typ: ") && $0.contains("LLMError") })

        let underlying = NSError(domain: NSPOSIXErrorDomain, code: 54, userInfo: [NSLocalizedDescriptionKey: "Connection reset by peer"])
        let url = URLError(.networkConnectionLost, userInfo: [NSUnderlyingErrorKey: underlying,
                                                               NSURLErrorFailingURLErrorKey: URL(string: "http://127.0.0.1:1234/v1/chat/completions?key=geheim")!])
        let lines = ActivityLog.describe(url)
        #expect(lines.contains("URLError \(URLError.Code.networkConnectionLost.rawValue) · http://127.0.0.1:1234/v1/chat/completions"), "ohne die Abfrage der Adresse")
        #expect(lines.contains { $0.contains("darunter: \(NSPOSIXErrorDomain) 54") })

        #expect(ActivityLog.describe(RPCError(code: -32602, message: "Parameter fehlt")).contains("RPC-Code -32602"))
        #expect(ActivityLog.describe(CancellationError()).contains("Swift-Task abgebrochen (CancellationError)"))
    }

    @Test func longTextsKeepTheirStartAndEnd() {
        let text = "Anfang " + String(repeating: "x", count: 2_000) + " Ende"
        let excerpt = ActivityLog.excerpt(text, limit: 100)
        #expect(excerpt.hasPrefix("Anfang"))
        #expect(excerpt.hasSuffix("Ende"))
        #expect(excerpt.count < 200)
    }

    // MARK: AgentSteps and the agents

    @MainActor
    @Test func runLinesAndStateChangesNameTheReasonOfAStop() throws {
        let base = root()
        let log = ActivityLog(root: base, now: { Self.day })
        let center = AgentCenter(root: base)
        center.activityLog = log
        let task = AgentTask(title: "Neutrale Aufgabe", goal: "Etwas Neutrales", steps: [AgentStepDefinition(kind: .action, title: "Anlegen", action: "writer.doc.create")])

        var run = AgentRun(task: task, trigger: .person)
        run.append(.info, "In der Warteschlange")
        center.runs.add(run)
        center.runs.update(run.id, touch: false) { run in
            run.state = .running
            run.append(.step, "Schritt 1/1: Anlegen")
        }
        center.noteStop(run.id, "Testknopf")
        center.noteStop(run.id, "Agent gestoppt")
        center.runs.update(run.id, touch: false) { run in
            run.state = .cancelled
            run.append(.pause, "Abgebrochen.")
        }
        #expect(center.stopRequests[run.id] == nil, "am Ende des Laufs vergessen")

        var broken = AgentRun(task: task, trigger: .schedule)
        broken.state = .running
        center.runs.add(broken)
        let long = "Kaputt: " + String(repeating: "lang ", count: 120)
        center.runs.update(broken.id, touch: false) { run in
            run.state = .failed
            run.error = long
            run.steps[0].state = .failed
            run.steps[0].summary = "writer.doc.create ging nicht"
            run.steps[0].calls.append(AgentCall(action: "writer.doc.create", target: "Neutral", ok: false, error: "Titel fehlt"))
        }

        let content = try text(log)
        let short = ActivityLog.short(run.id)
        #expect(content.contains("lauf/info  [lauf \(short)]  In der Warteschlange"))
        #expect(content.contains("lauf/schritt  [lauf \(short)]  Schritt 1/1: Anlegen"))
        #expect(content.contains("INFO     lauf       [lauf \(short)]  Zustand wartet → läuft"))
        #expect(content.contains("ABBRUCH  lauf       [lauf \(short)]  Zustand läuft → abgebrochen"))
        #expect(content.contains("Auslöser: Testknopf"), "der erste Grund zählt")
        #expect(!content.contains("Auslöser: Agent gestoppt"))

        #expect(content.contains("FEHLER   lauf       [lauf \(ActivityLog.short(broken.id))]  Zustand läuft → Fehler"))
        #expect(content.contains("Fehler: \(long.trimmingCharacters(in: .whitespaces))") || content.contains("Fehler: \(long)"), "der ganze Fehler, nicht 400 Zeichen")
        #expect(content.contains("writer.doc.create „Neutral“ → Titel fehlt"))
    }

    @MainActor
    @Test func onlyNewLinesAreWrittenWhenTheRunLogIsFull() throws {
        let base = root()
        let log = ActivityLog(root: base, now: { Self.day })
        let center = AgentCenter(root: base)
        center.activityLog = log
        var run = AgentRun(task: AgentTask(title: "Voll", goal: "x", steps: [AgentStepDefinition(kind: .action, title: "A", action: "writer.doc.create")]), trigger: .person)
        for number in 1...AgentRun.logLimit { run.append(.info, "Zeile \(number).") }
        center.runs.add(run)
        center.runs.update(run.id, touch: false) { $0.append(.tool, "Neue Zeile.") }
        center.runs.update(run.id, touch: false) { $0.append(.tool, "Noch eine.") }

        let content = try text(log)
        #expect(content.components(separatedBy: "Zeile 5.\n").count == 2, "eine alte Zeile steht einmal")
        #expect(content.components(separatedBy: "Neue Zeile.").count == 2)
        #expect(content.components(separatedBy: "Noch eine.").count == 2)
    }

    @MainActor
    @Test func aStoppedAgentNamesWhoStoppedIt() async throws {
        let log = ActivityLog(root: root(), now: { Self.day })
        let activity = AIActivity(log: log)
        var told: String?
        activity.willStop = { _, reason in told = reason }
        let work = Task { @MainActor in
            await activity.track("Neutraler Job", symbol: "sparkles") {
                try? await Task.sleep(for: .seconds(30))
            }
        }
        let end = Date().addingTimeInterval(5)
        while activity.jobs.first(where: { $0.title == "Neutraler Job" }) == nil, Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        let job = try #require(activity.jobs.first { $0.title == "Neutraler Job" })
        activity.stop(job.id, reason: "Testgrund")
        await work.value

        #expect(told == "Testgrund")
        let content = try text(log)
        #expect(content.contains("Gestartet: „Neutraler Job“"))
        #expect(content.contains("ABBRUCH  job"))
        #expect(content.contains("Gestoppt: „Neutraler Job“"))
        #expect(content.contains("↳ Auslöser: Testgrund"))
    }
}
