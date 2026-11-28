import Foundation

/// How far a course is, for its page, the power access and the chat.
struct CourseStats: Equatable, Sendable {
    var total = 0
    var new = 0
    var learning = 0
    var young = 0
    var mature = 0
    var suspended = 0
    /// What comes up now, within the day's limits.
    var dueNow = 0
    /// Reviews due by the end of today (without limits).
    var dueToday = 0
    var reviewsToday = 0
    /// Share of reviews of known cards answered without "Nochmal" in the last 30 days.
    var retention: Double?
    /// Reviews per day of the last 30 days, oldest first.
    var history: [Int] = []
    /// Cards due on each of the next 14 days.
    var forecast: [Int] = []
    var quizScore: Double?

    var known: Int { young + mature }
    /// Cards that have left the learning steps, as a share.
    var progress: Double { total == 0 ? 0 : Double(known) / Double(total) }
}

/// How big and colourful a discipline's tree is.
struct TreeGrowth: Equatable, Sendable {
    /// 0 a seedling, 1 a full tree.
    var stage = 0.03
    /// How full of leaves (known cards).
    var leaves = 0.0
    /// Blossoms: steady learning (streak, retention).
    var blossoms = 0.0
    /// Fruits: finished courses and good quizzes.
    var fruits = 0
    var score = 0.0
}

/// Learning Studio's data: `Lernen/lernen.json` (the Learning Studios with their disciplines, settings, pauses and
/// study programs) and one folder per course (`Lernen/<id>/kurs.json` and `Material/`). One studio is open at a time;
/// `state` is that studio's, and everything that speaks of "the garden" (disciplines, pauses, the streak) means it.
/// Courses of all studios stay one store, so a course is found by its id wherever it belongs.
@MainActor
@Observable
final class LearningLibrary {
    let courses = RecordLibrary<LearningCourse>(store: RecordStore(directory: AppLibrary.current.folder("Lernen"), root: "kurs", layout: .folder("kurs")))
    private(set) var spaces: [LearningSpace]
    /// The studio shown in Learning Studio; kept in the library's settings.
    private(set) var currentSpaceID: UUID
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var spacesLoaded = false
    @ObservationIgnored private var stateSave: Task<Void, Never>?
    /// `lernen.json` was there when the library opened.
    private var hasFile = false

    static let currentSpaceKey = "learningStudio"

    init() {
        // Until `lernen.json` is read: one empty studio, so there is always one to show.
        let first = LearningSpace(name: LearningSpace.defaultName)
        spaces = [first]
        currentSpaceID = first.id
    }

    var stateURL: URL { courses.store.directory.appendingPathComponent("lernen.json") }

    /// Only the studios (for the sidebar), not the courses with their cards.
    func loadSpacesIfNeeded() {
        guard !spacesLoaded else { return }
        spacesLoaded = true
        if let data = try? Data(contentsOf: stateURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let loaded = try? decoder.decode(LearningFile.self, from: data), !loaded.spaces.isEmpty {
                spaces = loaded.spaces
                hasFile = true
                // Format 1 becomes format 2 right away, so the first studio keeps its id from now on.
                if loaded.wasMigrated { saveState() }
            }
        }
        let stored = AppLibrary.current.settings.string(forKey: Self.currentSpaceKey).flatMap(UUID.init(uuidString:))
        currentSpaceID = stored.flatMap { id in spaces.first { $0.id == id }?.id } ?? spaces[0].id
    }

    func loadIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        loadSpacesIfNeeded()
        courses.loadIfNeeded()
        applyFinishedPauses()
    }

    // MARK: Studios

    /// Learning Studio was used in this library: the sidebar lists its studios only then.
    var isInUse: Bool {
        hasFile || spaces.count > 1 || spaces.contains { !$0.state.disciplines.isEmpty }
    }

    var currentSpace: LearningSpace { spaces.first { $0.id == currentSpaceID } ?? spaces[0] }

    func space(_ id: UUID) -> LearningSpace? { spaces.first { $0.id == id } }

    /// The open studio's disciplines, settings, pauses and study program.
    var state: LearningState { currentSpace.state }

    /// Changes the open studio.
    func changeState(_ change: (inout LearningState) -> Void) {
        changeState(of: currentSpaceID, change)
    }

    func changeState(of spaceID: UUID, _ change: (inout LearningState) -> Void) {
        loadSpacesIfNeeded()
        guard let index = spaces.firstIndex(where: { $0.id == spaceID }) else { return }
        var copy = spaces[index].state
        change(&copy)
        guard copy != spaces[index].state else { return }
        spaces[index].state = copy
        scheduleStateSave()
    }

    func selectSpace(_ id: UUID) {
        loadSpacesIfNeeded()
        guard space(id) != nil, id != currentSpaceID else { return }
        currentSpaceID = id
        AppLibrary.current.settings.set(id.uuidString, forKey: Self.currentSpaceKey)
    }

    @discardableResult
    func addSpace(name: String, symbol: String = "leaf", color: FolderColor = .green) -> LearningSpace {
        loadSpacesIfNeeded()
        let space = LearningSpace(name: name, symbol: symbol, color: color)
        spaces.append(space)
        scheduleStateSave()
        return space
    }

    /// Name, symbol and colour of a studio.
    func updateSpace(_ id: UUID, _ change: (inout LearningSpace) -> Void) {
        loadSpacesIfNeeded()
        guard let index = spaces.firstIndex(where: { $0.id == id }) else { return }
        var copy = spaces[index]
        change(&copy)
        copy.id = id
        guard copy != spaces[index] else { return }
        spaces[index] = copy
        scheduleStateSave()
    }

    /// Takes a studio out of the list (its courses are the caller's business); the last one stays.
    @discardableResult
    func removeSpace(_ id: UUID) -> LearningSpace? {
        loadSpacesIfNeeded()
        guard spaces.count > 1, let index = spaces.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = spaces.remove(at: index)
        if currentSpaceID == id { selectSpace(spaces[min(index, spaces.count - 1)].id) }
        scheduleStateSave()
        return removed
    }

    /// Puts a removed studio back (undo).
    func restoreSpace(_ space: LearningSpace, at index: Int? = nil) {
        loadSpacesIfNeeded()
        guard self.space(space.id) == nil else { return }
        spaces.insert(space, at: min(index ?? spaces.count, spaces.count))
        scheduleStateSave()
    }

    /// The studio a course belongs to: its discipline's, else its own, else the first.
    func spaceID(of course: LearningCourse) -> UUID {
        if let discipline = course.discipline, let owner = spaces.first(where: { $0.state.disciplines.contains { $0.id == discipline } }) {
            return owner.id
        }
        if let studio = course.studio, space(studio) != nil { return studio }
        return spaces[0].id
    }

    func space(of course: LearningCourse) -> LearningSpace { space(spaceID(of: course)) ?? spaces[0] }

    /// The courses of the open studio.
    var studioCourses: [LearningCourse] { courses(ofSpace: currentSpaceID) }

    func courses(ofSpace spaceID: UUID) -> [LearningCourse] {
        courses.records.filter { self.spaceID(of: $0) == spaceID }
    }

    /// The disciplines of every studio, for lists that cross them (the power access).
    var allDisciplines: [LearningDiscipline] { spaces.flatMap(\.state.disciplines) }

    private func scheduleStateSave() {
        stateSave?.cancel()
        stateSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveState()
        }
    }

    private func saveState() {
        stateSave = nil
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(LearningFile(spaces: spaces)).write(to: stateURL, options: .atomic)
        } catch {
            print("LLMDesigner: lernen.json konnte nicht gespeichert werden: \(error)")
        }
    }

    func saveAll() {
        if stateSave != nil {
            stateSave?.cancel()
            saveState()
        }
        courses.saveAll()
    }

    var settings: LearningSettings { state.settings }
    var scheduler: LearningScheduler { LearningScheduler(settings: state.settings) }

    /// The settings that count for a course: those of its studio.
    func settings(for course: LearningCourse) -> LearningSettings { space(of: course).state.settings }

    func scheduler(forCourse courseID: UUID) -> LearningScheduler {
        LearningScheduler(settings: course(courseID).map(settings(for:)) ?? settings)
    }

    /// A discipline of any studio (a course keeps its discipline's name wherever it is shown).
    func discipline(_ id: UUID?) -> LearningDiscipline? {
        guard let id else { return nil }
        return state.disciplines.first { $0.id == id } ?? allDisciplines.first { $0.id == id }
    }

    func course(_ id: UUID) -> LearningCourse? { courses.record(id) }

    /// The courses of a discipline; nil: those of the open studio without one.
    func courses(in discipline: UUID?) -> [LearningCourse] {
        let members = discipline == nil ? studioCourses.filter { $0.discipline == nil } : courses.records.filter { $0.discipline == discipline }
        return members.sorted { $0.createdAt < $1.createdAt }
    }

    /// The folder of a course's files.
    func materialFolder(_ courseID: UUID) -> URL {
        courses.store.folder(of: courseID).appendingPathComponent("Material", isDirectory: true)
    }

    func materialURL(_ material: LearningMaterial, in courseID: UUID) -> URL? {
        guard let file = material.file else { return nil }
        let url = materialFolder(courseID).appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Study notes of lessons

    /// `Lernen/<kurs>/Lesenotizen/<lektion>.json`: what the model wrote down while reading a lesson's pages. They are
    /// kept apart from `kurs.json`, which is written at every answered card, because they are long.
    func notesURL(_ courseID: UUID, lesson lessonID: UUID) -> URL {
        courses.store.folder(of: courseID).appendingPathComponent("Lesenotizen", isDirectory: true).appendingPathComponent("\(lessonID.uuidString).json")
    }

    func lessonNotes(_ courseID: UUID, lesson lessonID: UUID) -> LessonNotes? {
        guard let data = try? Data(contentsOf: notesURL(courseID, lesson: lessonID)) else { return nil }
        return try? JSONDecoder().decode(LessonNotes.self, from: data)
    }

    func saveLessonNotes(_ notes: LessonNotes, course courseID: UUID) throws {
        // A course deleted meanwhile gets no folder back.
        guard course(courseID) != nil else { throw CancellationError() }
        let url = notesURL(courseID, lesson: notes.lesson)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(notes).write(to: url, options: .atomic)
    }

    func deleteLessonNotes(_ courseID: UUID, lesson lessonID: UUID) {
        try? FileManager.default.removeItem(at: notesURL(courseID, lesson: lessonID))
    }

    // MARK: Pauses

    /// The pause a course is in right now, if any (a pause of its studio).
    func activePause(for course: LearningCourse, at date: Date = Date()) -> LearningPause? {
        space(of: course).state.pauses.first { $0.isActive(at: date) && $0.covers(course) }
    }

    /// The open studio's pauses that run now.
    var activePauses: [LearningPause] { state.pauses.filter { $0.isActive() } }

    /// A pause from now (or `start`) until `end`, or open-ended, in the open studio.
    @discardableResult
    func startPause(scope: LearningPause.Scope = .all, start: Date = Date(), end: Date? = nil, reason: String = "") -> LearningPause {
        let pause = LearningPause(start: start, end: end, scope: scope, reason: reason)
        changeState { $0.pauses.append(pause) }
        return pause
    }

    /// Ends a pause now: every card in its range that is due after its start moves on by its length.
    func endPause(_ id: UUID, at now: Date = Date()) {
        guard let space = spaces.first(where: { $0.state.pauses.contains { $0.id == id } }),
              let index = space.state.pauses.firstIndex(where: { $0.id == id }), !space.state.pauses[index].applied else { return }
        var pause = space.state.pauses[index]
        let end = min(pause.end ?? now, now)
        pause.end = max(pause.start, end)
        apply(pause, in: space.id)
        pause.applied = true
        changeState(of: space.id) { $0.pauses[index] = pause }
    }

    /// Pauses whose planned end has passed are applied when the library is opened, in every studio.
    func applyFinishedPauses(now: Date = Date()) {
        for space in spaces {
            for pause in space.state.pauses where !pause.applied {
                guard let end = pause.end, end <= now else { continue }
                endPause(pause.id, at: end)
            }
        }
    }

    /// "Alles" is everything of the pause's studio, not of the others.
    private func apply(_ pause: LearningPause, in spaceID: UUID) {
        guard let end = pause.end else { return }
        let shift = end.timeIntervalSince(pause.start)
        guard shift > 0 else { return }
        for course in courses(ofSpace: spaceID) where pause.covers(course) {
            courses.update(course.id, touch: false) { course in
                for index in course.cards.indices where course.cards[index].state != .new && course.cards[index].due >= pause.start {
                    course.cards[index].due = course.cards[index].due.addingTimeInterval(shift)
                }
            }
        }
    }

    // MARK: The queue

    /// The cards that come up now in this course (or one of its lessons), in order: steps first, then reviews by how
    /// overdue they are, then new cards up to the day's limit, lesson by lesson. The day's limits count for the whole
    /// course, so learning lesson by lesson brings no more new cards than learning the course. A paused course has none.
    func queue(_ courseID: UUID, lesson lessonID: UUID? = nil, at now: Date = Date()) -> [LearningCard] {
        guard let course = course(courseID), activePause(for: course, at: now) == nil else { return [] }
        let calendar = Calendar.current
        let endOfDay = calendar.startOfDay(for: now).addingTimeInterval(LearningScheduler.day)
        let all = course.cards.filter { !$0.suspended }
        let reviewedToday = all.filter { card in card.history.contains { calendar.isDate($0.date, inSameDayAs: now) && $0.state == .review } }.count
        let introducedToday = all.filter { card in card.history.first.map { calendar.isDate($0.date, inSameDayAs: now) } ?? false }.count
        let active = lessonID.map { id in all.filter { $0.lesson == id } } ?? all
        let steps = active.filter { ($0.state == .learning || $0.state == .relearning) && $0.due <= now.addingTimeInterval(60) }.sorted { $0.due < $1.due }
        let limits = settings(for: course)
        let reviews = active.filter { $0.state == .review && $0.due < endOfDay }.sorted { $0.due < $1.due }
            .prefix(max(0, limits.reviewsPerDay - reviewedToday))
        // New cards in the order of the lessons; cards without a lesson after them.
        let rank = Dictionary(uniqueKeysWithValues: course.lessons.enumerated().map { ($1.id, $0) })
        func order(_ card: LearningCard) -> Int { card.lesson.flatMap { rank[$0] } ?? course.lessons.count }
        let fresh = active.filter { $0.state == .new }
            .sorted { order($0) != order($1) ? order($0) < order($1) : $0.createdAt < $1.createdAt }
            .prefix(max(0, limits.newPerDay - introducedToday))
        return steps + reviews + fresh
    }

    /// What a lesson's row shows: the cards that come up now when learning it, and all its cards.
    func lessonCounts(_ courseID: UUID, lesson lessonID: UUID, at now: Date = Date()) -> (due: Int, total: Int) {
        let total = course(courseID)?.cards.filter { $0.lesson == lessonID }.count ?? 0
        return (total == 0 ? 0 : queue(courseID, lesson: lessonID, at: now).count, total)
    }

    /// Steps still waiting a few minutes (shown as "gleich wieder").
    func waitingSteps(_ courseID: UUID, at now: Date = Date()) -> [LearningCard] {
        guard let course = course(courseID) else { return [] }
        let endOfDay = Calendar.current.startOfDay(for: now).addingTimeInterval(LearningScheduler.day)
        return course.cards.filter { !$0.suspended && ($0.state == .learning || $0.state == .relearning) && $0.due > now.addingTimeInterval(60) && $0.due < endOfDay }
    }

    /// Answers a card and returns it as it is now.
    @discardableResult
    func answer(_ cardID: UUID, in courseID: UUID, _ rating: CardRating, at now: Date = Date()) -> LearningCard? {
        guard let card = course(courseID)?.card(cardID) else { return nil }
        let next = scheduler(forCourse: courseID).answer(card, rating, at: now)
        courses.update(courseID) { $0.updateCard(cardID) { $0 = next } }
        return next
    }

    // MARK: Statistics

    /// Where the person stands in the course: the newest grade of every tested lesson, averaged over the scores.
    func standing(_ courseID: UUID) -> (grade: LessonGrade, tested: Int, lessons: Int)? {
        guard let course = course(courseID) else { return nil }
        let scores = course.lessons.compactMap { course.latestGrade(of: $0.id)?.score }
        guard !scores.isEmpty else { return nil }
        return (LessonGrade(score: scores.reduce(0, +) / Double(scores.count)), scores.count, course.lessons.count)
    }

    func stats(_ courseID: UUID, at now: Date = Date()) -> CourseStats {
        guard let course = course(courseID) else { return CourseStats() }
        return Self.stats(of: course, queue: queue(courseID, at: now).count, at: now)
    }

    nonisolated static func stats(of course: LearningCourse, queue: Int, at now: Date) -> CourseStats {
        var stats = CourseStats()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        stats.total = course.cards.count
        stats.dueNow = queue
        var recent: (kept: Int, all: Int) = (0, 0)
        var perDay = [Int](repeating: 0, count: 30)
        var forecast = [Int](repeating: 0, count: 14)
        for card in course.cards {
            if card.suspended { stats.suspended += 1; continue }
            switch card.state {
            case .new: stats.new += 1
            case .learning, .relearning: stats.learning += 1
            case .review: if card.isMature { stats.mature += 1 } else { stats.young += 1 }
            }
            if card.state != .new, card.due < today.addingTimeInterval(LearningScheduler.day) { stats.dueToday += 1 }
            if card.state == .review {
                let days = Int(floor(card.due.timeIntervalSince(today) / LearningScheduler.day))
                if days >= 0, days < 14 { forecast[days] += 1 }
            }
            for review in card.history {
                let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: review.date), to: today).day ?? 999
                if age == 0 { stats.reviewsToday += 1 }
                if age >= 0, age < 30 {
                    perDay[29 - age] += 1
                    if review.state == .review {
                        recent.all += 1
                        if review.rating != .again { recent.kept += 1 }
                    }
                }
            }
        }
        stats.retention = recent.all == 0 ? nil : Double(recent.kept) / Double(recent.all)
        stats.history = perDay
        stats.forecast = forecast
        let scores = course.quizzes.compactMap(\.score)
        stats.quizScore = scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count)
        return stats
    }

    /// Days in a row with at least one answered card in the open studio, up to today; days of its pauses don't break it.
    func streak(at now: Date = Date()) -> Int {
        let calendar = Calendar.current
        var days = Set<Date>()
        for course in studioCourses {
            for card in course.cards { for review in card.history { days.insert(calendar.startOfDay(for: review.date)) } }
        }
        var paused = Set<Date>()
        for pause in state.pauses {
            var day = calendar.startOfDay(for: pause.start)
            let end = calendar.startOfDay(for: pause.end ?? now)
            while day <= end, paused.count < 4_000 {
                paused.insert(day)
                day = day.addingTimeInterval(LearningScheduler.day)
            }
        }
        var count = 0
        var day = calendar.startOfDay(for: now)
        // Today without answers yet doesn't break the run.
        if !days.contains(day) { day = day.addingTimeInterval(-LearningScheduler.day) }
        while days.contains(day) || paused.contains(day) {
            if days.contains(day) { count += 1 }
            day = day.addingTimeInterval(-LearningScheduler.day)
            if count > 3_650 { break }
        }
        return count
    }

    /// How a discipline's tree grows: known cards, answers, material, quizzes and finished courses count.
    func growth(of disciplineID: UUID?, at now: Date = Date()) -> TreeGrowth {
        let members = courses(in: disciplineID)
        var growth = TreeGrowth()
        var known = 0
        var total = 0
        var retentions: [Double] = []
        for course in members {
            let stats = Self.stats(of: course, queue: 0, at: now)
            let reviews = course.cards.reduce(0) { $0 + $1.history.count }
            growth.score += Double(stats.mature) * 1.0 + Double(stats.young) * 0.5 + Double(stats.learning) * 0.2 + Double(reviews) * 0.03
                + Double(course.materials.count) * 0.5 + Double(course.quizzes.count) * 1 + (course.finished ? 12 : 0) + 1
            known += stats.known
            total += stats.total
            if let retention = stats.retention { retentions.append(retention) }
            growth.fruits += (course.finished ? 1 : 0) + course.quizzes.filter { ($0.score ?? 0) >= 0.8 }.count
        }
        growth.stage = members.isEmpty ? 0.03 : max(0.08, 1 - exp(-growth.score / 70))
        growth.leaves = total == 0 ? 0.15 : min(1, 0.2 + 0.8 * Double(known) / Double(max(total, 1)))
        let retention = retentions.isEmpty ? 0.5 : retentions.reduce(0, +) / Double(retentions.count)
        growth.blossoms = min(1, Double(streak(at: now)) / 14) * 0.6 + (growth.stage > 0.3 ? retention * 0.4 : 0)
        growth.fruits = min(growth.fruits, 24)
        return growth
    }
}
