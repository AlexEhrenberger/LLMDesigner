import Foundation

/// How deep the app looks things up before a question is answered. It holds for that one question.
enum GroundingLevel: String, Codable, CaseIterable, Sendable {
    case simple, extended, deep, thorough

    static let symbol = "text.magnifyingglass"

    var label: String {
        switch self {
        case .simple: "einfach"
        case .extended: "erweitert"
        case .deep: "vertieft"
        case .thorough: "tiefgehend"
        }
    }

    var summary: String {
        switch self {
        case .simple: "Nur Wikipedia"
        case .extended: "Wikipedia und eine einfache Websuche"
        case .deep: "Wikipedia und mehrere ausgewählte Quellen aus dem Web, die ganz gelesen werden"
        case .thorough: "Denkmodus, Wikipedia und viele Quellen, dazu eine kritische Diskussion der Ergebnisse"
        }
    }

    /// Wikipedia articles, web searches and pages that are read.
    var articles: Int { self == .thorough ? 3 : 2 }
    var searches: Int {
        switch self {
        case .simple: 0
        case .extended: 1
        case .deep: 3
        case .thorough: 4
        }
    }
    var pages: Int {
        switch self {
        case .simple, .extended: 0
        case .deep: 4
        case .thorough: 6
        }
    }
    /// Characters of material that go to the model at most; a small context gets less.
    var budget: Int {
        switch self {
        case .simple: 6_000
        case .extended: 9_000
        case .deep: 18_000
        case .thorough: 30_000
        }
    }
    var thinks: Bool { self == .thorough }
}

/// Where a grounding looks things up; tests put stand-ins here.
struct GroundingLookup: Sendable {
    struct Page: Sendable {
        var title: String
        var url: String
        var text: String
    }

    var searchWikipedia: @Sendable (_ query: String, _ language: String) async throws -> [WebSource]
    var article: @Sendable (_ title: String, _ language: String) async throws -> Page
    var searchWeb: @Sendable (_ query: String) async throws -> [WebSource]
    var page: @Sendable (_ address: String) async throws -> Page

    static func live(readerFallback: Bool) -> GroundingLookup {
        GroundingLookup(
            searchWikipedia: { try await WikipediaClient().search($0, language: $1, limit: 4).hits },
            article: {
                let article = try await WikipediaClient().article($0, language: $1)
                return Page(title: article.title, url: article.url, text: article.fullText)
            },
            searchWeb: { try await DuckDuckGoSearch().search($0, limit: 8) },
            page: {
                let page = try await PageReader(useReaderFallback: readerFallback).read($0)
                return Page(title: page.title ?? page.url, url: page.url, text: page.text)
            }
        )
    }
}

/// One grounding: search words from the question, Wikipedia, the web, and what they say as material for the answer.
/// The app does the looking up, not the model with tools, so every step of the chosen level happens, also with small
/// models and with those that can't call tools.
struct GroundingRun: Sendable {
    let level: GroundingLevel
    let question: String
    /// The answer before the question; "Und wie alt ist er?" needs it.
    var previousAnswer: String?
    let budget: Int
    var language = WikipediaClient.defaultLanguage
    var lookup: GroundingLookup
    /// Asks the model for a short JSON answer.
    let ask: @Sendable (_ system: String, _ user: String) async throws -> String
    /// Whether these words may go to the web; a text means no and is the reason.
    let refusal: @MainActor @Sendable (_ searches: [String]) async -> String?
    /// Shows a step in the answer, again when it is done.
    let report: @MainActor @Sendable (ToolStep) -> Void

    struct Plan: Equatable, Sendable {
        var wikipedia: [String]
        var web: [String]
    }

    private struct Source: Sendable {
        var title: String
        var url: String
        var date: String?
        var text: String
    }

    /// The material and what to do with it, for the newest question. Throws only when the answer was stopped.
    func run() async throws -> String {
        let plan = await makePlan()
        try Task.checkCancellation()
        let articles = try await readWikipedia(plan.wikipedia)
        var hits: [WebSource] = []
        var pages: [Source] = []
        if !plan.web.isEmpty {
            if let reason = await refusal(plan.web) {
                var step = ToolStep(kind: .search, argument: plan.web.joined(separator: " · "))
                step.status = .failed
                step.error = reason
                await report(step)
            } else {
                hits = try await searchWeb(plan.web)
                if level.pages > 0, !hits.isEmpty {
                    let chosen = await choosePages(from: hits)
                    try Task.checkCancellation()
                    pages = try await readPages(chosen)
                }
            }
        }
        let terms = PersonaFileTools.terms(of: ([question] + plan.wikipedia + plan.web).joined(separator: " "))
        return Self.material(level: level, articles: articles, pages: pages, hits: hits, terms: terms, budget: budget)
    }

    // MARK: Search words

    private func makePlan() async -> Plan {
        var user = ""
        if let previousAnswer, !previousAnswer.isEmpty { user += "Bisher im Gespräch (Auszug):\n\(previousAnswer.prefix(800))\n\n" }
        user += "Nachricht der Person:\n\(question.prefix(3_000))\n\n"
        user += "Schreibe Suchbegriffe, mit denen sich die Nachricht belegen lässt. "
        user += "\"wikipedia\": 1 bis \(level.articles) Titel von Artikeln, der wichtigste zuerst. "
        if level.searches == 0 {
            user += "\"web\": leere Liste."
        } else {
            let count: String = level.searches == 1 ? "genau eine Suchanfrage" : "\(level.searches) verschiedene Suchanfragen"
            let critical: String = level == .thorough ? "; eine davon sucht Kritik, Gegenpositionen oder Zweifel." : "."
            user.append("\"web\": \(count), je 2 bis 8 Wörter\(critical)")
        }
        user += "\nAntworte nur mit JSON: {\"wikipedia\": [\"…\"], \"web\": [\"…\"]}"
        let date = Date().formatted(date: .complete, time: .omitted)
        let answer = try? await ask("Du wählst Suchbegriffe für eine Recherche. Heute ist \(date). Du antwortest nur mit JSON.", user)
        return Self.plan(from: answer ?? "", question: question, level: level)
    }

    /// The model's search words, or the question itself when it named none.
    static func plan(from answer: String, question: String, level: GroundingLevel) -> Plan {
        let json = StudioJSON.object(in: answer)
        func list(_ key: String) -> [String] {
            let values = json?[key] as? [String] ?? (json?[key] as? String).map { [$0] } ?? []
            var seen: Set<String> = []
            return values.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(150)) }
                .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        }
        let fallback = [String(question.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(150))].filter { !$0.isEmpty }
        let wikipedia = list("wikipedia"), web = list("web")
        return Plan(wikipedia: Array((wikipedia.isEmpty ? fallback : wikipedia).prefix(level.articles)),
                    web: Array((web.isEmpty ? fallback : web).prefix(level.searches)))
    }

    // MARK: Looking up

    private func readWikipedia(_ terms: [String]) async throws -> [Source] {
        var sources: [Source] = []
        for term in terms {
            var edition = language
            var found = try await search(.wikiSearch, term, language: edition) { try await lookup.searchWikipedia(term, edition) }
            // Some topics only the English edition has.
            if found.isEmpty, language != "en" {
                edition = "en"
                found = try await search(.wikiSearch, term, language: "en") { try await lookup.searchWikipedia(term, "en") }
            }
            guard let hit = found.first(where: { hit in !sources.contains { $0.url == hit.url } }) else { continue }
            let language = edition
            let step = ToolStep(kind: .wikiArticle, argument: hit.title, language: language)
            if let page = try await read(step, { try await lookup.article(hit.title, language) }), !sources.contains(where: { $0.url == page.url }) {
                sources.append(Source(title: "Wikipedia: \(page.title)", url: page.url, text: page.text))
            }
        }
        return sources
    }

    /// One after the other: DuckDuckGo blocks many requests at once.
    private func searchWeb(_ queries: [String]) async throws -> [WebSource] {
        var lists: [[WebSource]] = []
        for query in queries { lists.append(try await search(.search, query, language: nil) { try await lookup.searchWeb(query) }) }
        // The best of each search first, every address once. Wikipedia has been asked already.
        var seen: Set<String> = []
        var hits: [WebSource] = []
        for rank in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where rank < list.count {
                let hit = list[rank]
                guard !hit.host.hasSuffix("wikipedia.org"), seen.insert(AppModel.addressKey(hit.url)).inserted else { continue }
                hits.append(hit)
            }
        }
        return hits
    }

    private func search(_ kind: ToolStep.Kind, _ query: String, language: String?, _ lookUp: () async throws -> [WebSource]) async throws -> [WebSource] {
        var step = ToolStep(kind: kind, argument: query, language: language)
        await report(step)
        do {
            let hits = try await lookUp()
            step.status = .done
            step.sources = hits
            await report(step)
            return hits
        } catch {
            try Task.checkCancellation()
            step.status = .failed
            step.error = error.localizedDescription
            await report(step)
            return []
        }
    }

    private func read(_ started: ToolStep, _ lookUp: @Sendable () async throws -> GroundingLookup.Page) async throws -> GroundingLookup.Page? {
        var step = started
        await report(step)
        do {
            let page = try await lookUp()
            step.status = .done
            step.sources = [WebSource(title: page.title, url: page.url)]
            await report(step)
            return page
        } catch {
            try Task.checkCancellation()
            step.status = .failed
            step.error = error.localizedDescription
            await report(step)
            return nil
        }
    }

    /// The model picks by number; the addresses themselves always come from the search, never from the model.
    private func choosePages(from hits: [WebSource]) async -> [WebSource] {
        guard hits.count > level.pages else { return hits }
        let offered = Array(hits.prefix(16))
        let list = offered.enumerated().map { index, hit -> String in
            let date = hit.date.map { ", \($0)" } ?? ""
            let snippet = hit.snippet.map { ": \($0.prefix(200))" } ?? ""
            return "[\(index + 1)] \(hit.title) (\(hit.host)\(date))\(snippet)"
        }
        let user = """
        Frage der Person:
        \(question.prefix(1_500))

        \(StudioJSON.framed(list.joined(separator: "\n"), title: "Suchtreffer"))

        Wähle die \(level.pages) Treffer, die die Frage am besten und verlässlichsten beantworten. Bevorzuge Primärquellen, Fachstellen und aktuelle Texte und verschiedene Herausgeber\(level == .thorough ? ", auch mit gegensätzlicher Sicht" : "").
        Antworte nur mit JSON: {"auswahl": [1, 2]}
        """
        let answer = try? await ask("Du wählst Quellen aus. \(StudioJSON.materialHint) Du antwortest nur mit JSON.", user)
        return Self.choice(from: answer ?? "", hits: offered, count: level.pages)
    }

    /// The chosen hits; what is missing is filled up from the top, each publisher once as long as that goes.
    static func choice(from answer: String, hits: [WebSource], count: Int) -> [WebSource] {
        let numbers = (StudioJSON.object(in: answer)?["auswahl"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? String).flatMap(Int.init) }
        var picked: [WebSource] = []
        for number in numbers where hits.indices.contains(number - 1) && !picked.contains(hits[number - 1]) { picked.append(hits[number - 1]) }
        for hit in hits where picked.count < count && !picked.contains(where: { $0.host == hit.host }) { picked.append(hit) }
        for hit in hits where picked.count < count && !picked.contains(hit) { picked.append(hit) }
        return Array(picked.prefix(count))
    }

    private func readPages(_ chosen: [WebSource]) async throws -> [Source] {
        try await withThrowingTaskGroup(of: (Int, Source?).self) { group in
            for (index, hit) in chosen.enumerated() {
                group.addTask {
                    let page = try await read(ToolStep(kind: .openPage, argument: hit.url)) { try await lookup.page(hit.url) }
                    // `url` is the hit's own, so the list of unread hits can leave it out.
                    return (index, page.map { Source(title: $0.title, url: hit.url, date: hit.date, text: $0.text) })
                }
            }
            var pages: [(Int, Source)] = []
            for try await (index, page) in group { if let page { pages.append((index, page)) } }
            return pages.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    // MARK: Material

    private static func material(level: GroundingLevel, articles: [Source], pages: [Source], hits: [WebSource], terms: [String], budget: Int) -> String {
        let unread = hits.filter { hit in !pages.contains { $0.url == hit.url } }.prefix(pages.isEmpty ? 8 : 4).compactMap { hit in
            hit.snippet.map { Source(title: "\(hit.title) (nur Ausschnitt)", url: hit.url, date: hit.date, text: String($0.prefix(400))) }
        }
        let date = Date().formatted(date: .complete, time: .omitted)
        let head = "Grounding, Stufe „\(level.label)“: Die App hat für diese Nachricht nachgeschlagen. Heute ist \(date)."
        guard !(articles.isEmpty && pages.isEmpty && unread.isEmpty) else {
            return head + " Es fand sich nichts oder die Dienste waren nicht erreichbar. Sage das am Anfang offen und kennzeichne, was du nur aus deinem Wissen beantwortest."
        }
        // The excerpts are short; articles and pages share the rest evenly.
        let full = articles + pages
        let left = budget - unread.reduce(0) { $0 + $1.text.count + 80 }
        let share = full.isEmpty ? 0 : max(600, left / full.count)
        let entries = (full.map { source in
            var source = source
            source.text = excerpt(of: source.text, terms: terms, limit: share)
            return source
        } + unread).map { source in
            StudioJSON.framed("Adresse: \(source.url)\(source.date.map { "\nDatum: \($0)" } ?? "")\n\(source.text)", title: source.title)
        }
        return [head + " " + StudioJSON.materialHint, entries.joined(separator: "\n\n"), instructions(for: level)].joined(separator: "\n\n")
    }

    private static func instructions(for level: GroundingLevel) -> String {
        var text = "Beantworte die Nachricht, indem du zusammenfasst, was diese Quellen dazu sagen. Übernimm nichts, was nicht zur Frage gehört. "
            + "Belege wichtige Aussagen mit Markdown-Links auf die Adressen oben, z. B. [Titel](Adresse), und verwende keine anderen Adressen. "
            + "Was die Quellen nicht hergeben, sage offen."
        switch level {
        case .simple, .extended: break
        case .deep:
            text += " Führe die Quellen zusammen und nenne Unterschiede zwischen ihnen."
        case .thorough:
            text += " Denke gründlich nach und prüfe die Quellen gegeneinander: Wo stimmen sie überein, wo widersprechen sie sich, wie verlässlich und wie aktuell ist jede, welches Interesse hat sie? "
                + "Gliedere die Antwort in: Kurzantwort, Was die Quellen sagen, Kritische Diskussion, Offene Fragen."
        }
        return text
    }

    /// The beginning of a text and the passages that hold most of the search words, in their order.
    static func excerpt(of text: String, terms: [String], limit: Int) -> String {
        guard text.count > limit else { return text }
        let parts = PersonaFileTools.segments(of: text, maxLength: 600).map { String(text[$0]).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let first = parts.first, first.count < limit else { return String(text.prefix(limit)) + " […]" }
        var chosen: Set<Int> = [0]
        var length = first.count
        var ranked: [(index: Int, score: Int)] = []
        for index in parts.indices.dropFirst() {
            let lowered = parts[index].lowercased()
            ranked.append((index, terms.filter { lowered.contains($0) }.count))
        }
        ranked.sort { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
        for (index, _) in ranked where length + parts[index].count + 6 <= limit {
            chosen.insert(index)
            length += parts[index].count + 6
        }
        var result = ""
        var previous = -1
        for index in chosen.sorted() {
            if previous >= 0 { result += index == previous + 1 ? "\n" : "\n[…]\n" }
            result += parts[index]
            previous = index
        }
        return previous == parts.count - 1 ? result : result + "\n[…]"
    }
}

extension AppModel {
    /// The level chosen for the next question in the composer; it goes with that question.
    var draftGrounding: GroundingLevel? {
        get { draftGroundings[selectedChatID ?? newChatDraftKey] }
        set { draftGroundings[selectedChatID ?? newChatDraftKey] = newValue }
    }

    /// The level of the question that is being answered: the button stays on until the answer is there.
    var runningGrounding: GroundingLevel? {
        guard let chat = selectedChat, isGenerating(chat.id) || aiActivity.isWaiting(chat: chat.id) else { return nil }
        return chat.messages.last { $0.role == .user }?.grounding
    }

    /// The slider opens where it was last.
    var lastGroundingLevel: GroundingLevel {
        get { settings.string(forKey: "groundingLevel").flatMap(GroundingLevel.init) ?? .simple }
        set { settings.set(newValue.rawValue, forKey: "groundingLevel") }
    }

    /// Looks up what the newest question needs. The steps show in the answer; the text goes to the model with the
    /// question. Nil when there is nothing to look up or the answer was stopped.
    func runGrounding(_ level: GroundingLevel, chatID: Chat.ID, messageID: ChatMessage.ID, model: String, budget: Int) async -> String? {
        guard let client, let chat = chat(chatID), let index = chat.messages.lastIndex(where: { $0.role == .user }) else { return nil }
        let question = chat.messages[index].content
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let previous = chat.messages[..<index].last { $0.role == .assistant && $0.error == nil }?.content
        // What comes from outside marks the chat's run before the model sees any of it.
        let state = actionRegistry?.runState(id: chatID.uuidString, channel: .chat)
        state?.markUntrusted()
        let run = GroundingRun(
            level: level, question: question, previousAnswer: previous, budget: min(level.budget, budget),
            lookup: groundingLookup ?? .live(readerFallback: webReaderFallback),
            ask: { system, user in
                let answer = try await client.complete(
                    model: model, messages: [ChatPayloadMessage(role: "system", content: system), ChatPayloadMessage(role: "user", content: user)],
                    temperature: 0.2, maxTokens: 400, purpose: "Grounding: Suche vorbereiten"
                )
                return ThinkingSplitter.split(answer).content
            },
            refusal: { [weak self] searches in
                guard let self else { return "Abgebrochen" }
                // The same rule as for the model's own searches: with private material in the chat, the person sees the
                // words first. Pages are only opened from what those searches found.
                let step = ToolStep(kind: .search, argument: searches.joined(separator: "\n"))
                let messages = self.chat(chatID)?.messages ?? []
                return await self.webToolRefusal(for: step, messages: messages, runHasSensitive: state?.hasReadSensitive == true) == nil ? nil : "Nicht erlaubt"
            },
            report: { [weak self] step in
                self?.updateMessage(chatID, messageID) { message in
                    var steps = message.toolSteps ?? []
                    if let position = steps.firstIndex(where: { $0.id == step.id }) { steps[position] = step } else { steps.append(step) }
                    message.toolSteps = steps
                }
            }
        )
        return try? await run.run()
    }
}
