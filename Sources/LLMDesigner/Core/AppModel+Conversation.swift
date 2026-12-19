import SwiftUI

/// Conversation mode: speaking instead of typing, answers read aloud, with a wave. It runs in a window of its own
/// beside the main window, like the mini chat, and keeps to its chat whatever the main window shows meanwhile.
extension AppModel {
    /// Needs the macOS 26 speech recognition, like dictation.
    var isConversationAvailable: Bool { isDictationAvailable }

    var canStartConversation: Bool { canStartConversation(in: mainWindowChatID) }

    /// `chatID` nil: in a new chat.
    func canStartConversation(in chatID: Chat.ID?) -> Bool {
        guard isConversationAvailable, conversation == nil else { return false }
        guard let chatID, let chat = chat(chatID) else { return preferredModelId != nil }
        return modelId(for: chat) != nil && !isGenerating(chatID)
    }

    func toggleConversation() {
        if conversation == nil {
            startConversation()
        } else {
            endConversation()
        }
    }

    /// Starts a conversation in a chat: the given one, the one the main window shows, or else a new one with what was
    /// chosen in the composer.
    func startConversation(in chatID: Chat.ID? = nil) {
        let chatID = chatID ?? mainWindowChatID
        guard canStartConversation(in: chatID) else { return }
        isSkillPickerShown = false
        isPersonaPickerShown = false
        speechReader.stop()
        // One microphone: the voice chat stops listening.
        if let voice = voiceChat.session, !voice.isMuted { voice.toggleMute() }
        // Dictated text stays in the composer.
        Task { await stopDictation() }
        let newChat = chatID == nil ? preferredModelId.map { makeNewChat(title: "Neues Gespräch", modelId: $0) } : nil
        let session = ConversationSession(app: self, chatID: chatID, newChat: newChat)
        conversation = session
        ConversationWindow.show()
        session.start()
    }

    /// Ends it and closes its window; closing the window ends it too.
    func endConversation() {
        guard let session = conversation else { return }
        conversation = nil
        session.end()
        ConversationWindow.close()
        // Follow-ups and the outline waited so the model was free to answer.
        if let chatID = session.chatID, chatID == selectedChatID, isPanelShown { refreshOutlineIfNeeded(chatID) }
    }

    /// Something else needs the microphone or speaks: the conversation falls silent until it is switched on again.
    func muteConversation() {
        conversation?.pause()
    }

    /// The conversation's chat, or the one its first turn starts.
    var conversationChat: Chat? {
        guard let conversation else { return nil }
        if let id = conversation.chatID, let chat = chat(id) { return chat }
        return conversation.newChat
    }
    var conversationPersona: Persona? { conversationChat.flatMap(persona(of:)) }

    /// Sends a spoken turn in the conversation's chat. Returns the chat and the answer that is now being written.
    func sendSpoken(_ text: String, in session: ConversationSession) -> (chat: Chat.ID, answer: ChatMessage.ID)? {
        let chatID: Chat.ID
        if let id = session.chatID, chat(id) != nil {
            chatID = id
        } else {
            guard let modelId = preferredModelId else { return nil }
            // Also when the chat was deleted meanwhile.
            var chat = session.newChat ?? Chat(title: "", modelId: modelId)
            chat.id = UUID()
            chat.title = Self.title(for: text)
            chat.hasCustomTitle = false
            insert(chat)
            chatID = chat.id
            // The main window still shows the empty page the conversation began on: the chat appears there. A draft or
            // anything else the person opened meanwhile stays.
            if selectedChatID == nil, sidebarMode == .chats, activeApplication == nil, !homeOpen, selectedDocumentID == nil,
               draft.isEmpty, draftImages.isEmpty, draftDocuments.isEmpty {
                selectedChatID = chatID
                clearNewChatOptions()
            }
        }
        guard !isGenerating(chatID), let model = chat(chatID).flatMap({ modelId(for: $0) }) else { return nil }
        ask(text, images: [], in: chatID, model: model, spoken: true)
        return streamingMessageIDs[chatID].map { (chatID, $0) }
    }
}
