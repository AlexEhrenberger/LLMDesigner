import Foundation
import LLMDProtocol

/// The agents' activity log: one plain text file per day in `AgentSteps/Protokolle/Aktivitaet/` of the library.
///
/// The run log (`AgentRun.log`) is short on purpose: a line of at most 400 characters for the terminal, 600 lines a
/// run, and old runs go. That hides why a run stopped: the full error, which request failed with which status, how
/// many rounds the model had used, who asked for a stop. This log keeps all of that, for every agent of the app
/// (runs, orchestrators, the terminal, chat answers as `AIActivity` jobs, every model request), so a person or a
/// developer can read afterwards what happened. It lies in the run folder that Git leaves out, so runs never commit
/// it and taking a run back never deletes it.
///
/// It may hold excerpts of model answers and tool arguments, which can be foreign text. No action reads it and no
/// model is ever given it; it is for reading in an editor. API keys are taken out of every line (`redact`).
final class ActivityLog: @unchecked Sendable {
    enum Level: String, Sendable {
        case info = "INFO"
        case warning = "WARNUNG"
        case error = "FEHLER"
        /// A run, a job or a request ended before its work was done, by a stop or a cancellation.
        case abort = "ABBRUCH"
    }

    /// Who wrote a line: which agent, which run and step, which job of `AIActivity`.
    struct Context: Sendable {
        var agent: String?
        var run: UUID?
        var job: UUID?
        var step: Int?

        init(agent: String? = nil, run: UUID? = nil, job: UUID? = nil, step: Int? = nil) {
            self.agent = agent
            self.run = run
            self.job = job
            self.step = step
        }

        var text: String {
            var parts: [String] = []
            if let agent { parts.append(agent) }
            if let run { parts.append("lauf " + ActivityLog.short(run)) }
            if let step { parts.append("schritt \(step)") }
            if let job { parts.append("job " + ActivityLog.short(job)) }
            return parts.isEmpty ? "" : "[" + parts.joined(separator: " · ") + "]"
        }
    }

    static let folderPath = AgentCenter.runsPath + "/Aktivitaet"
    /// Older days go when the library opens.
    static let keptDays = 30
    /// A day that writes more than this (a model in a loop) stops at it, with one line that says so.
    static let maxFileBytes = 20 * 1024 * 1024
    /// Detail lines are cut here; the first line of an entry at `lineLimit`.
    static let detailLimit = 4_000
    static let lineLimit = 2_000

    let folder: URL
    private let queue = DispatchQueue(label: "LLMDesigner.ActivityLog", qos: .utility)
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var secrets: Set<String> = []
    // Only on `queue`.
    private var sizes: [String: Int] = [:]
    private var capped: Set<String> = []

    init(root: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        folder = root.appendingPathComponent(Self.folderPath, isDirectory: true)
        self.now = now
        queue.async { [self] in prune() }
    }

    // MARK: Writing

    func info(_ area: String, _ text: String, _ context: Context = Context(), details: [String] = []) {
        write(.info, area, text, context, details: details)
    }

    func warning(_ area: String, _ text: String, _ context: Context = Context(), details: [String] = []) {
        write(.warning, area, text, context, details: details)
    }

    func error(_ area: String, _ text: String, _ context: Context = Context(), details: [String] = []) {
        write(.error, area, text, context, details: details)
    }

    func abort(_ area: String, _ text: String, _ context: Context = Context(), details: [String] = []) {
        write(.abort, area, text, context, details: details)
    }

    /// Adds an entry from any thread; it reaches the file a moment later, in the order of the calls.
    func write(_ level: Level, _ area: String, _ text: String, _ context: Context = Context(), details: [String] = []) {
        let time = now()
        let entry = format(level, area, text, context, details: details, at: time)
        let day = Self.dayFormatter.string(from: time)
        queue.async { [self] in append(entry, day: day) }
    }

    /// Waits until everything written so far is in the file (tests, and before the library closes).
    func flush() {
        queue.sync {}
    }

    /// A key that must never stand in the log, e.g. the API key of the model source in use.
    func addSecret(_ value: String?) {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), value.count >= 6 else { return }
        _ = lock.withLock { secrets.insert(value) }
    }

    func format(_ level: Level, _ area: String, _ text: String, _ context: Context, details: [String], at time: Date) -> String {
        let head = [
            Self.timeFormatter.string(from: time),
            level.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0),
            area.count < 9 ? area.padding(toLength: 9, withPad: " ", startingAt: 0) : area,
            context.text,
            Self.oneLine(text, limit: Self.lineLimit),
        ].filter { !$0.isEmpty }.joined(separator: "  ")
        var lines = [redact(head)]
        for detail in details where !detail.isEmpty {
            let cut = detail.count > Self.detailLimit ? String(detail.prefix(Self.detailLimit)) + " […gekürzt, \(detail.count) Zeichen]" : detail
            for (index, line) in cut.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                lines.append(redact((index == 0 ? "    ↳ " : "      ") + line))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Takes keys out: the ones the app registered, and what looks like one (`Bearer …`, `sk-…`).
    func redact(_ text: String) -> String {
        var result = text
        for secret in lock.withLock({ secrets }) where result.contains(secret) {
            result = result.replacingOccurrences(of: secret, with: "«schlüssel»")
        }
        for pattern in Self.keyPatterns {
            result = pattern.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..., in: result), withTemplate: "$1«schlüssel»")
        }
        return result
    }

    private static let keyPatterns: [NSRegularExpression] = [
        #"(?i)(bearer\s+)[A-Za-z0-9._~+/=\-]{8,}"#,
        #"()\bsk-[A-Za-z0-9_\-]{12,}"#,
        #"(?i)((?:api[_-]?key|token|authorization)["']?\s*[:=]\s*["']?)[A-Za-z0-9._~+/=\-]{12,}"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    private func append(_ entry: String, day: String) {
        let url = folder.appendingPathComponent(day + ".log")
        var size = sizes[day] ?? ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        if size >= Self.maxFileBytes {
            guard !capped.contains(day) else { return }
            capped.insert(day)
            write(line: "\(Self.timeFormatter.string(from: now()))  WARNUNG  protokoll  Die Datei hat \(Self.maxFileBytes / 1_048_576) MB erreicht; weitere Einträge von heute werden verworfen.\n", to: url, size: &size)
            sizes[day] = size
            return
        }
        if size == 0 { write(line: header(day: day), to: url, size: &size) }
        write(line: entry, to: url, size: &size)
        sizes[day] = size
    }

    private func write(line: String, to url: URL, size: inout Int) {
        let data = Data(line.utf8)
        let manager = FileManager.default
        do {
            if !manager.fileExists(atPath: url.path) {
                try manager.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: url)
            } else {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            }
            size += data.count
        } catch {
            // The log must never break the work it describes.
            print("LLMDesigner: Aktivitätsprotokoll nicht geschrieben: \(error)")
        }
    }

    private func header(day: String) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        return """
        # LLM Designer – Aktivitätsprotokoll der Agenten, \(day)
        # App \(version)\(build.map { " (\($0))" } ?? "") · macOS \(system) · Zeitzone \(TimeZone.current.identifier)
        # Zeit  Stufe  Bereich  [Agent · Lauf · Schritt · Job]  Text; ↳ Einzelheiten

        """
    }

    // MARK: Files

    struct Summary: Equatable, Sendable {
        var files: Int
        var bytes: Int
    }

    var files: [URL] {
        queue.sync { logFiles() }
    }

    func summary() -> Summary {
        queue.sync {
            let files = logFiles()
            let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            return Summary(files: files.count, bytes: bytes)
        }
    }

    /// Deletes every day of the log; what is written afterwards starts a new file.
    func deleteAll() throws {
        try queue.sync {
            for file in logFiles() { try FileManager.default.removeItem(at: file) }
            sizes = [:]
            capped = []
        }
    }

    private func logFiles() -> [URL] {
        let entries = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return entries.filter { $0.pathExtension == "log" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func prune() {
        guard let limit = Calendar(identifier: .gregorian).date(byAdding: .day, value: -Self.keptDays, to: now()) else { return }
        let oldest = Self.dayFormatter.string(from: limit)
        for file in logFiles() where file.deletingPathExtension().lastPathComponent < oldest {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: Helpers

    static func short(_ id: UUID) -> String {
        String(id.uuidString.prefix(8)).lowercased()
    }

    static func oneLine(_ text: String, limit: Int) -> String {
        let line = text.replacingOccurrences(of: "\r\n", with: " ⏎ ").replacingOccurrences(of: "\n", with: " ⏎ ")
        return line.count > limit ? String(line.prefix(limit)) + " […]" : line
    }

    /// The start and the end of a long text, which is where a model's answer says what it meant to do.
    static func excerpt(_ text: String, limit: Int = 600) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let half = limit / 2
        return String(trimmed.prefix(half)) + " […\(trimmed.count - limit) Zeichen…] " + String(trimmed.suffix(half))
    }

    /// Everything an error tells about itself: its type and case, HTTP status, URL error code, the errors under it.
    static func describe(_ error: Error) -> [String] {
        var lines = ["Fehler: \(error.localizedDescription)"]
        lines.append("Typ: \(String(reflecting: type(of: error)))")
        switch error {
        case let error as LLMError:
            switch error {
            case .http(let provider, let status, let message):
                lines.append("HTTP \(status) von \(provider.label)" + (message.map { ": \($0)" } ?? " ohne Text"))
            case .server(let message):
                lines.append("Server: \(message)")
            case .invalidEndpoint(let value):
                lines.append("Endpoint: \(value)")
            case .stoppedByPerson:
                lines.append("Gestoppt über die Agentenliste, die Rückfrage „Agenten arbeiten“ oder einen Stopp-Knopf")
            }
        case let error as RPCError:
            lines.append("RPC-Code \(error.code)" + (error.data.map { " · Daten: \(excerpt($0.jsonLine(), limit: 400))" } ?? ""))
        case let error as URLError:
            var line = "URLError \(error.code.rawValue)"
            if let url = error.failureURLString { line += " · \(url)" }
            lines.append(line)
        case is CancellationError:
            lines.append("Swift-Task abgebrochen (CancellationError)")
        default:
            let dump = String(describing: error)
            if dump != error.localizedDescription { lines.append("Wert: \(excerpt(dump, limit: 600))") }
        }
        var current = error as NSError
        var depth = 0
        if !(error is LLMError), !(error is RPCError), !(error is CancellationError) {
            lines.append("NSError: \(current.domain) \(current.code)")
        }
        while let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError, depth < 4 {
            lines.append("darunter: \(underlying.domain) \(underlying.code) – \(underlying.localizedDescription)")
            current = underlying
            depth += 1
        }
        return lines
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

private extension URLError {
    /// The address without its query, which may hold a key.
    var failureURLString: String? {
        guard let url = failingURL, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.query = nil
        parts.user = nil
        parts.password = nil
        return parts.string
    }
}
