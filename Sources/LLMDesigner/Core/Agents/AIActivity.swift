import Foundation

// Every time a model works for the app – a chat answer, a research, a podcast script, an outline, a run of AgentSteps
// – it is an agent the person can see, pause and stop: in AgentSteps and in the terminal of the start page. The
// requests report themselves (`LLMClient.activity`), so nothing that asks a model is left out; work of several
// requests gives itself a name and a way to stop (`AIActivity.track`).

// MARK: - Handle (any thread)

/// A job as its requests see it, from any thread: whether they may ask the model now (not paused, not stopped), and
/// how to break off one in flight. What the person sees of it is `AIJob` on the main actor.
final class AIJobHandle: @unchecked Sendable {
    /// The job the work of this task belongs to. Tasks started inside inherit it; requests without one, or whose job
    /// is over, become a job of their own.
    @TaskLocal static var current: AIJobHandle?

    enum Interruption: Sendable {
        case pause
        case stop
    }

    let id: UUID
    private let lock = NSLock()
    private var paused = false
    private var stopped = false
    private var over = false
    private var waiting: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var inFlight: [UUID: @Sendable (Interruption) -> Void] = [:]

    init(id: UUID = UUID()) {
        self.id = id
    }

    var isPaused: Bool { lock.withLock { paused } }
    var isStopped: Bool { lock.withLock { stopped } }
    /// Work the job left behind (a task it started that runs on) asks as a job of its own.
    var isOver: Bool { lock.withLock { over } }

    /// Before a request: waits while the job is paused, and throws once it is stopped.
    func checkpoint() async throws {
        let key = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if stopped {
                    lock.unlock()
                    continuation.resume(throwing: LLMError.stoppedByPerson)
                } else if !paused || Task.isCancelled {
                    // A cancelled task goes on and fails at its request, as it would without a pause.
                    lock.unlock()
                    continuation.resume()
                } else {
                    waiting[key] = continuation
                    lock.unlock()
                }
            }
        } onCancel: {
            let continuation = lock.withLock { waiting.removeValue(forKey: key) }
            continuation?.resume(throwing: CancellationError())
        }
    }

    /// A request in flight, and how to break it off. Returns the key for `leave`.
    func enter(_ interrupt: @escaping @Sendable (Interruption) -> Void) -> UUID {
        let key = UUID()
        lock.withLock { inFlight[key] = interrupt }
        return key
    }

    func leave(_ key: UUID) {
        _ = lock.withLock { inFlight.removeValue(forKey: key) }
    }

    func pause() {
        let interrupts = lock.withLock { () -> [@Sendable (Interruption) -> Void] in
            guard !stopped, !paused else { return [] }
            paused = true
            return Array(inFlight.values)
        }
        interrupts.forEach { $0(.pause) }
    }

    func resume() {
        let waiters = lock.withLock { () -> [CheckedContinuation<Void, Error>] in
            paused = false
            defer { waiting.removeAll() }
            return Array(waiting.values)
        }
        waiters.forEach { $0.resume() }
    }

    func stop() {
        let (waiters, interrupts) = lock.withLock { () -> ([CheckedContinuation<Void, Error>], [@Sendable (Interruption) -> Void]) in
            stopped = true
            defer { waiting.removeAll() }
            return (Array(waiting.values), Array(inFlight.values))
        }
        waiters.forEach { $0.resume(throwing: LLMError.stoppedByPerson) }
        interrupts.forEach { $0(.stop) }
    }

    func end() {
        lock.withLock { over = true }
    }
}

// MARK: - Job (main actor)

/// An agent as the person sees it: a name, what it does now, since when, and whether it pauses or has ended.
@MainActor
@Observable
final class AIJob: Identifiable {
    enum State: Equatable {
        case running
        case finished
        case failed
        case stopped
    }

    let id: UUID
    let handle: AIJobHandle
    var title: String
    var symbol: String
    /// What the work says it does ("Teilfrage 3 von 7"); without it, what its latest request was for.
    var detail: String?
    /// What the latest request was for ("Gliederung", "Folgefragen").
    var purpose: String?
    var state: State = .running
    var isPaused = false
    let startedAt: Date
    var endedAt: Date?
    var requests = 0
    var activeRequests = 0
    /// How much the model has written in the request running now.
    var written = 0
    /// The end of what the model writes now, on one line.
    var live = ""
    var model: String?
    var provider: LLMProvider?
    var error: String?
    /// One request without a job around it: it ends with its answer.
    let isSingleRequest: Bool
    /// A streamed answer can't be held midway; a single one is over before a pause could mean anything.
    var isStreaming = false
    /// The AgentSteps run this job is.
    var agentRunID: UUID?
    /// The order from an input whose work this is (`AIInputScope`).
    var inputID: UUID?
    /// Work the person didn't ask for (follow-up questions, an outline): the gate doesn't ask about it.
    var isBackground = false
    /// Work that writes into an open editor as it comes can only finish or stop.
    var isPausable = true
    /// "Agent 1", "Agent 2" …: the lowest number free when it started, so the person can tell agents apart in the
    /// terminal and the log. Background work and orchestrators have none.
    var number: Int?
    /// An orchestrator of AgentSteps: it plans and hands work to numbered agents, and shows the orange mascot.
    var isOrchestrator = false

    /// How the terminal and the log name it.
    var agentLabel: String? {
        if isOrchestrator { return "Orchestrator" }
        return number.map { "Agent \($0)" }
    }

    var logContext: ActivityLog.Context { ActivityLog.Context(agent: agentLabel, run: agentRunID, job: id) }

    @ObservationIgnored var stopAction: (() -> Void)?
    @ObservationIgnored var pauseAction: ((Bool) -> Void)?
    @ObservationIgnored var openAction: (() -> Void)?
    /// Cancels the task the work runs in, when it has no way of its own to stop.
    @ObservationIgnored var cancelTask: (() -> Void)?

    init(id: UUID = UUID(), title: String, symbol: String, isSingleRequest: Bool, startedAt: Date = Date()) {
        self.id = id
        self.handle = AIJobHandle(id: id)
        self.title = title
        self.symbol = symbol
        self.isSingleRequest = isSingleRequest
        self.startedAt = startedAt
    }

    /// An ended job keeps no way back into the work (and nothing the work holds).
    func releaseActions() {
        stopAction = nil
        pauseAction = nil
        cancelTask = nil
        if state != .running { openAction = nil }
    }

    var isActive: Bool { state == .running }
    var canPause: Bool { isActive && isPausable && !(isSingleRequest && isStreaming) }
    var canOpen: Bool { openAction != nil }

    /// What it does right now, in a few words.
    var activity: String {
        switch state {
        case .finished: return "fertig"
        case .failed: return "Fehler"
        case .stopped: return "gestoppt"
        case .running:
            if isPaused { return activeRequests > 0 ? "hält nach dieser Antwort an" : "pausiert" }
            if activeRequests > 0 { return written > 0 ? "schreibt" : "denkt" }
            return "arbeitet"
        }
    }

    /// The line under the name: what the work says, else what the request is for.
    var subtitle: String? {
        detail ?? purpose.flatMap { $0 == title ? nil : $0 }
    }

    func duration(now: Date = Date()) -> TimeInterval {
        (endedAt ?? now).timeIntervalSince(startedAt)
    }

    /// What single requests in the background ask for; the gate lets the person's orders pass them.
    static let backgroundPurposes: Set<String> = [
        "Folgefragen vorschlagen", "Inhaltsverzeichnis des Chats", "Gedächtnis verdichten", "Gedächtnis sortiert die Frage",
        "Seitenleiste nach Themen ordnen", "Gliederung des Dokuments", "Abbildungen beschreiben",
    ]

    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// What a request tells about itself.
struct AIRequestInfo: Sendable {
    var purpose: String?
    var model: String
    var provider: LLMProvider
    var streaming: Bool
    /// How big the request was, for the activity log: messages, their characters, tools offered.
    var messages = 0
    var characters = 0
    var tools = 0

    /// One line about the request for the activity log.
    var logLine: String {
        var parts = ["Modell \(model) (\(provider.label))"]
        if let purpose { parts.append("Zweck „\(purpose)“") }
        parts.append(streaming ? "gestreamt" : "am Stück")
        if messages > 0 { parts.append("\(messages) Nachrichten, \(characters) Zeichen") }
        if tools > 0 { parts.append("\(tools) Werkzeuge") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Registry (main actor)

/// The agents of the open library: those that work now and those that ended lately. Lives as long as the library is
/// open; nothing of it is stored.
@MainActor
@Observable
final class AIActivity {
    /// Where jobs, stops, the gate's questions and every request that failed are written (`ActivityLog`).
    nonisolated let log: ActivityLog?
    /// Called before a job stops, with the reason: AgentSteps notes it for the run the job is.
    @ObservationIgnored var willStop: ((AIJob, String) -> Void)?

    init(log: ActivityLog? = nil) {
        self.log = log
    }

    /// Working or paused, the oldest first.
    private(set) var jobs: [AIJob] = []
    /// Ended lately, the newest first.
    private(set) var ended: [AIJob] = []
    static let keptEnded = 40

    func job(_ id: UUID) -> AIJob? {
        jobs.first { $0.id == id } ?? ended.first { $0.id == id }
    }

    // MARK: Numbers

    /// Numbers handed out for work that starts a moment later (a run whose record notes its number first).
    @ObservationIgnored private var reservedNumbers: Set<Int> = []

    /// The lowest number no working agent has: a finished agent's number comes free again, so the numbers stay small.
    func freeNumber() -> Int {
        let taken = Set(jobs.compactMap(\.number)).union(reservedNumbers)
        return (1...).first { !taken.contains($0) }!
    }

    /// A number for work that `track`s itself a moment later with it.
    func reserveNumber() -> Int {
        let number = freeNumber()
        reservedNumbers.insert(number)
        return number
    }

    var isWorking: Bool { !jobs.isEmpty }

    // MARK: Work with a name

    /// Runs `operation` as one agent: its requests count to it, and the person can pause and stop it. `stop` is the
    /// work's own way to stop (it cancels its task); without it the task `track` runs the work in is cancelled.
    /// Work that starts work of its own (a chat starting a research) gets two agents.
    func track(_ title: String, symbol: String, pausable: Bool = true, stop: (() -> Void)? = nil, pause: ((Bool) -> Void)? = nil,
               open: (() -> Void)? = nil, agentRun: UUID? = nil, number: Int? = nil, orchestrator: Bool = false,
               operation: @escaping @MainActor () async -> Void) async {
        let job = AIJob(title: title, symbol: symbol, isSingleRequest: false)
        job.stopAction = stop
        job.pauseAction = pause
        job.openAction = open
        job.agentRunID = agentRun
        job.isPausable = pausable
        job.isOrchestrator = orchestrator
        if !orchestrator { job.number = number ?? freeNumber() }
        if let number { reservedNumbers.remove(number) }
        adopt(job)
        jobs.append(job)
        log?.info("job", "Gestartet: „\(title)“", job.logContext)
        let work = Task { @MainActor in
            await AIJobHandle.$current.withValue(job.handle) { await operation() }
        }
        job.cancelTask = { work.cancel() }
        await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
        }
        finish(job, error: nil)
    }

    /// What the work of the current job does now ("Teilfrage 3 von 7"); nil goes back to its requests.
    func note(_ detail: String?) {
        guard let id = AIJobHandle.current?.id, let job = jobs.first(where: { $0.id == id }) else { return }
        job.detail = detail
    }

    // MARK: What the person does

    func pause(_ id: UUID) {
        guard let job = jobs.first(where: { $0.id == id }), job.canPause, !job.isPaused else { return }
        job.isPaused = true
        log?.info("job", "Pausiert: „\(job.title)“", job.logContext)
        job.handle.pause()
        job.pauseAction?(true)
        jobsChanged()
    }

    func resume(_ id: UUID) {
        guard let job = jobs.first(where: { $0.id == id }), job.isPaused else { return }
        job.isPaused = false
        log?.info("job", "Geht weiter: „\(job.title)“", job.logContext)
        job.handle.resume()
        job.pauseAction?(false)
        jobsChanged()
    }

    /// Stops the job and takes it off the list. What it finished stays where it put it. `reason` says who stopped it,
    /// for the activity log: a stop nobody can explain afterwards is what that log is for.
    func stop(_ id: UUID, reason: String = "ohne Angabe") {
        guard let job = jobs.first(where: { $0.id == id }) else { return }
        log?.abort("job", "Gestoppt: „\(job.title)“", job.logContext, details: [
            "Auslöser: \(reason)",
            "Lief \(AIJob.clock(job.duration())) · \(job.requests) Anfragen · \(job.activeRequests) gerade offen" + (job.isPaused ? " · war pausiert" : ""),
        ])
        willStop?(job, reason)
        // Its work ends a moment later; an order that stopped it waits for that (`settle`).
        if !job.isSingleRequest || job.activeRequests > 0 { settling.insert(id) }
        job.handle.stop()
        if let stop = job.stopAction { stop() } else { job.cancelTask?() }
        job.isPaused = false
        job.state = .stopped
        job.endedAt = Date()
        job.handle.end()
        job.releaseActions()
        jobs.removeAll { $0.id == id }
        jobsChanged()
    }

    /// Takes ended jobs off the list.
    func clearEnded() {
        ended.removeAll()
    }

    // MARK: Requests

    /// A request begins: it counts to the job of its task, or becomes a job of its own.
    func beginRequest(_ info: AIRequestInfo, in handle: AIJobHandle?) -> AIRequestTicket {
        let job: AIJob
        if let handle, !handle.isOver, let found = jobs.first(where: { $0.id == handle.id }) {
            job = found
        } else {
            job = AIJob(title: info.purpose ?? "KI-Anfrage", symbol: "sparkles", isSingleRequest: true)
            job.isStreaming = info.streaming
            job.isBackground = info.purpose.map(AIJob.backgroundPurposes.contains) ?? false
            if !job.isBackground { job.number = freeNumber() }
            adopt(job)
            jobs.append(job)
        }
        job.requests += 1
        job.model = info.model
        job.provider = info.provider
        if let purpose = info.purpose { job.purpose = purpose }
        return AIRequestTicket(handle: job.handle, jobID: job.id, activity: self, info: info, agent: job.agentLabel)
    }

    func requestActive(_ jobID: UUID, _ active: Bool) {
        guard let job = jobs.first(where: { $0.id == jobID }) else { return }
        job.activeRequests = max(0, job.activeRequests + (active ? 1 : -1))
        job.written = 0
        job.live = ""
        // A paused agent whose last answer is in frees the model for an order that waits for that.
        if !active, !waiting.isEmpty { advance() }
    }

    func received(_ jobID: UUID, written: Int, tail: String) {
        guard let job = jobs.first(where: { $0.id == jobID }), job.activeRequests > 0 else { return }
        job.written = written
        job.live = tail
    }

    func requestEnded(_ jobID: UUID, error: Error?) {
        settling.remove(jobID)
        guard let job = jobs.first(where: { $0.id == jobID }) else { return }
        if job.isSingleRequest { finish(job, error: error) }
    }

    private func finish(_ job: AIJob, error: Error?) {
        settling.remove(job.id)
        job.handle.end()
        job.releaseActions()
        guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        jobs.remove(at: index)
        job.activeRequests = 0
        job.isPaused = false
        job.live = ""
        job.endedAt = Date()
        if let error, !(error is CancellationError), (error as? URLError)?.code != .cancelled {
            job.state = .failed
            job.error = error.localizedDescription
        } else {
            job.state = error == nil ? .finished : .stopped
        }
        // Single requests log themselves (`AIRequestTicket.end`); background work only when it failed.
        if !job.isSingleRequest {
            let summary = "nach \(AIJob.clock(job.duration())), \(job.requests) Anfragen"
            switch job.state {
            case .failed: log?.error("job", "Mit Fehler beendet: „\(job.title)“ \(summary)", job.logContext, details: error.map(ActivityLog.describe) ?? [])
            case .stopped: log?.abort("job", "Abgebrochen: „\(job.title)“ \(summary)", job.logContext, details: error.map(ActivityLog.describe) ?? [])
            default: log?.info("job", "Beendet: „\(job.title)“ \(summary)", job.logContext)
            }
        }
        ended.insert(job, at: 0)
        if ended.count > Self.keptEnded { ended.removeLast(ended.count - Self.keptEnded) }
        jobsChanged()
    }

    // MARK: Orders from inputs

    /// The question the gate asks the person now; further ones wait behind it.
    private(set) var question: AIGateQuestion?
    @ObservationIgnored private var questions: [AIGateQuestion] = []
    /// Orders that wait for agents, the oldest first.
    private(set) var waiting: [AIWaitingOrder] = []
    /// Orders whose function runs, or whose agents still work.
    @ObservationIgnored private var runs: [UUID: OrderRun] = [:]
    /// Stopped agents whose work has not come to its end yet.
    @ObservationIgnored private var settling: Set<UUID> = []
    /// How long an order's function may take to start its first agent before the order counts as done.
    static let startGrace: TimeInterval = 3

    private final class OrderRun {
        let input: AIInput
        let fromLine: Bool
        let startedAt = Date()
        var returnedAt: Date?
        var sawJob = false
        /// Paused agents to go on with once this order is done (its own and those of orders that ended before it).
        var resumes: [UUID]

        init(input: AIInput, fromLine: Bool) {
            self.input = input
            self.fromLine = fromLine
            resumes = input.resumes
        }
    }

    /// Agents the person would wait for: at work, not paused, not in the background.
    var busyJobs: [AIJob] { jobs.filter { $0.isActive && !$0.isPaused && !$0.isBackground } }

    /// Puts the question to the person and waits for the answer; nil when they cancel.
    func ask(_ question: AIGateQuestion) async -> AIGateChoice? {
        let names = question.jobIDs.compactMap { id in jobs.first { $0.id == id }.map { "„\($0.title)“" + ($0.agentLabel.map { " (\($0))" } ?? "") } }
        log?.info("rückfrage", "Neuer Auftrag „\(question.input.title)“, während Agenten arbeiten: Frage an dich", details: ["Arbeiten gerade: " + names.joined(separator: ", ")])
        if self.question == nil { self.question = question } else { questions.append(question) }
        return await question.wait()
    }

    /// The person's answer to the open question.
    func answer(_ choice: AIGateChoice?) {
        guard let current = question else { return }
        let word = switch choice {
        case .pause: "pausieren"
        case .queue: "einreihen"
        case .stop: "STOPPEN"
        case nil: "Auftrag verworfen"
        }
        log?.info("rückfrage", "Antwort zu „\(current.input.title)“: \(word)")
        question = questions.isEmpty ? nil : questions.removeFirst()
        current.resolve(choice)
    }

    /// Waits until stopped agents have ended their work, at most a few seconds.
    func settle(_ ids: [UUID]) async {
        let deadline = Date().addingTimeInterval(3)
        while !settling.isDisjoint(with: ids), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    /// Whether an order waits for the condition still.
    func holds(_ condition: AIStartCondition) -> Bool {
        condition.ended.allSatisfy { id in !jobs.contains { $0.id == id } }
            && condition.idle.allSatisfy { id in
                guard let job = jobs.first(where: { $0.id == id }) else { return true }
                return job.isPaused && job.activeRequests == 0
            }
    }

    /// An order that waits for agents.
    func enqueue(_ input: AIInput, condition: AIStartCondition, removed: (@MainActor () -> Void)?, run: @escaping @MainActor (AIInput) async -> Void) {
        waiting.append(AIWaitingOrder(input: input, condition: condition, run: run, removed: removed))
        advance()
    }

    /// Runs an order's function now. The order lasts until its function has returned and the agents it started have
    /// ended; then the agents paused for it go on, and the next order in line may start.
    func start(_ input: AIInput, fromLine: Bool = false, run: @escaping @MainActor (AIInput) async -> Void) {
        let order = OrderRun(input: input, fromLine: fromLine)
        runs[input.id] = order
        // The order's work is its own, not part of an agent whose task happened to pass it on.
        AIJobHandle.$current.withValue(nil) {
            Task { @MainActor [weak self] in
                await AIInputScope.$current.withValue(input.id) { await run(input) }
                order.returnedAt = Date()
                self?.checkRuns()
                try? await Task.sleep(for: .seconds(Self.startGrace))
                self?.checkRuns()
            }
        }
    }

    /// Starts a waiting order now, whatever it waits for.
    func startWaitingNow(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        let order = waiting.remove(at: index)
        start(order.input, run: order.run)
    }

    /// Drops a waiting order; its input gets back what the person wrote, where it can.
    func removeWaiting(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        let order = waiting.remove(at: index)
        order.removed?()
        advance()
    }

    /// What a waiting order waits for, in a few words.
    func reason(_ order: AIWaitingOrder) -> String {
        let condition = order.condition
        let blocking = jobs.filter { job in
            condition.ended.contains(job.id) || (condition.idle.contains(job.id) && !(job.isPaused && job.activeRequests == 0))
        }
        if let first = blocking.first {
            if condition.idle.contains(first.id) { return "wartet, bis „\(first.title)“ angehalten hat" }
            return "wartet auf „\(first.title)“" + (blocking.count > 1 ? " und \(blocking.count - 1) weitere" : "")
        }
        if condition.inLine, let index = waiting.firstIndex(where: { $0.id == order.id }), index > 0 || runs.values.contains(where: \.fromLine) {
            return "wartet auf die Aufgabe davor"
        }
        return "beginnt gleich"
    }

    /// Whether an answer in the chat waits for agents.
    func isWaiting(chat chatID: UUID) -> Bool {
        waiting.contains { $0.input.chatID == chatID }
    }

    /// Notes the order a new agent works for.
    private func adopt(_ job: AIJob) {
        guard let inputID = AIInputScope.current else { return }
        job.inputID = inputID
        runs[inputID]?.sawJob = true
    }

    /// Agents started, paused, went on or ended: orders may be done, may start, and an open question may be moot.
    private func jobsChanged() {
        if let question, !question.jobIDs.contains(where: { id in busyJobs.contains { $0.id == id } }) {
            // The agents the person was asked about are done (or paused): the order waits for nothing any more.
            log?.info("rückfrage", "Die Agenten der offenen Frage sind fertig: Die Frage beantwortet sich selbst mit „einreihen“.")
            answer(.queue)
        }
        checkRuns()
        if !waiting.isEmpty { advance() }
    }

    private func checkRuns() {
        let now = Date()
        var done: [OrderRun] = []
        for (id, order) in runs {
            guard let returnedAt = order.returnedAt else { continue }
            if jobs.contains(where: { $0.inputID == id && !$0.isBackground }) {
                order.sawJob = true
                continue
            }
            guard order.sawJob || now.timeIntervalSince(returnedAt) >= Self.startGrace else { continue }
            done.append(order)
        }
        guard !done.isEmpty else { return }
        for order in done { runs[order.input.id] = nil }
        // What waits starts first; the agents paused for the orders go on once no order runs any more.
        advance()
        let resumes = done.flatMap(\.resumes)
        if let latest = runs.values.max(by: { $0.startedAt < $1.startedAt }) {
            latest.resumes += resumes
        } else {
            for id in resumes { resume(id) }
        }
    }

    private func advance() {
        while true {
            // Orders that paused agents start as soon as those are quiet.
            if let index = waiting.firstIndex(where: { !$0.condition.inLine && holds($0.condition) }) {
                let order = waiting.remove(at: index)
                start(order.input, run: order.run)
                continue
            }
            // The line: its first order, once the agents it waits for have ended and no order of the line runs.
            guard !runs.values.contains(where: \.fromLine), let index = waiting.firstIndex(where: \.condition.inLine),
                  holds(waiting[index].condition) else { return }
            let order = waiting.remove(at: index)
            start(order.input, fromLine: true, run: order.run)
        }
    }
}

// MARK: - Request (any thread)

/// One request of a job: what it writes, a little at a time, and its end.
final class AIRequestTicket: @unchecked Sendable {
    let handle: AIJobHandle
    let jobID: UUID
    let activity: AIActivity
    let info: AIRequestInfo?
    let agent: String?
    let startedAt = Date()
    private let lock = NSLock()
    private var active = false
    private var written = 0
    private var tail = ""
    private var flushedAt = Date.distantPast

    init(handle: AIJobHandle, jobID: UUID, activity: AIActivity, info: AIRequestInfo? = nil, agent: String? = nil) {
        self.handle = handle
        self.jobID = jobID
        self.activity = activity
        self.info = info
        self.agent = agent
    }

    var logContext: ActivityLog.Context { ActivityLog.Context(agent: agent, job: jobID) }

    /// The request goes to the model now, or has come back.
    func setActive(_ value: Bool) async {
        let changed = lock.withLock { () -> Bool in
            guard active != value else { return false }
            active = value
            written = 0
            tail = ""
            return true
        }
        if changed { await activity.requestActive(jobID, value) }
    }

    /// Text the model wrote; shown at most four times a second.
    func received(_ piece: String) {
        let flush = lock.withLock { () -> (Int, String)? in
            written += piece.count
            let line = (tail + piece).replacingOccurrences(of: "\n", with: " ")
            tail = String(line.suffix(160))
            let now = Date()
            guard now.timeIntervalSince(flushedAt) > 0.25 else { return nil }
            flushedAt = now
            return (written, tail)
        }
        guard let flush else { return }
        let activity = activity, jobID = jobID
        Task { @MainActor in activity.received(jobID, written: flush.0, tail: flush.1) }
    }

    func end(_ error: Error?) async {
        if let error, let log = activity.log {
            let seconds = String(format: "%.1f s", Date().timeIntervalSince(startedAt))
            let written: Int = lock.withLock { self.written }
            var details = ActivityLog.describe(error)
            details.append((info?.logLine ?? "Anfrage") + " · Dauer \(seconds)" + (written > 0 ? " · \(written) Zeichen kamen an" : ""))
            if Self.isStop(error) || handle.isStopped {
                log.abort("anfrage", "Modellanfrage abgebrochen" + (handle.isStopped ? " (Agent gestoppt)" : ""), logContext, details: details)
            } else {
                log.error("anfrage", "Modellanfrage fehlgeschlagen", logContext, details: details)
            }
        }
        await setActive(false)
        await activity.requestEnded(jobID, error: error)
    }

    static func isStop(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if (error as? URLError)?.code == .cancelled { return true }
        if case .stoppedByPerson = error as? LLMError { return true }
        return false
    }
}

// MARK: - Running a request

enum AIRequestRunner {
    /// Runs one request that answers as a whole. Paused while it runs, it is broken off and asked again after the
    /// pause, so the model is free at once; stopped, it ends with `LLMError.stoppedByPerson`.
    static func perform<T: Sendable>(_ activity: AIActivity?, _ info: AIRequestInfo, _ body: @escaping @Sendable () async throws -> T) async throws -> T {
        guard let activity else { return try await body() }
        let ticket = await activity.beginRequest(info, in: AIJobHandle.current)
        do {
            while true {
                try await ticket.handle.checkpoint()
                await ticket.setActive(true)
                let attempt = Task { try await body() }
                let key = ticket.handle.enter { _ in attempt.cancel() }
                let result: Result<T, Error> = await withTaskCancellationHandler {
                    do { return .success(try await attempt.value) } catch { return .failure(error) }
                } onCancel: {
                    attempt.cancel()
                }
                ticket.handle.leave(key)
                switch result {
                case .success(let value):
                    await ticket.end(nil)
                    return value
                case .failure(let error):
                    if ticket.handle.isStopped { throw LLMError.stoppedByPerson }
                    if ticket.handle.isPaused, !Task.isCancelled {
                        await ticket.setActive(false)
                        continue
                    }
                    throw error
                }
            }
        } catch {
            await ticket.end(error)
            throw error
        }
    }
}
