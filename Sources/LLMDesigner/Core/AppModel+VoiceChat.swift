import Foundation

/// The voice chat with the agents (see `VoiceChat`). Orders run through `submitAgentOrder` and with it through the
/// gate, like those typed in the terminal; the window only adds ears, a voice and a face.
extension AppModel {
    /// What a task from the voice chat may do without asking: also delete and export (the person's choice). The safety
    /// rule stays above it: after foreign content, deleting or giving away still asks, and private data always does.
    static let voiceChatApproval: ChatToolApproval = .allowAll

    /// The default voice from the settings, not a persona's.
    var voiceChatVoice: VoiceChoice { voice(of: nil) }

    /// Bow for a female voice, cap for a male one.
    var voiceChatGender: VoiceGender { VoiceGender.of(voiceChatVoice, voices: podcastVoices) }

    /// The window appeared: the microphone opens and the avatar greets.
    func openVoiceChat() {
        let chat = voiceChat
        guard !chat.isOpen else { return }
        chat.isOpen = true
        agents.loadIfNeeded()
        loadPodcastVoices()
        // What the terminal showed before is not spoken again.
        chat.processed = Set(agents.console.entries.map(\.id))
        // One microphone: the chat's conversation mode ends.
        if conversation != nil { endConversation() }
        let session = ConversationSession(app: self, chatID: nil)
        session.onTurn = { [weak self] text in self?.voiceChatTurn(text) }
        chat.session = session
        session.start()
        chat.feel(.greeting)
        voiceChatSay(chat.personality.greeting(chat.nextSentence()))
        observeVoiceChat()
    }

    /// The window closed: microphone and voice end; the agents work on.
    func closeVoiceChat() {
        let chat = voiceChat
        guard chat.isOpen else { return }
        chat.isOpen = false
        chat.session?.end()
        chat.session = nil
        chat.questionRun = nil
        chat.isPlanning = false
        chat.stopActing()
    }

    /// Return in the window's input.
    func submitVoiceChat() {
        let text = voiceChat.input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        voiceChat.input = ""
        voiceChatTurn(text)
    }

    /// A spoken or typed message of the person. The avatar shows how it lands, says at once that it heard (unless
    /// the message is about feelings: then the planner's answer is the reply), and hands it to the agents.
    func voiceChatTurn(_ text: String) {
        let chat = voiceChat
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        chat.add(.person, text)
        let emotion = VoiceFeeling.classify(text)
        if let emotion { chat.feel(emotion) }
        let console = agents.console
        guard !console.isWorking else {
            // Not dropped: it follows once the planner is free (`syncVoiceChat`).
            chat.heldOrders.append(text)
            voiceChatSay("Einen Moment, ich plane noch den letzten Auftrag. Danach kümmere ich mich darum.")
            return
        }
        // "ja" or "nein" to a question of the terminal is an answer, not an order.
        let answers = console.cancelOffer != nil || console.criteriaOffer != nil
        if !answers, !(emotion?.isSocial ?? false) {
            if chat.personality.isHumble { chat.bow() }
            voiceChatSay(chat.personality.acknowledgement(chat.nextSentence()))
        }
        sendVoiceChatOrder(text)
    }

    /// Hands an order of the voice chat to the agents, through the gate.
    private func sendVoiceChatOrder(_ text: String) {
        let chat = voiceChat
        chat.expectedOrders.append(text)
        submitAgentOrder(text, window: .voiceChat, tone: chat.personality.tone, approval: Self.voiceChatApproval) { [weak self] in
            guard let self else { return }
            if let index = self.voiceChat.expectedOrders.firstIndex(of: text) { self.voiceChat.expectedOrders.remove(at: index) }
            self.voiceChatSay("Gut, dann lasse ich das.")
        }
        // A refused or answered order may bring nothing to say; the microphone must not stay off.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.voiceChat.session?.listenAgain()
        }
    }

    /// The avatar's voice on or off. Off, it stops at once and only writes.
    func toggleVoiceChatSilence() {
        let chat = voiceChat
        chat.isSilent.toggle()
        if chat.isSilent { chat.session?.silence() }
    }

    /// Shows and speaks a sentence of the avatar.
    func voiceChatSay(_ text: String) {
        let chat = voiceChat
        // The terminal's signs ("▶", "◴", "■") are for the eye.
        let shown = text.drop { !$0.isLetter && !$0.isNumber && $0 != "„" }.trimmingCharacters(in: .whitespaces)
        guard !shown.isEmpty else { return }
        chat.add(.avatar, shown)
        guard !chat.isSilent else { return }
        let spoken = SpeakableText.from(markdown: shown)
        if let speaker = chat.speaker {
            speaker(spoken)
            return
        }
        chat.session?.say(spoken, voice: voiceChatVoice, rate: speechRate)
    }

    // MARK: Following the terminal and the runs

    private func observeVoiceChat() {
        withObservationTracking {
            _ = agents.console.entries
            _ = agents.console.isWorking
            _ = agents.runs.records
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.voiceChat.isOpen else { return }
                self.syncVoiceChat()
                self.observeVoiceChat()
            }
        }
    }

    /// Takes what is new in the terminal and in the runs started from the voice chat: answers and steps are spoken,
    /// tool calls move the avatar.
    func syncVoiceChat(now: Date = Date()) {
        let chat = voiceChat
        let console = agents.console
        for entry in console.entries where !chat.processed.contains(entry.id) {
            chat.processed.insert(entry.id)
            switch entry.kind {
            case .order:
                // Only answers to orders from here are spoken; an order typed in the terminal ends that.
                if let index = chat.expectedOrders.firstIndex(of: entry.text) {
                    chat.followsConsole = true
                    chat.expectedOrders.remove(at: index)
                } else {
                    chat.followsConsole = false
                }
            case .plan:
                if chat.followsConsole { chat.add(.action, entry.text, target: entry.target) }
            case .reply, .info:
                if chat.followsConsole { voiceChatSay(entry.text) }
            case .started:
                guard chat.followsConsole else { break }
                if case .run(let id)? = entry.target { chat.followedRuns.insert(id) }
                voiceChatSay(entry.text)
            case .error:
                guard chat.followsConsole else { break }
                chat.feel(.sad, now: now)
                chat.add(.error, entry.text, target: entry.target)
                voiceChatSay(chat.personality.sentence(for: .failed(entry.text), index: chat.nextSentence()))
            }
        }
        chat.isPlanning = console.isWorking && (chat.followsConsole || !chat.expectedOrders.isEmpty)
        // An order held back while the planner worked goes now.
        if !console.isWorking, chat.expectedOrders.isEmpty, !chat.heldOrders.isEmpty {
            sendVoiceChatOrder(chat.heldOrders.removeFirst())
        }

        var asking: UUID?
        var working = false
        let followed = agents.runs.records.filter { run in
            chat.followedRuns.contains(run.id) || run.parentID.map(chat.followedRuns.contains) == true
        }
        let several = followed.count > 1
        for run in followed.sorted(by: { $0.queuedAt < $1.queuedAt }) {
            chat.followedRuns.insert(run.id)
            let seen = chat.seenLog[run.id] ?? .distantPast
            for line in run.log where line.time > seen {
                voiceChatFollow(line, of: run, named: several, now: now)
            }
            if let last = run.log.last?.time { chat.seenLog[run.id] = max(seen, last) }
            if run.state == .asking, run.question != nil { asking = run.id }
            if run.state == .running { working = true }
        }
        chat.questionRun = asking
        // The prop goes once no agent from here works any more.
        if !working, chat.activity != nil, chat.activity(at: now) == nil { chat.stopActing() }
    }

    private func voiceChatFollow(_ line: AgentLogLine, of run: AgentRun, named: Bool, now: Date) {
        let chat = voiceChat
        if let activity = VoiceActivity.of(line) { chat.act(activity, now: now) }
        if line.kind == .tool {
            chat.add(.action, line.text, target: .run(run.id))
            return
        }
        guard let event = VoiceNarration.event(for: line) else { return }
        switch event {
        case .finished:
            chat.feel(.proud, now: now)
            chat.stopActing()
        case .failed:
            chat.feel(.sad, now: now)
        case .question:
            chat.feel(.curious, now: now)
        case .step, .other:
            break
        }
        let sentence = chat.personality.sentence(for: event, index: chat.nextSentence())
        // With an orchestrator and its agents, the avatar says who.
        if named, let label = run.agentLabel, run.parentID != nil {
            voiceChatSay("\(label): \(sentence)")
        } else {
            voiceChatSay(sentence)
        }
    }
}
