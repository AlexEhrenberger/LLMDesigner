import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibrarySession.self) private var session
    @State private var workspaceWidth: CGFloat = 0
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let session = app.conversation {
                ConversationView(session: session)
                    .frame(minWidth: MainWindow.conversationMinSize.width, minHeight: MainWindow.conversationMinSize.height)
            } else {
                workspace
                    .frame(minWidth: 760, minHeight: 520)
            }
        }
        .background(WindowGlass())
        .overlay(alignment: .top) { ActionFlashBadge() }
        .overlay { VaultActivityOverlay(text: session.vaultActivity) }
        .overlay(alignment: .top) { GitNoticeBar().animation(.smooth(duration: 0.25), value: app.git.notice) }
        .ignoresSafeArea()
        .background(WindowConfigurator())
        .tint(Theme.accent)
        .onAppear {
            MessageContextMenu.install(app: app)
            // AgentSteps' question when the person asks for more while agents work, in whichever window they asked.
            AIGatePresenter.shared.start(app)
            // The search bar opens the main window with it after the window was closed.
            QuickBarController.shared.openWindow = openWindow
        }
        .onChange(of: app.miniChatOpenRequest) { _, request in
            if request != nil { openWindow(id: MiniChatWindow.id) }
        }
        .alert("Diktat nicht möglich", isPresented: dictationErrorBinding) {
            Button("OK") {}
        } message: {
            Text(app.dictationError ?? "")
        }
        .alert("Bibliothek", isPresented: libraryMessageBinding) {
            Button("OK") {}
        } message: {
            Text(session.message ?? "")
        }
        .sheet(item: Binding(get: { app.templateUseRequest.map(TemplateUseRequest.init) }, set: { app.templateUseRequest = $0?.id })) { request in
            TemplateUseSheet(templateID: request.id)
                .environment(app)
        }
        .sheet(isPresented: Binding(get: { app.mergeViewOpen }, set: { app.mergeViewOpen = $0 })) {
            MergeView().environment(app)
        }
        .sheet(item: Binding(get: { app.compareRequest }, set: { app.compareRequest = $0 })) { request in
            CompareView(request: request, app: app)
                .environment(app)
        }
        .sheet(item: Binding(get: { app.deckSourceRequest }, set: { app.deckSourceRequest = $0 })) { request in
            DeckFromDocumentSheet(request: request)
                .environment(app)
        }
        // email.account.signIn from the terminal, a chat or an agent: only the person types the secret here.
        .sheet(item: Binding(get: { app.email.signInRequest.map(EmailSheetTarget.init) }, set: { app.email.signInRequest = $0?.id })) { target in
            EmailSignInSheet(accountID: target.id)
                .environment(app)
        }
        .alert("PDF-Export fehlgeschlagen", isPresented: exportErrorBinding) {
            Button("OK") {}
        } message: {
            Text(app.exportError ?? "")
        }
    }

    private var workspace: some View {
        HStack(spacing: 0) {
            if app.isSidebarDocked {
                SidebarView()
                    .frame(width: Theme.sidebarWidth)
                    .transition(.move(edge: .leading))
            }
            ZStack {
                switch app.sidebarMode {
                case .chats:
                    if app.citationStudioOpen {
                        CitationStudioScreen()
                            .transition(.opacity)
                    } else if app.storiesStudioOpen {
                        StoriesStudioScreen()
                            .transition(.opacity)
                    } else if app.notesStudioOpen {
                        NotesStudioScreen()
                            .transition(.opacity)
                    } else if let id = app.openProjectID, app.projects.project(id) != nil {
                        ProjectScreen(projectID: id)
                            .id(id)
                            .transition(.opacity)
                    } else if app.podcastStudioOpen {
                        PodcastStudioScreen()
                            .transition(.opacity)
                    } else if app.dataStudioOpen {
                        DataStudioScreen()
                            .transition(.opacity)
                    } else if app.researchStudioOpen {
                        ResearchStudioScreen()
                            .transition(.opacity)
                    } else if app.bakeryStudioOpen {
                        BakeryStudioScreen()
                            .transition(.opacity)
                    } else if app.learningStudioOpen {
                        LearningStudioScreen()
                            .transition(.opacity)
                    } else if app.financeStudioOpen {
                        // Another account is a fresh screen: its period, filter and selection start anew.
                        FinanceStudioScreen()
                            .id(app.financeAccounts.currentID)
                            .transition(.opacity)
                    } else if app.calendarStudioOpen {
                        // Another calendar is a fresh screen: its view, day and selection start anew.
                        CalendarStudioScreen()
                            .id(app.openCalendarID)
                            .transition(.opacity)
                    } else if app.contactsStudioOpen {
                        ContactsStudioScreen()
                            .id(app.openAddressBookID)
                            .transition(.opacity)
                    } else if app.emailStudioOpen {
                        EmailStudioScreen()
                            .transition(.opacity)
                    } else if app.gitStudioOpen {
                        GitStudioScreen()
                            .transition(.opacity)
                    } else if app.agentStepsOpen {
                        AgentStepsScreen()
                            .transition(.opacity)
                    } else if app.selectedPresentation != nil {
                        // Opens at once, like a document: no fade so the slide can be worked on right away.
                        PresenterScreen()
                            .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    } else if app.selectedDocumentID != nil {
                        WriterScreen()
                            .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    } else {
                        ChatScreen()
                            .transition(.asymmetric(
                                insertion: .opacity,
                                removal: .modifier(active: DissolveEffect(amount: 1), identity: DissolveEffect(amount: 0))
                            ))
                    }
                case .skills: SkillLibraryScreen()
                case .personas: PersonaLibraryScreen()
                }
            }
            // A screen gets the room that is left and never more: one that measured itself and kept that width
            // pushed the sidebars out of a narrower window, which then cut them off on both sides.
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            // Opening a document switches at once; only closing it fades back to the chat.
            .animation(app.selectedDocumentID == nil ? .easeInOut(duration: 0.4) : nil, value: app.selectedDocumentID == nil)
            .animation(.easeInOut(duration: 0.25), value: app.citationStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.storiesStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.notesStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.openProjectID)
            .animation(.easeInOut(duration: 0.25), value: app.podcastStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.dataStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.researchStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.bakeryStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.learningStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.financeStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.calendarStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.contactsStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.emailStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.gitStudioOpen)
            .animation(.easeInOut(duration: 0.25), value: app.agentStepsOpen)
            if showsChatPower, app.isPanelDocked {
                PowerPanel()
                    .frame(width: Theme.powerWidth)
                    .transition(.move(edge: .trailing))
            } else if showsChatOutline, app.isPanelDocked, let chat = app.selectedChat {
                OutlinePanel(chat: chat)
                    .frame(width: Theme.outlineWidth)
                    .transition(.move(edge: .trailing))
            }
        }
        // In a narrow window the chat's outline and the sidebar lie over the content (the studios lay out their own panel).
        .overlay {
            FloatingPanel(isShown: (showsChatOutline || showsChatPower) && app.panelCollapsed && app.panelOverlay, edge: .trailing,
                          width: showsChatPower ? Theme.powerWidth : Theme.outlineWidth) {
                if showsChatPower {
                    PowerPanel()
                } else if let chat = app.selectedChat {
                    OutlinePanel(chat: chat)
                }
            }
        }
        .overlay {
            FloatingPanel(isShown: app.sidebarCollapsed && app.sidebarOverlay, edge: .leading, width: Theme.sidebarWidth) {
                SidebarView()
            }
        }
        // The window's width, not the content's, decides which sidebar folds.
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { workspaceWidth = $0 }
        .onChange(of: foldingKey) { _, _ in foldSidebars() }
        // Whatever is opened from the sidebar gets the room: the sidebar over it closes.
        .onChange(of: openedKey) { _, _ in app.closeOverlays() }
    }

    private var showsChatOutline: Bool {
        app.sidebarMode == .chats && app.selectedDocumentID == nil && !app.citationStudioOpen && !app.storiesStudioOpen && !app.notesStudioOpen && app.openProjectID == nil && !app.podcastStudioOpen && !app.newStudioOpen && app.isOutlinePanelShown && app.selectedChat != nil
    }

    /// The power access stands beside the chat even when the chat has no contents yet, and beside the studios whose
    /// pages have no right-hand panel of their own: Stories, Notes, project pages, PodcastStudio, Data Studio,
    /// Rechercherista, CodeBakery, Learning Studio, FinanceStudio, the calendar, the address book and the inbox, and beside Skills and Personas. Writer and Presenter put it into their own panel.
    private var showsChatPower: Bool {
        guard app.isPanelShown, app.power.isOn else { return false }
        switch app.sidebarMode {
        case .chats: return app.selectedDocumentID == nil && !app.citationStudioOpen
        case .skills, .personas: return true
        }
    }

    /// What decides whether the sidebars fit: the width and the screen, whose content needs more or less room.
    private var foldingKey: [Double] {
        [Double(workspaceWidth), contentMinimum, app.sidebarVisible ? 1 : 0, app.power.isOn ? 1 : 0]
    }

    private var openedKey: String {
        "\(app.selectedChatID?.uuidString ?? "")|\(app.selectedDocumentID?.uuidString ?? "")|\(app.sidebarMode)|\(app.citationStudioOpen)|\(app.storiesStudioOpen)|\(app.notesStudioOpen)|\(app.openProjectID?.uuidString ?? "")|\(app.podcastStudioOpen)|\(app.selectedPodcastID?.uuidString ?? "")|\(app.dataStudioOpen)|\(app.researchStudioOpen)|\(app.bakeryStudioOpen)|\(app.selectedBakeryID?.uuidString ?? "")|\(app.learningStudioOpen)|\(app.financeStudioOpen)|\(app.calendarStudioOpen)|\(app.openCalendarID?.uuidString ?? "")|\(app.contactsStudioOpen)|\(app.openAddressBookID?.uuidString ?? "")|\(app.emailStudioOpen)|\(app.gitStudioOpen)|\(app.agentStepsOpen)"
    }

    /// The room the content needs before a sidebar may stand beside it: the studios have a sheet and a toolbar to show.
    private var contentMinimum: CGFloat {
        app.sidebarMode == .chats && (app.selectedDocumentID != nil || app.citationStudioOpen || app.storiesStudioOpen || app.notesStudioOpen || app.openProjectID != nil || app.podcastStudioOpen || app.newStudioOpen) ? (app.storiesStudioOpen ? 980 : 880) : 620
    }

    /// The sidebar folds away when the content would get too narrow beside it; the panel on the right before it.
    private func foldSidebars() {
        guard workspaceWidth > 0 else { return }
        let sidebar = workspaceWidth - Theme.sidebarWidth < contentMinimum
        let besideSidebar = app.sidebarVisible && !sidebar ? Theme.sidebarWidth : 0
        let panel = workspaceWidth - besideSidebar - app.rightPanelWidth < contentMinimum
        if app.sidebarCollapsed != sidebar {
            app.sidebarCollapsed = sidebar
            app.sidebarOverlay = false
        }
        if app.panelCollapsed != panel {
            app.panelCollapsed = panel
            app.panelOverlay = false
        }
    }

    private var dictationErrorBinding: Binding<Bool> {
        Binding(get: { app.dictationError != nil }, set: { if !$0 { app.dictationError = nil } })
    }

    private var libraryMessageBinding: Binding<Bool> {
        Binding(get: { session.message != nil }, set: { if !$0 { session.message = nil } })
    }

    private var exportErrorBinding: Binding<Bool> {
        Binding(get: { app.exportError != nil }, set: { if !$0 { app.exportError = nil } })
    }
}

/// The chat fading out, going soft and sinking back a little when Writer Studio opens.
private struct DissolveEffect: ViewModifier {
    let amount: CGFloat

    func body(content: Content) -> some View {
        content
            .opacity(1 - amount)
            .blur(radius: 14 * amount)
            .scaleEffect(1 - 0.04 * amount)
    }
}

/// Over the whole window while a Tresor is made, backed up or renamed: the library is closed meanwhile.
private struct VaultActivityOverlay: View {
    let text: String?

    var body: some View {
        if let text {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                VStack(spacing: 12) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(Theme.accent)
                    Text(text)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    ProgressView().controlSize(.small)
                }
                .padding(28)
            }
            .transition(.opacity)
        }
    }
}
