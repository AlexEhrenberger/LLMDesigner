import Foundation
import Testing
@testable import LLMDesigner

@Suite("Voice-Chat")
@MainActor
struct VoiceChatTests {
    // MARK: Feelings

    @Test("Wörter der Person ergeben das passende Gefühl")
    func emotionsFromWords() {
        #expect(VoiceFeeling.classify("Danke, das ist super!") == .happy)
        #expect(VoiceFeeling.classify("Wow, endlich!") == .excited)
        #expect(VoiceFeeling.classify("Das ist leider schiefgegangen") == .sad)
        #expect(VoiceFeeling.classify("So ein Mist, das klappt nicht") == .sorry)
        #expect(VoiceFeeling.classify("Echt? Krass.") == .surprised)
        #expect(VoiceFeeling.classify("Ich liebe dich, kleiner Roboter") == .love)
        #expect(VoiceFeeling.classify("Hallo, schreib mir einen Text") == .greeting)
        #expect(VoiceFeeling.classify("Wie spät ist es") == .curious)
        #expect(VoiceFeeling.classify("Kannst du das Dokument kürzen?") == .curious)
        // "hi" is not in "hilf", "mist" not in "Mistel".
        #expect(VoiceFeeling.classify("Hilf mir bei der Mistel-Recherche") != .greeting)
        #expect(VoiceFeeling.classify("Hilf mir bei der Mistel-Recherche") != .sorry)
        #expect(VoiceFeeling.classify("") == nil)
    }

    @Test("Gefühle über die Person brauchen kein „Alles klar“ vorweg")
    func socialEmotions() {
        #expect(VoiceEmotion.greeting.isSocial)
        #expect(VoiceEmotion.happy.isSocial)
        #expect(!VoiceEmotion.curious.isSocial)
        #expect(!VoiceEmotion.excited.isSocial)
    }

    // MARK: Activities

    @Test("Actions und Schritte zeigen die passende Tätigkeit")
    func activities() {
        #expect(VoiceActivity.of(action: "writer.create") == .writing)
        #expect(VoiceActivity.of(action: "presenter.slide.add") == .presenting)
        #expect(VoiceActivity.of(action: "web_search") == .searching)
        #expect(VoiceActivity.of(action: "finance.account.list") == .calculating)
        #expect(VoiceActivity.of(action: "calendar.event.create") == .organizing)
        #expect(VoiceActivity.of(action: "git.commit") == .working)
        let tool = AgentLogLine(time: Date(), kind: .tool, text: "writer.append „Bienen“ → ok")
        #expect(VoiceActivity.of(tool) == .writing)
        let step = AgentLogLine(time: Date(), kind: .step, text: "Schritt 2/2: Präsentation bauen (Agent)")
        #expect(VoiceActivity.of(step) == .presenting)
        #expect(VoiceActivity.of(AgentLogLine(time: Date(), kind: .info, text: "x")) == nil)
    }

    // MARK: Narration

    @Test("Aus dem Protokoll wird, was der Avatar sagt")
    func narration() {
        func event(_ kind: AgentLogLine.Kind, _ text: String) -> VoiceNarration.Event? {
            VoiceNarration.event(for: AgentLogLine(time: Date(), kind: kind, text: text))
        }
        #expect(event(.step, "Schritt 1/3: Aufsatz schreiben (Agent)") == .step(number: 1, total: 3, title: "Aufsatz schreiben"))
        #expect(event(.done, "Fertig: 3 von 3 Schritten erledigt.") == .finished("3 von 3 Schritten erledigt."))
        #expect(event(.done, "Schritt 1 erledigt: ein langer Bericht") == nil)
        #expect(event(.done, "Agent 2 fertig: lang") == .other("Agent 2 ist fertig."))
        #expect(event(.error, "Schritt 2 nicht erledigt: Kein Modell geladen.") == .failed("Kein Modell geladen."))
        #expect(event(.error, "writer.create → Fehler") == nil)
        #expect(event(.question, "Wartet auf dich: Dokument löschen – Bienen. Grund: Löschen fragt immer.") == .question("Dokument löschen – Bienen"))
        #expect(event(.tool, "writer.create → ok") == nil)
    }

    // MARK: Personalities

    @Test("Presets decken alle vier Charakterzüge ab und füllen ihre Sätze")
    func personalities() {
        let presets = VoicePersonality.presets
        #expect(Set(presets.map(\.id)).count == presets.count)
        #expect(Set(presets.flatMap(\.traits)) == Set(VoiceTrait.allCases))
        #expect(VoicePersonality.preset("gibt-es-nicht").id == VoicePersonality.defaultID)
        for preset in presets {
            #expect(!preset.tone.isEmpty && !preset.acknowledgements.isEmpty && !preset.greetings.isEmpty)
            let step = preset.sentence(for: .step(number: 2, total: 3, title: "Folien bauen"), index: 0)
            #expect(step.contains("Folien bauen") && step.contains("2") && !step.contains("{"))
            let done = preset.sentence(for: .finished("3 von 3 Schritten erledigt"), index: 1)
            #expect(done.contains("3 von 3 Schritten erledigt.") && !done.contains("{"))
            let question = preset.sentence(for: .question("Dokument löschen"), index: 0)
            #expect(question.contains("Dokument löschen") && !question.contains("{"))
        }
        #expect(VoicePersonality.preset("professor").hasGlasses)
        #expect(VoicePersonality.preset("frechdachs").isCheeky)
        #expect(VoicePersonality.preset("butler").isHumble)
        // A plan of one step is not counted.
        #expect(VoicePersonality.preset("nova").sentence(for: .step(number: 1, total: 1, title: "Text schreiben"), index: 0) == "Text schreiben.")
    }

    @Test("Der Planer bekommt Ton und Identität")
    func plannerPrompt() {
        let prompt = AgentPlanner.systemPrompt(draft: nil, status: "keiner arbeitet", console: true, tone: "frech.")
        #expect(prompt.contains("KI-Agent der Mac-App „LLM Designer“"))
        #expect(prompt.contains("Writer Studio") && prompt.contains("Presenter Studio") && prompt.contains("AgentSteps"))
        #expect(prompt.contains("Dein Ton: frech."))
        #expect(!AgentPlanner.systemPrompt(draft: nil, status: "", console: true).contains("Dein Ton"))
    }

    // MARK: Voice

    @Test("Schleife für eine weibliche, Cap für eine männliche Qwen-Stimme")
    func gender() {
        #expect(VoiceGender.of(VoiceChoice(engine: .qwenSmall, qwenVoice: "serena")) == .female)
        #expect(VoiceGender.of(VoiceChoice(engine: .qwenLarge, qwenVoice: "aiden")) == .male)
        #expect(VoiceGender.of(VoiceChoice(engine: .qwenSmall, qwenVoice: "unbekannt")) == .unknown)
    }

    // MARK: Following the terminal and the runs

    @Test("Nur Antworten auf Aufträge aus dem Voice-Chat werden gesprochen")
    func followsOwnOrders() {
        let app = TestApp.model()
        let chat = app.voiceChat
        let console = app.agents.console
        var spoken: [String] = []
        chat.speaker = { spoken.append($0) }
        defer { chat.speaker = nil }
        chat.processed = Set(console.entries.map(\.id))

        let order = "Voice-Test \(UUID().uuidString.prefix(6)): schreib über Bienen"
        chat.expectedOrders = [order]
        console.add(.order, order)
        console.add(.reply, "Ich schreibe einen kurzen Text über Bienen.")
        console.add(.plan, "1. Text schreiben  [writer.core]")
        app.syncVoiceChat()
        #expect(spoken.contains("Ich schreibe einen kurzen Text über Bienen."))
        #expect(chat.lines.contains { $0.kind == .action && $0.text.hasPrefix("1. Text schreiben") })

        // An order typed in the terminal is not the voice chat's.
        console.add(.order, "Etwas anderes aus dem Terminal")
        console.add(.reply, "Antwort für das Terminal")
        app.syncVoiceChat()
        #expect(!spoken.contains("Antwort für das Terminal"))
    }

    @Test("Läufe aus dem Voice-Chat werden erzählt und bewegen den Avatar")
    func narratesRuns() {
        let app = TestApp.model()
        let chat = app.voiceChat
        var spoken: [String] = []
        chat.speaker = { spoken.append($0) }
        defer {
            chat.speaker = nil
            chat.personalityID = VoicePersonality.defaultID
        }
        chat.personalityID = "nova"

        var run = AgentRun(task: AgentTask(title: "Voice-Lauf \(UUID().uuidString.prefix(6))"), trigger: .terminal)
        let start = Date()
        run.append(.step, "Schritt 1/2: Text schreiben (Agent)", at: start)
        run.append(.tool, "writer.create „Bienen“ → ok", at: start.addingTimeInterval(1))
        let added = app.agents.runs.add(run)
        chat.followedRuns.insert(added.id)
        app.syncVoiceChat(now: start.addingTimeInterval(2))
        // Nova varies her words; both say the step and its title.
        #expect(["Schritt 1 von 2: Text schreiben.", "Jetzt kommt Schritt 1: Text schreiben."].contains(spoken.last ?? ""))
        #expect(chat.activity(at: start.addingTimeInterval(3)) == .writing)
        #expect(chat.lines.contains { $0.kind == .action && $0.text.hasPrefix("writer.create") })

        // Lines already taken are not spoken twice; the end makes the avatar proud.
        app.agents.runs.update(added.id, touch: false) { $0.append(.done, "Fertig: 2 von 2 Schritten erledigt.", at: start.addingTimeInterval(4)) }
        let before = spoken.count
        app.syncVoiceChat(now: start.addingTimeInterval(5))
        #expect(spoken.count == before + 1)
        #expect(spoken.last?.contains("2 von 2 Schritten erledigt.") == true)
        #expect(chat.emotion(at: start.addingTimeInterval(5.5)) == .proud)
        app.agents.runs.remove(added.id)
        chat.followedRuns.remove(added.id)
    }

    @Test("Aufgaben aus dem Voice-Chat dürfen auch löschen; aus dem Terminal bleibt es bei Änderungen")
    func voiceOrdersMayDelete() {
        let app = TestApp.model()
        #expect(AppModel.voiceChatApproval == .allowAll)
        // The safety rule stays above the level: after foreign content, deleting still asks.
        #expect(ChatToolApproval.allowAll.level(for: .destructive, isSensitive: false) == .allow)
        #expect(ChatToolApproval.allowAll.level(for: .destructive, isSensitive: true) == nil)

        // A timed draft is only saved, so nothing runs.
        func draft(_ title: String) -> AgentDraft {
            var schedule = AgentSchedule()
            schedule.kind = .daily
            return AgentDraft(title: title, goal: "Test", steps: [AgentStepDefinition(kind: .agent, title: "Text", instruction: "Schreibe einen Text.", tools: ["writer.core"])],
                              schedule: schedule, sleepAfter: false)
        }
        let voiceTitle = "Voice-Freigabe \(UUID().uuidString.prefix(6))"
        let terminalTitle = "Terminal-Freigabe \(UUID().uuidString.prefix(6))"
        app.startConsoleDraft(draft(voiceTitle), approval: AppModel.voiceChatApproval)
        app.startConsoleDraft(draft(terminalTitle))
        let voice = app.agents.tasks.records.first { $0.title == voiceTitle }
        let terminal = app.agents.tasks.records.first { $0.title == terminalTitle }
        #expect(voice?.options.approval == .allowAll)
        #expect(terminal?.options.approval == .allowWrites)
        for task in [voice, terminal].compactMap({ $0 }) { app.agents.tasks.remove(task.id) }
    }

    @Test("Zwei Aufträge hintereinander: Die Antworten auf beide werden gesprochen")
    func twoOrdersBothAnswered() {
        let app = TestApp.model()
        let chat = app.voiceChat
        let console = app.agents.console
        var spoken: [String] = []
        chat.speaker = { spoken.append($0) }
        defer {
            chat.speaker = nil
            chat.expectedOrders = []
        }
        chat.processed = Set(console.entries.map(\.id))
        let tag = UUID().uuidString.prefix(6)
        let first = "Erster Auftrag \(tag)"
        let second = "Zweiter Auftrag \(tag)"
        // The second was said while the first still waited behind working agents.
        chat.expectedOrders = [first, second]

        console.add(.order, first)
        console.add(.reply, "Antwort eins \(tag)")
        app.syncVoiceChat()
        console.add(.order, second)
        console.add(.reply, "Antwort zwei \(tag)")
        app.syncVoiceChat()
        #expect(spoken.contains("Antwort eins \(tag)"))
        #expect(spoken.contains("Antwort zwei \(tag)"))
        #expect(chat.expectedOrders.isEmpty)
    }

    @Test("Ein Auftrag, während der Planer arbeitet, wird zurückgehalten statt verworfen")
    func orderWhilePlanningIsHeld() {
        let app = TestApp.model()
        let chat = app.voiceChat
        let console = app.agents.console
        var spoken: [String] = []
        chat.speaker = { spoken.append($0) }
        defer {
            chat.speaker = nil
            chat.heldOrders = []
            console.isWorking = false
        }
        console.isWorking = true
        let order = "Später bitte \(UUID().uuidString.prefix(6))"
        app.voiceChatTurn(order)
        #expect(chat.heldOrders == [order])
        #expect(spoken.last?.contains("Danach kümmere ich mich darum") == true)
        #expect(chat.lines.contains { $0.kind == .person && $0.text == order })
    }

    @Test("Stumm geschaltet schreibt der Agent nur noch")
    func silentWritesOnly() {
        let app = TestApp.model()
        let chat = app.voiceChat
        var spoken: [String] = []
        chat.speaker = { spoken.append($0) }
        let before = chat.isSilent
        defer {
            chat.speaker = nil
            chat.isSilent = before
        }
        chat.isSilent = false
        app.toggleVoiceChatSilence()
        #expect(chat.isSilent)
        let sentence = "Stumm \(UUID().uuidString.prefix(6))"
        app.voiceChatSay(sentence)
        #expect(spoken.isEmpty)
        #expect(chat.lines.last?.text == sentence)
        app.toggleVoiceChatSilence()
        app.voiceChatSay(sentence)
        #expect(spoken == [sentence])
    }
}
