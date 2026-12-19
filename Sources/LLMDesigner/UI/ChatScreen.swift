import SwiftUI
import UniformTypeIdentifiers

struct ChatScreen: View {
    @Environment(AppModel.self) private var app
    @State private var isDropTarget = false

    /// The same condition that puts `HomeView` on screen below.
    private var showsHome: Bool {
        (app.selectedChat?.messages.isEmpty ?? true) && app.homeOpen && app.selectedChatID == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            if let chat = app.selectedChat, !chat.messages.isEmpty {
                MessageList(
                    chat: chat,
                    streamingID: app.streamingMessageIDs[chat.id],
                    exportingIDs: app.exportingIDs,
                    scrollRequest: app.scrollRequest,
                    highlight: app.highlightedTarget
                )
                    .id(chat.id)
                ComposerArea()
            } else if app.homeOpen && app.selectedChatID == nil {
                HomeView()
            } else {
                EmptyChatView()
            }
        }
        .background {
            ZStack {
                Theme.canvas
                // Behind the top bar too, so the whole start page glows, not just the part below the bar.
                if showsHome {
                    HomeBackdrop().transition(.opacity)
                } else if let color = app.activeChatColor {
                    ChatBackdrop(color: color).transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: showsHome)
            .animation(.easeInOut(duration: 0.35), value: app.activeChatColor == nil)
        }
        .onDrop(of: [.fileURL, .image, .utf8PlainText, .plainText], delegate: ChatDropDelegate(isImageTarget: $isDropTarget, onImages: dropImages) { text in
            // Text (from the power access, another app) goes to the end of the message being written.
            let draft = app.draft.trimmingCharacters(in: .whitespacesAndNewlines)
            app.draft = draft.isEmpty ? text : draft + "\n\n" + text
        })
        .overlay {
            if isDropTarget { DropHint() }
        }
        .animation(.easeOut(duration: 0.15), value: isDropTarget)
    }

    /// Pictures and text dropped anywhere on the chat go into the composer; only pictures show the hint.
    private struct ChatDropDelegate: DropDelegate {
        @Binding var isImageTarget: Bool
        let onImages: ([NSItemProvider]) -> Bool
        let onText: (String) -> Void

        private func hasImages(_ info: DropInfo) -> Bool {
            info.hasItemsConforming(to: [.fileURL, .image])
        }

        func validateDrop(info: DropInfo) -> Bool {
            hasImages(info) || info.hasItemsConforming(to: [.utf8PlainText, .plainText])
        }

        func dropEntered(info: DropInfo) {
            isImageTarget = hasImages(info)
        }

        func dropExited(info: DropInfo) {
            isImageTarget = false
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .copy)
        }

        func performDrop(info: DropInfo) -> Bool {
            isImageTarget = false
            if hasImages(info) { return onImages(info.itemProviders(for: [.fileURL, .image])) }
            guard let provider = info.itemProviders(for: [.utf8PlainText, .plainText]).first else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { value, _ in
                guard let text = (value as? NSString).map(String.init), !text.isEmpty else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { onText(text) } }
            }
            return true
        }
    }

    /// Pictures and documents dropped anywhere on the chat go into the composer.
    private func dropImages(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        Task {
            var sources: [AttachmentStore.Source] = []
            var files: [URL] = []
            for provider in providers {
                switch await Self.source(from: provider) {
                case .file(let url): files.append(url)
                case .data(let data): sources.append(.data(data))
                case nil: break
                }
            }
            if !sources.isEmpty { app.attachImages(sources) }
            if !files.isEmpty { app.attach(files: files) }
        }
        return true
    }

    private static func source(from provider: NSItemProvider) async -> AttachmentStore.Source? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
            }
            return url.map { .file($0) }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            let data: Data? = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            return data.map { .data($0) }
        }
        return nil
    }
}

private struct DropHint: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Theme.accent.opacity(0.06))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.accent.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
            )
            .overlay {
                Label("Bilder hier ablegen", systemImage: "photo.on.rectangle.angled")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            .padding(14)
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}

private struct TopBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 2) {
            if !app.isSidebarDocked {
                SidebarToggleButton()
                NewItemMenu()
                    .padding(.trailing, 6)
            }
            Spacer(minLength: 0)
            // The start page has its own violet.
            if app.selectedChatID != nil || !app.homeOpen {
                ChatColorMenu()
            }
            IconButton(systemName: "pip.enter", help: "Im Mini-Chat öffnen (⇧⌘M): ein schmales Fenster, in dem du weiterchattest, während du im Hauptfenster arbeitest", size: 13, frameSize: Theme.titleBarControlSize) {
                OpenInMiniChat(app: app, openWindow: openWindow)(app.selectedChatID)
            }
            PowerButton()
                .padding(.trailing, 2)
            if let chat = app.selectedChat, !chat.messages.isEmpty {
                ChatExportControls(chat: chat)
                if !app.isOutlinePanelShown && app.showsSidePanel(for: chat) {
                    IconButton(systemName: "sidebar.right", help: "Inhaltsverzeichnis einblenden", frameSize: Theme.titleBarControlSize) {
                        app.toggleOutlinePanel()
                    }
                    .padding(.leading, 4)
                }
            }
        }
        .padding(.leading, app.isSidebarDocked ? 14 : Theme.trafficLightInset)
        .padding(.trailing, 14)
        .frame(height: Theme.titleBarHeight)
        .padding(.bottom, Theme.topBarBottomPadding)
        .background(WindowDragArea())
    }
}

/// Always-visible actions for the whole chat: copy as text and export as PDF, with or without table of contents.
private struct ChatExportControls: View {
    @Environment(AppModel.self) private var app
    let chat: Chat
    @State private var hovering = false

    var body: some View {
        let isExporting = app.exportingIDs.contains(chat.id)
        HStack(spacing: 4) {
            CopyButton(help: "Ganzen Chat als Text kopieren", size: 13, frameSize: Theme.titleBarControlSize) {
                app.transcript(of: chat)
            }
            Menu {
                Button("Chat exportieren …", systemImage: "doc.text") {
                    app.exportChat(withOutline: false)
                }
                Button("Chat mit Inhaltsverzeichnis exportieren …", systemImage: "list.bullet.rectangle") {
                    app.exportChat(withOutline: true)
                }
            } label: {
                HStack(spacing: 6) {
                    if isExporting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    Text(progressText ?? "Chat exportieren")
                        .font(.system(size: 12.5, weight: .medium))
                    if !isExporting {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .foregroundStyle(hovering ? Theme.textPrimary : Theme.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: Theme.titleBarControlSize)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Theme.hover : Theme.ink.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.border))
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .onHover { hovering = $0 }
            .disabled(isExporting || app.isGenerating)
            .help(app.isGenerating ? "Warte, bis die Antwort fertig ist" : "Ganzen Chat als PDF exportieren")
        }
    }

    private var progressText: String? {
        guard app.exportingIDs.contains(chat.id) else { return nil }
        return app.outlineGeneratingIDs.contains(chat.id) ? "Erstelle Inhaltsverzeichnis …" : "Erstelle PDF …"
    }
}

/// The messages of a chat, following the answer being written. `isCompact` for the mini chat's narrow window, whose
/// messages don't take part in the main window's right-click menu.
struct MessageList: View {
    @Environment(AppModel.self) private var app
    let chat: Chat
    let streamingID: ChatMessage.ID?
    let exportingIDs: Set<UUID>
    let scrollRequest: ScrollRequest?
    let highlight: OutlineTarget?
    var isCompact = false

    @State private var position = ScrollPosition(edge: .bottom)
    @State private var following = true
    @State private var isNarrow = false

    var body: some View {
        ScrollViewReader { proxy in
            messages
                .onChange(of: scrollRequest) { _, request in
                    guard let request, chat.messages.contains(where: { $0.id == request.target.messageID }) else { return }
                    following = false
                    withAnimation(.smooth(duration: 0.45)) {
                        proxy.scrollTo(request.target.viewID, anchor: .top)
                    }
                }
        }
    }

    private var messages: some View {
        let persona = app.persona(of: chat)
        let portrait = PersonaPortraitSize.fitting(isCompact: isCompact, isNarrow: isNarrow)
        return ScrollView {
            // Deliberately not lazy: LazyVStack's height estimates fight the bottom scroll anchor
            // and send SwiftUI into an endless layout loop (beachball) once the user scrolls up.
            VStack(alignment: .leading, spacing: isCompact ? 22 : 28) {
                if let branch = chat.branch, branch.lastCopiedMessageID == nil {
                    BranchDivider(branch: branch)
                }
                ForEach(chat.messages) { message in
                    MessageRow(
                        message: message,
                        isStreaming: message.id == streamingID,
                        isLast: message.id == chat.messages.last?.id,
                        isExporting: exportingIDs.contains(message.id),
                        highlight: highlight?.messageID == message.id ? highlight : nil,
                        marks: marks(for: message.id),
                        speech: app.speakingMessageID == message.id ? app.speechState : nil,
                        isEditing: !isCompact && app.editingMessageID == message.id,
                        persona: persona,
                        portrait: portrait,
                        live: message.id == streamingID ? app.liveAnswer(message.id) : nil
                    )
                    .equatable()
                    .scrollAnchor(OutlineTarget.viewID(message.id, nil))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        if !isCompact { app.setMessageFrame(frame, for: message.id) }
                    }
                    // Everything above was copied from the chat this one branched off.
                    if let branch = chat.branch, branch.lastCopiedMessageID == message.id {
                        BranchDivider(branch: branch)
                    }
                }
            }
            // A persona's picture stands beside the text; the text keeps its width.
            .frame(maxWidth: Theme.contentWidth + (persona == nil ? 0 : portrait.column))
            .padding(.horizontal, isCompact ? 16 : 28)
            .padding(.top, isCompact ? 8 : 12)
            .padding(.bottom, isCompact ? 20 : 28)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom)
        .bottomFade(isCompact ? 20 : 24)
        .onGeometryChange(for: Bool.self) { $0.size.width < 720 } action: { isNarrow = $0 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            if !isCompact { app.setMessageViewport(frame) }
        }
        .onScrollPhaseChange { _, phase, context in
            // Only the user's own scrolling decides whether we keep following the stream.
            if phase == .idle {
                following = Self.isNearBottom(context.geometry)
            }
        }
        .onScrollGeometryChange(for: Bool.self, of: Self.isNearBottom) { _, nearBottom in
            if nearBottom { following = true }
        }
        .onChange(of: chat.messages.last?.content) { scrollIfFollowing() }
        .onChange(of: chat.messages.last?.reasoning) { scrollIfFollowing() }
        .background {
            // The answer being written grows outside `chat`.
            if let live = streamingID.flatMap(app.liveAnswer) {
                LiveAnswerFollower(live: live, onGrow: scrollIfFollowing)
            }
        }
        .onChange(of: chat.messages.last?.toolSteps) { scrollIfFollowing() }
        .onChange(of: chat.messages.count) {
            following = true
            position.scrollTo(edge: .bottom)
        }
        .overlay(alignment: .bottom) {
            if !following {
                Button {
                    following = true
                    withAnimation(.smooth) { position.scrollTo(edge: .bottom) }
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Theme.elevated))
                        .overlay(Circle().strokeBorder(Theme.strongBorder))
                        .shadow(color: Theme.shade.opacity(0.5), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .animation(.easeOut(duration: 0.15), value: following)
    }

    private func marks(for messageID: ChatMessage.ID) -> BookmarkMarks {
        var marks = BookmarkMarks()
        for bookmark in chat.bookmarks ?? [] where bookmark.target.messageID == messageID {
            if let block = bookmark.target.block { marks.blocks.insert(block) } else { marks.wholeMessage = true }
        }
        return marks
    }

    private func scrollIfFollowing() {
        if following { position.scrollTo(edge: .bottom) }
    }

    private static func isNearBottom(_ geometry: ScrollGeometry) -> Bool {
        geometry.contentOffset.y + geometry.containerSize.height >= geometry.contentSize.height - 60
    }
}

/// Calls `onGrow` whenever the answer being written gets longer.
private struct LiveAnswerFollower: View {
    let live: LiveAnswer
    let onGrow: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: live.content.utf8.count) { onGrow() }
            .onChange(of: live.reasoning.utf8.count) { onGrow() }
    }
}

/// Line where a branched chat leaves the chat it was copied from; a click goes back there.
private struct BranchDivider: View {
    @Environment(AppModel.self) private var app
    let branch: ChatBranch
    @State private var hovering = false

    var body: some View {
        let sourceTitle = app.chatTitle(branch.sourceChatID)
        let isAvailable = sourceTitle != nil
        HStack(spacing: 12) {
            line
            Button { app.openBranchSource(branch) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 11, weight: .semibold))
                    Text(label(sourceTitle))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovering && isAvailable ? Theme.accent : Theme.textTertiary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(hovering && isAvailable ? Theme.hover : .clear))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!isAvailable)
            .onHover { hovering = $0 }
            .help(isAvailable ? "Zur Stelle im ursprünglichen Chat springen" : "Der ursprüngliche Chat wurde gelöscht")
            .layoutPriority(1)
            line
        }
    }

    private var line: some View {
        Rectangle().fill(Theme.border).frame(height: 1)
    }

    private func label(_ sourceTitle: String?) -> String {
        var text = "Abgezweigt von „\(sourceTitle ?? branch.sourceTitle)“"
        if sourceTitle == nil { text += " (gelöscht)" }
        if branch.editedQuestion == true { text += " · Frage bearbeitet" }
        return text
    }
}

private struct ComposerArea: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        VStack(spacing: 8) {
            AIWaitingChatBar(chatID: app.selectedChatID)
            ComposerView(
                text: $app.draft,
                placeholder: placeholder,
                isGenerating: app.isGenerating,
                canSend: app.canSend,
                focusToken: app.selectedChatID,
                onSend: app.send,
                onStop: app.stop
            )
            ComposerFootnote()
        }
        .frame(maxWidth: Theme.contentWidth + 16)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }

    private var placeholder: String {
        if let persona = app.activePersona { return "Nachricht an \(persona.displayName)" }
        if let model = app.currentModel { return "Nachricht an \(model.displayName)" }
        return "Nachricht schreiben"
    }
}

/// Under the composer: memory and context of the chat, on the right what the chat is linked with and the grounding of the
/// next message. Below that a short notice when there is one (e.g. Qwen TTS not reachable).
private struct ComposerFootnote: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            ToolbarFlow(spacing: 8, rowSpacing: 6, leading: true) {
                ChatSetupBar()
                // Together, so in a narrow window both move to the next row and stay at the right.
                HStack(spacing: 8) {
                    LinkButton()
                    GroundingButton()
                }
                .toolbarTrailing()
            }
            if let notice = app.notice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warning)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// The empty chat page: greeting and composer in the middle. The start page (`HomeView`) has the same on top.
private struct EmptyChatView: View {
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            NewChatStart()
            Spacer(minLength: 24)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 720)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The greeting (or the persona's), help when the model server can't be reached, and the composer of a new chat.
struct NewChatStart: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        VStack(spacing: 0) {
            if let persona = app.activePersona {
                PersonaWelcome(persona: persona) { modelSummary }
                    .padding(.bottom, 26)
            } else {
                VStack(spacing: 14) {
                    LogoMark(size: 54)
                    Text("Was entwerfen wir heute?")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    modelSummary
                }
                .padding(.bottom, 30)
            }

            if case .failed(let message) = app.connection {
                ConnectionHelpCard(message: message)
                    .padding(.bottom, 16)
            }

            ComposerView(
                text: $app.draft,
                placeholder: placeholder,
                isGenerating: false,
                canSend: app.canSend,
                focusToken: "new-chat",
                onSend: app.send,
                onStop: app.stop
            )
            ComposerFootnote()
                .padding(.top, 8)
        }
    }

    private var placeholder: String {
        if let persona = app.activePersona { return "Nachricht an \(persona.displayName)" }
        return app.currentModel.map { "Nachricht an \($0.displayName)" } ?? "Nachricht schreiben"
    }

    @ViewBuilder
    private var modelSummary: some View {
        if let model = app.currentModel {
            HStack(spacing: 6) {
                StatusDot(color: model.isLoaded ? Theme.success : Theme.warning, size: 6)
                Text(summary(for: model))
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.textSecondary)
        } else if app.connection == .connected {
            Text(app.provider == .kapitsa
                 ? "Kapitsa meldet kein aktives Modell."
                 : app.provider == .cometAPI ? "CometAPI meldet keine Chat-Modelle." : "Lade ein Modell in LM Studio, um loszulegen.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func summary(for model: LMModel) -> String {
        var parts = [model.displayName]
        if let quantization = model.quantization { parts.append(quantization) }
        if let context = model.loadedContextLength ?? model.maxContextLength {
            parts.append("\(LMModel.formatTokens(context)) Kontext")
        }
        if !model.isLoaded { parts.append("wird beim Senden geladen") }
        if let price = model.price, let label = price.label {
            parts.append(price.input != nil ? "\(label) je 1 Mio. Tokens" : label)
        }
        return parts.joined(separator: " · ")
    }
}

private struct ConnectionHelpCard: View {
    @Environment(AppModel.self) private var app
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bolt.horizontal.circle")
                .font(.system(size: 18))
                .foregroundStyle(Theme.danger)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(app.provider.label) ist unter \(app.hostDescription) nicht erreichbar")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(startHint)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 8) {
                Button("Erneut versuchen") { Task { await app.refreshModels() } }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.elevated))
                // The other source may be the one that runs.
                let other: LLMProvider = app.provider == .lmStudio ? .kapitsa : .lmStudio
                Button("\(other.label) verwenden") { app.provider = other }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.danger.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.danger.opacity(0.25)))
    }

    private var startHint: String {
        switch app.provider {
        case .lmStudio: "Starte in LM Studio den lokalen Server (Developer → Start Server) oder passe den Endpoint in den Einstellungen an."
        case .kapitsa: "Starte Kapitsa im Terminal mit „kapitsa serve --model 9b“ oder passe den Endpoint in den Einstellungen an."
        case .cometAPI: "Prüfe die Internetverbindung und den API-Schlüssel in den Einstellungen unter „Sprachmodelle“."
        }
    }
}
