import AppKit
import SwiftUI

enum VoiceChatWindow {
    static let id = "voice-chat"
    static let minSize = CGSize(width: 320, height: 440)
    static weak var window: NSWindow?
}

/// The voice chat: a small black window like a terminal, with the avatar on top, what was said below it and a line
/// to type in. Speaking works as in conversation mode (the turn ends after a pause); typing works any time, and the
/// answer is spoken either way. The pin keeps the window in front of all others.
struct VoiceChatView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let chat = app.voiceChat
        VStack(spacing: 0) {
            VoiceChatTopBar()
            VoiceChatStage()
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
            VoiceChatLines()
            if let runID = chat.questionRun { VoiceChatQuestion(runID: runID) }
            VoiceChatPrompt()
        }
        .frame(minWidth: VoiceChatWindow.minSize.width, minHeight: VoiceChatWindow.minSize.height)
        .background(AgentTerminalView.background)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .background(VoiceChatWindowConfigurator(pinned: chat.pinned))
        .tint(Theme.accent)
        .onAppear { app.openVoiceChat() }
        .onDisappear { app.closeVoiceChat() }
    }
}

/// A button that opens the voice chat, for the start page and the power access.
struct VoiceChatButton: View {
    @Environment(\.openWindow) private var openWindow
    /// The capsule with the word, or only the symbol.
    var labeled = true

    var body: some View {
        Button {
            openWindow(id: VoiceChatWindow.id)
            VoiceChatWindow.window?.makeKeyAndOrderFront(nil)
        } label: {
            if labeled {
                Label("Voice", systemImage: "waveform")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.accent.opacity(0.13)))
                    .contentShape(Capsule())
            } else {
                Image(systemName: "waveform")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: Theme.titleBarControlSize, height: Theme.titleBarControlSize)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Voice-Chat mit den KI-Agenten: sprechen oder tippen, der Avatar antwortet mit der eingestellten Stimme")
    }
}

// MARK: Top bar

private struct VoiceChatTopBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var chat = app.voiceChat
        HStack(spacing: 6) {
            // Room for the window's buttons.
            Color.clear.frame(width: 62, height: 1)
            Text("voice")
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(AgentTerminalView.color(.step))
            Text("– \(chat.personality.name)")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(AgentTerminalView.dim)
                .lineLimit(1)
            Spacer(minLength: 4)
            personalityMenu
            bar(chat.pinned ? "pin.fill" : "pin", chat.pinned ? "Nicht mehr über allen Fenstern halten" : "Über allen Fenstern halten", on: chat.pinned) {
                chat.pinned.toggle()
            }
            bar(chat.isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill",
                chat.isSilent ? "Stimme einschalten: der Agent spricht wieder" : "Agent stumm schalten: er schreibt nur noch, das Mikrofon bleibt an",
                on: !chat.isSilent) {
                app.toggleVoiceChatSilence()
            }
            let muted = chat.session?.isMuted ?? false
            bar(muted ? "mic.slash.fill" : "mic.fill", muted ? "Mikrofon einschalten" : "Mikrofon ausschalten", on: !muted) {
                chat.session?.toggleMute()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(WindowDragArea())
    }

    private var personalityMenu: some View {
        @Bindable var chat = app.voiceChat
        return Menu {
            Picker("Persönlichkeit", selection: $chat.personalityID) {
                ForEach(VoicePersonality.presets) { preset in
                    Text("\(preset.name) – \(preset.traitLabel)").tag(preset.id)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Text(chat.personality.summary)
        } label: {
            Image(systemName: "theatermasks.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(AgentTerminalView.text.opacity(0.8))
                .frame(width: 24, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Persönlichkeit des Avatars: \(chat.personality.name) (\(chat.personality.traitLabel))")
    }

    private func bar(_ symbol: String, _ help: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(on ? AgentTerminalView.color(.step) : AgentTerminalView.dim)
                .frame(width: 24, height: 22)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(on ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(help)
    }
}

// MARK: Avatar

private struct VoiceChatStage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let chat = app.voiceChat
        let gender = app.voiceChatGender
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let date = context.date
            let frame = Int(date.timeIntervalSinceReferenceDate / 0.08)
            let session = chat.session
            VStack(spacing: 6) {
                VoiceAvatar(base: base(session), emotion: chat.emotion(at: date), activity: chat.activity(at: date),
                            level: session.map { $0.voice.levels.level(at: date) } ?? 0, gender: gender,
                            personality: chat.personality, bowing: chat.isBowing(at: date), frame: frame)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .contentShape(Rectangle())
                    .onTapGesture { session?.primaryAction() }
                    .help("Klick: jetzt senden, die Antwort unterbrechen oder das Mikrofon einschalten")
                if session?.phase == .speaking {
                    Button {
                        session?.skip()
                    } label: {
                        Label("Überspringen", systemImage: "forward.end.fill")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(AgentTerminalView.color(.step))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .keyboardShortcut(.escape, modifiers: [])
                    .help("Nicht weiter zuhören: die Stimme bricht ab, das Mikrofon geht sofort an (esc)")
                }
                Text(status(session, date: date))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(AgentTerminalView.dim)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 14)
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 10)
    }

    private func base(_ session: ConversationSession?) -> VoiceAvatar.Base {
        guard let session else { return .idle }
        if app.voiceChat.isPlanning { return session.phase == .speaking ? .speaking : .thinking }
        switch session.phase {
        case .speaking: return .speaking
        case .waiting: return .thinking
        case .listening: return .listening
        case .paused: return .muted
        case .starting, .failed: return .idle
        }
    }

    private func status(_ session: ConversationSession?, date: Date) -> String {
        let chat = app.voiceChat
        if let notice = session?.notice { return notice }
        var parts: [String] = []
        switch session?.phase {
        case .starting(let progress)?:
            parts.append(progress.map { "Spracherkennung wird geladen … \(Int($0 * 100)) %" } ?? "Mikrofon startet …")
        case .listening?: parts.append("hört zu …")
        case .paused?: parts.append("Mikrofon aus – tippen geht immer")
        case .waiting?: parts.append(chat.isPlanning ? "plant …" : "denkt nach …")
        case .speaking?: parts.append("spricht")
        case .failed(let message)?: parts.append(message)
        case nil: break
        }
        if chat.isSilent { parts.append("stumm") }
        if let activity = chat.activity(at: date) { parts.append(activity.label) }
        if let emotion = chat.emotion(at: date) { parts.append(emotion.label) }
        return parts.joined(separator: " · ")
    }
}

// MARK: Lines

private struct VoiceChatLines: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let chat = app.voiceChat
        let transcript = chat.session.flatMap { $0.phase == .listening ? $0.transcript : nil } ?? ""
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if chat.lines.isEmpty {
                        Text("Sprich oder tippe, was die Agenten tun sollen – z. B. „Schreib mir einen kurzen Text über Bienen“.")
                            .foregroundStyle(AgentTerminalView.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(chat.lines) { line in
                        VoiceChatLine(line: line, name: chat.personality.name)
                    }
                    if !transcript.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("du ❯").foregroundStyle(AgentTerminalView.dim)
                            Text(transcript + " ▍")
                                .foregroundStyle(AgentTerminalView.text.opacity(0.6))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .font(.system(size: 11.5, design: .monospaced))
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.lines.count) { _, _ in withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: transcript) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct VoiceChatLine: View {
    @Environment(AppModel.self) private var app
    let line: VoiceChat.Line
    let name: String
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(prompt)
                .foregroundStyle(promptColor)
                .fixedSize()
            Text(line.text)
                .foregroundStyle(textColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if line.target != nil, hovering {
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(AgentTerminalView.dim)
            }
        }
        .padding(.leading, line.kind == .action ? 14 : 0)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            guard let target = line.target else { return }
            app.openAgentSteps(target)
            MainWindow.window?.makeKeyAndOrderFront(nil)
        }
        .help(line.target != nil ? "In AgentSteps zeigen" : "")
    }

    private var prompt: String {
        switch line.kind {
        case .person: "du ❯"
        case .avatar: "\(name.lowercased().split(separator: " ").first.map(String.init) ?? "ki") ❯"
        case .action: "└"
        case .error: "✗"
        }
    }

    private var promptColor: Color {
        switch line.kind {
        case .person: AgentTerminalView.dim
        case .avatar: AgentTerminalView.color(.step)
        case .action: AgentTerminalView.color(.tool).opacity(0.7)
        case .error: AgentTerminalView.color(.error)
        }
    }

    private var textColor: Color {
        switch line.kind {
        case .person: AgentTerminalView.text
        case .avatar: AgentTerminalView.color(.model)
        case .action: AgentTerminalView.dim
        case .error: AgentTerminalView.color(.error)
        }
    }
}

/// A run started here waits for an approval. Only these buttons answer it: a spoken "ja" could be misheard.
private struct VoiceChatQuestion: View {
    @Environment(AppModel.self) private var app
    let runID: UUID

    var body: some View {
        if let run = app.agents.run(runID), let question = run.question {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(run.agentLabel ?? "Agent") fragt: \(question.summary)\(question.target.map { " – \($0)" } ?? "")")
                    .foregroundStyle(AgentTerminalView.color(.question))
                    .fixedSize(horizontal: false, vertical: true)
                if let text = question.fullText {
                    ScrollView {
                        Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)
                }
                Text(question.reason)
                    .foregroundStyle(AgentTerminalView.dim)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Einmal erlauben") { app.agents.answer(runID, allow: true) }
                    Button("Ablehnen") { app.agents.answer(runID, allow: false) }
                    Spacer()
                    Button("In AgentSteps") { app.openAgentSteps(.run(runID)) }
                        .buttonStyle(.link)
                }
                .controlSize(.small)
            }
            .font(.system(size: 11, design: .monospaced))
            .padding(10)
            .background(AgentTerminalView.color(.question).opacity(0.08))
            .overlay(alignment: .top) { Rectangle().fill(AgentTerminalView.color(.question).opacity(0.35)).frame(height: 1) }
        }
    }
}

// MARK: Prompt

private struct VoiceChatPrompt: View {
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var chat = app.voiceChat
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("❯")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(AgentTerminalView.color(.step))
            TextField("Tippen oder einfach sprechen …", text: $chat.input, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(AgentTerminalView.text)
                .lineLimit(1...4)
                .focused($focused)
                .onSubmit { app.submitVoiceChat() }
            if !chat.lines.isEmpty {
                Button {
                    chat.clear()
                } label: {
                    Image(systemName: "eraser").font(.system(size: 10.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AgentTerminalView.dim)
                .help("Verlauf leeren; die Agenten arbeiten weiter")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.04))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: chat.focusToken) { _, _ in focused = true }
    }
}

// MARK: Window

/// Black, without a visible title bar, in front of all windows while pinned (also those of other apps).
private struct VoiceChatWindowConfigurator: NSViewRepresentable {
    let pinned: Bool

    func makeNSView(context: Context) -> ConfiguringView { ConfiguringView() }

    func updateNSView(_ view: ConfiguringView, context: Context) {
        view.pinned = pinned
    }

    final class ConfiguringView: NSView {
        var pinned = true {
            didSet { applyLevel() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
            window.backgroundColor = NSColor(hex: 0x0B0B0E)
            window.isMovableByWindowBackground = true
            window.collectionBehavior.insert(.fullScreenAuxiliary)
            VoiceChatWindow.window = window
            applyLevel()
        }

        private func applyLevel() {
            window?.level = pinned ? .floating : .normal
            if pinned { window?.collectionBehavior.insert(.canJoinAllSpaces) } else { window?.collectionBehavior.remove(.canJoinAllSpaces) }
        }
    }
}
