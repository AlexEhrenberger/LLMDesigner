import SwiftUI
import Observation
import UniformTypeIdentifiers

enum ConnectionState: Equatable {
    case connecting
    case connected
    case failed(String)
}

enum SidePanelTab: Hashable {
    case contents, bookmarks
    /// Writer Studio only: Citation Studio's sources and quotes, ready to insert.
    case sources
    /// Writer Studio only: the comments on the document.
    case comments
    /// Writer and Presenter Studio: the notes that belong to the open document (the power access has all notes).
    case notes
}

/// What the sidebar lists, and with it what the main area shows: chats, the skill library or the personas.
enum SidebarMode: Hashable {
    case chats, skills, personas
}

/// Request to scroll the message list to a place; the token makes repeated jumps to the same place count.
struct ScrollRequest: Equatable {
    let target: OutlineTarget
    let token = UUID()
}

/// The text of an answer while it is being written. It changes many times a second, so it lives apart from `chats`:
/// only the answer's own view follows it, not everything that shows the chats (sidebar, menus, settings), which
/// otherwise kept the main thread so busy that the answer fell minutes behind the model. The chat gets the text at the
/// end of each round.
@MainActor
@Observable
final class LiveAnswer {
    var content = ""
    var reasoning = ""
}

struct ChatGroup: Identifiable {
    let id: String
    let entries: [SidebarEntry]
}

/// A line in the chat list: a chat or a Writer Studio document.
enum SidebarEntry: Identifiable {
    case chat(Chat)
    case document(WriterDocument)
    case podcast(Podcast)
    case note(Note)
    case research(Research)
    case bakery(CodeBakery)

    var id: UUID {
        switch self {
        case .chat(let chat): chat.id
        case .document(let document): document.id
        case .podcast(let podcast): podcast.id
        case .note(let note): note.id
        case .research(let research): research.id
        case .bakery(let bakery): bakery.id
        }
    }

    var updatedAt: Date {
        switch self {
        case .chat(let chat): chat.updatedAt
        case .document(let document): document.updatedAt
        case .podcast(let podcast): podcast.updatedAt
        case .note(let note): note.updatedAt
        case .research(let research): research.updatedAt
        case .bakery(let bakery): bakery.updatedAt
        }
    }

    var folderID: Folder.ID? {
        switch self {
        case .chat(let chat): chat.folderID
        case .document(let document): document.folderID
        case .podcast(let podcast): podcast.folderID
        case .note(let note): note.folderID
        case .research(let research): research.folderID
        case .bakery(let bakery): bakery.folderID
        }
    }
}

/// A folder with the chats or skills in it, as the sidebar lists it.
struct FolderSection<Item>: Identifiable {
    let folder: Folder
    let items: [Item]
    /// Subfolders with their items (chat folders only).
    var children: [FolderSection<Item>] = []
    var id: Folder.ID { folder.id }
    /// Everything in it, subfolders included.
    var totalCount: Int { items.count + children.reduce(0) { $0 + $1.items.count } }
}

@MainActor
@Observable
final class AppModel {
    private enum Keys {
        static let provider = "provider"
        static let appearance = "appearance"
        static let systemPrompt = "systemPrompt"
        static let temperature = "temperature"
        static let useCustomTemperature = "useCustomTemperature"
        static let sidebarVisible = "sidebarVisible"
        static let pdfPaperSize = "pdfPaperSize"
        static let pdfSpeakerLineEnabled = "pdfSpeakerLineEnabled"
        static let pdfSpeakerTemplate = "pdfSpeakerTemplate"
        static let pdfOpenAfterExport = "pdfOpenAfterExport"
        static let outlinePanelVisible = "outlinePanelVisible"
        static let suggestFollowUps = "suggestFollowUps"
        static let dictationMode = "dictationMode"
        static let speechEngine = "speechEngine"
        static let qwenVoice = "qwenVoice"
        static let speechRate = "speechRate"
        static let webReaderFallback = "webReaderFallback"
        static let conversationFloats = "conversationFloats"
        static let thinkingDefault = "thinkingDefault"
        static let defaultChatTools = "defaultChatTools"
        static let defaultAnswerStyle = "defaultAnswerStyle"
        static let conversationPause = "conversationPause"
        static let memoryDefault = "memoryDefault"
        static let contextDefault = "contextDefault"
        static let writerLightPaper = "writerLightPaper"
        static let writerPageTemplates = "writerPageTemplates"
        static let writerReadsAnswers = "writerReadsAnswers"
        static let presenterNotesVisible = "presenterNotesVisible"
        static let projectsSectionCollapsed = "projectsSectionCollapsed"

        /// Each source keeps its own address, token and chosen model; LM Studio's keys are the ones from before Kapitsa.
        static func endpoint(of provider: LLMProvider) -> String {
            provider == .lmStudio ? "endpoint" : "\(provider.rawValue)Endpoint"
        }
        static func apiKey(of provider: LLMProvider) -> String {
            provider == .lmStudio ? "apiKey" : "\(provider.rawValue)ApiKey"
        }
        static func preferredModel(of provider: LLMProvider) -> String {
            provider == .lmStudio ? "preferredModel" : "\(provider.rawValue)PreferredModel"
        }
    }

    static let defaultSpeakerTemplate = "{Modell} sagt:"
    static let defaultConversationPause = 1.2

    // MARK: Settings

    /// The settings live in the open library (`Einstellungen.plist`), not in the system preferences.
    @ObservationIgnored let settings: LibrarySettings = AppLibrary.current.settings

    /// Chats a chat's action is waiting on; they can't be asked again (see `ActionContext.checkNoRecursion`).
    @ObservationIgnored var chatsBeingAskedByActions: Set<Chat.ID> = []

    /// Set in tests; the app uses the hub's registry.
    @ObservationIgnored var actionRegistryOverride: ActionRegistry?

    /// Something other than the person just changed the open document.
    var actionFlash: ActionFlash?

    /// Decides tool calls that need the person's consent. A property so tests can answer without a dialog.
    @ObservationIgnored var toolConsent: @MainActor (ToolConsentRequest) async -> Bool = AppModel.askForToolConsent

    /// Light, dark or like the system.
    var appearance: AppAppearance {
        didSet {
            settings.set(appearance.rawValue, forKey: Keys.appearance)
            appearance.apply()
        }
    }

    /// Where the models run. Switching loads that source's address, token and chosen model.
    var provider: LLMProvider {
        didSet {
            guard provider != oldValue else { return }
            settings.set(provider.rawValue, forKey: Keys.provider)
            models = []
            explicitModelChoice = false
            endpoint = settings.string(forKey: Keys.endpoint(of: provider)) ?? provider.defaultEndpoint
            apiKey = Self.storedKey(of: provider, in: settings)
            preferredModelId = settings.string(forKey: Keys.preferredModel(of: provider)) ?? provider.defaultModel
            setConnection(.connecting)
            scheduleRefresh()
        }
    }
    var endpoint: String {
        didSet {
            settings.set(endpoint, forKey: Keys.endpoint(of: provider))
            scheduleRefresh()
        }
    }
    var apiKey: String {
        didSet {
            guard apiKey != oldValue else { return }
            if provider.keepsTokenInFile {
                do {
                    try CometAPIToken.write(apiKey, in: AppLibrary.current.url)
                } catch {
                    // Never the key itself, only that it couldn't be kept.
                    setConnection(.failed("Der Schlüssel konnte nicht in \(CometAPIToken.fileName) gespeichert werden: \(error.localizedDescription)"))
                }
            } else {
                settings.set(apiKey, forKey: Keys.apiKey(of: provider))
            }
            scheduleRefresh()
        }
    }

    /// A source's key: CometAPI's from its own file out of Git, the local ones' from the settings.
    static func storedKey(of provider: LLMProvider, in settings: LibrarySettings) -> String {
        provider.keepsTokenInFile ? CometAPIToken.read(in: AppLibrary.current.url) : settings.string(forKey: Keys.apiKey(of: provider)) ?? ""
    }
    var systemPrompt: String {
        didSet { settings.set(systemPrompt, forKey: Keys.systemPrompt) }
    }
    var temperature: Double {
        didSet { settings.set(temperature, forKey: Keys.temperature) }
    }
    var useCustomTemperature: Bool {
        didSet { settings.set(useCustomTemperature, forKey: Keys.useCustomTemperature) }
    }
    var sidebarVisible: Bool {
        didSet { settings.set(sidebarVisible, forKey: Keys.sidebarVisible) }
    }

    // MARK: Narrow windows

    /// The window is too narrow for the sidebar (or the right-hand panel) beside the content: it is folded away and
    /// opens over the content instead (`RootView` sets this from the window's width). The preferences stay as they are.
    var sidebarCollapsed = false
    var panelCollapsed = false
    /// The folded sidebar (or panel) lies open over the content.
    var sidebarOverlay = false
    var panelOverlay = false

    /// The sidebar stands beside the content.
    var isSidebarDocked: Bool { sidebarVisible && !sidebarCollapsed }
    /// The sidebar is to be seen, beside the content or over it.
    var isSidebarShown: Bool { sidebarCollapsed ? sidebarOverlay : sidebarVisible }
    var isPanelDocked: Bool { outlinePanelVisible && !panelCollapsed }
    var isPanelShown: Bool { panelCollapsed ? panelOverlay : outlinePanelVisible }

    /// Closes what lies over the content.
    func closeOverlays() {
        guard sidebarOverlay || panelOverlay else { return }
        withAnimation(.smooth(duration: 0.24)) {
            sidebarOverlay = false
            panelOverlay = false
        }
    }

    /// Shows the right-hand panel because something new is in it (a bookmark); a folded panel stays closed, so it doesn't
    /// cover the text being written.
    func revealSidePanel() {
        guard !panelCollapsed, !outlinePanelVisible else { return }
        withAnimation(.smooth(duration: 0.28)) { outlinePanelVisible = true }
    }

    // MARK: PDF export settings

    var pdfPaperSize: PaperSize {
        didSet { settings.set(pdfPaperSize.rawValue, forKey: Keys.pdfPaperSize) }
    }
    /// Starts an exported answer with a line such as "Gemma sagt:".
    var pdfSpeakerLineEnabled: Bool {
        didSet { settings.set(pdfSpeakerLineEnabled, forKey: Keys.pdfSpeakerLineEnabled) }
    }
    var pdfSpeakerTemplate: String {
        didSet { settings.set(pdfSpeakerTemplate, forKey: Keys.pdfSpeakerTemplate) }
    }
    var pdfOpenAfterExport: Bool {
        didSet { settings.set(pdfOpenAfterExport, forKey: Keys.pdfOpenAfterExport) }
    }

    /// Suggest follow-up questions under each new answer.
    var suggestFollowUps: Bool {
        didSet { settings.set(suggestFollowUps, forKey: Keys.suggestFollowUps) }
    }
    @ObservationIgnored private var followUpTasks: [Chat.ID: Task<Void, Never>] = [:]

    // MARK: Web search

    /// Pages without readable text (JavaScript apps) or with bot protection are read through Jina Reader.
    var webReaderFallback: Bool {
        didSet { settings.set(webReaderFallback, forKey: Keys.webReaderFallback) }
    }
    /// Tools and answer style of a chat that doesn't exist yet; they begin as the settings say.
    private var newChatTools: ChatToolSettings
    private var newChatAnswerStyle: ChatAnswerStyle
    /// What new chats start with (settings, "Neue Chats").
    var defaultChatTools: ChatToolSettings {
        didSet {
            settings.setCodable(defaultChatTools, forKey: Keys.defaultChatTools)
            if newChatTools == oldValue { newChatTools = defaultChatTools }
        }
    }
    var defaultAnswerStyle: ChatAnswerStyle {
        didSet {
            settings.setCodable(defaultAnswerStyle, forKey: Keys.defaultAnswerStyle)
            if newChatAnswerStyle == oldValue { newChatAnswerStyle = defaultAnswerStyle }
        }
    }
    /// Background colour of a chat that doesn't exist yet.
    private var newChatColor: FolderColor?
    /// What the chat that is being started is linked with.
    var newChatLinks: [ChatLink] = []
    /// The Grounding chosen in each composer, for the next question only.
    var draftGroundings: [UUID: GroundingLevel] = [:]
    /// Where a grounding looks things up; nil: Wikipedia and the web.
    @ObservationIgnored var groundingLookup: GroundingLookup?
    /// Thinking button in the composer of a chat that doesn't exist yet; starts with the last choice.
    private var newChatThinking: Bool

    // MARK: Memory & context (see AppModel+Context.swift)

    /// Memory and context length of the chat that is being started; both start with the last choice.
    var newChatMemory: MemoryLevel {
        didSet { settings.set(newChatMemory.rawValue, forKey: Keys.memoryDefault) }
    }
    var newChatContextLength: Int {
        didSet { settings.set(newChatContextLength, forKey: Keys.contextDefault) }
    }
    /// A model that is being reloaded with another context length before a chat can go on.
    var contextReload: ContextReload?

    // MARK: Images

    /// Pictures in the composer, per chat like the drafts.
    private var draftImageLists: [UUID: [ImageAttachment]] = [:]
    /// Pictures for the composer that are still being read and scaled, per chat.
    private var draftImports: [UUID: Int] = [:]

    // MARK: Documents

    /// Documents in the composer, per chat like the pictures (`AppModel+Documents`).
    var draftDocumentLists: [UUID: [DocumentAttachment]] = [:]
    /// Documents that are still being read, with what is happening, per chat.
    var documentImports: [UUID: [DocumentImport]] = [:]
    /// Documents whose figures a model is describing right now.
    var describingDocumentIDs: Set<DocumentAttachment.ID> = []

    // MARK: Editing

    /// Question that is being edited in place; sending it branches the chat.
    private(set) var editingMessageID: ChatMessage.ID?

    // MARK: Speech (dictation and reading aloud, see AppModel+Speech.swift)

    var dictationMode: DictationMode {
        didSet { settings.set(dictationMode.rawValue, forKey: Keys.dictationMode) }
    }
    var speechEngine: SpeechEngine {
        didSet { settings.set(speechEngine.rawValue, forKey: Keys.speechEngine) }
    }
    var qwenVoice: String {
        didSet { settings.set(qwenVoice, forKey: Keys.qwenVoice) }
    }
    /// macOS speech rate 0.3…0.7 (0.5 = normal); also the tempo of Qwen playback.
    var speechRate: Double {
        didSet { settings.set(speechRate, forKey: Keys.speechRate) }
    }
    var dictationStatus: DictationStatus = .idle
    var dictationLevel: Float = 0
    /// Words the recogniser is still unsure about, shown in grey in the composer.
    var dictationPreview = ""
    var dictationError: String?
    var speakingMessageID: ChatMessage.ID?
    var speechState: SpeechReader.State = .stopped
    /// Short hint under the composer, e.g. when Qwen TTS is not reachable.
    var notice: String?
    @ObservationIgnored var dictationEngine: AnyObject?
    @ObservationIgnored let speechReader = SpeechReader()
    @ObservationIgnored var noticeTask: Task<Void, Never>?

    // MARK: Conversation mode (see AppModel+Conversation.swift)

    /// The running conversation; it has a window of its own (`ConversationWindow`).
    var conversation: ConversationSession?
    /// The conversation's window stays above all others, like the mini chat's.
    var conversationFloats: Bool {
        didSet { settings.set(conversationFloats, forKey: Keys.conversationFloats) }
    }
    /// Seconds of silence after which a spoken turn counts as finished.
    var conversationPause: Double {
        didSet { settings.set(conversationPause, forKey: Keys.conversationPause) }
    }

    // MARK: Outline (table of contents)

    /// User preference; the panel only appears for chats that are long enough or already have an outline.
    var outlinePanelVisible: Bool {
        didSet { settings.set(outlinePanelVisible, forKey: Keys.outlinePanelVisible) }
    }
    private(set) var outlineGeneratingIDs: Set<Chat.ID> = []
    private(set) var outlineErrors: [Chat.ID: String] = [:]
    private(set) var scrollRequest: ScrollRequest?
    private(set) var highlightedTarget: OutlineTarget?
    var sidePanelTab: SidePanelTab = .contents
    /// Bookmark that was just created; the panel shows it highlighted for a moment.
    private(set) var recentBookmarkID: Bookmark.ID?
    @ObservationIgnored private var outlineTasks: [Chat.ID: Task<Void, Never>] = [:]

    // MARK: Folders & skills (see AppModel+Library.swift)

    var sidebarMode: SidebarMode = .chats
    var chatFolders: [Folder] = []
    /// Stacks for what lies outside the folders (see AppModel+Stacks.swift).
    var sidebarArrangement: SidebarArrangement = .date
    var stackMode: StackMode = .types
    var sidebarStacks = SidebarStackFile()
    /// The model is sorting the topic stacks.
    var isTidyingStacks = false
    var stackTidyError: String?
    @ObservationIgnored var stackIdleTask: Task<Void, Never>?
    var skills: [Skill] = []
    var skillFolders: [Folder] = []
    var selectedSkillID: Skill.ID?
    var skillSearchText = ""
    /// Skills in the composer of a chat that doesn't exist yet.
    var newChatSkillIDs: [Skill.ID] = []
    /// Folder the chat that is being started goes into ("Neuer Chat in diesem Ordner").
    var newChatFolderID: Folder.ID?
    /// Folder, chat or skill whose name is being edited in the sidebar.
    var renamingID: UUID?
    /// The skill library popover in the composer.
    var isSkillPickerShown = false
    /// Skill that was just created; its editor puts the cursor into the name.
    var newSkillID: Skill.ID?
    @ObservationIgnored let library = LibraryStore()
    @ObservationIgnored var skillSaveTask: Task<Void, Never>?

    // MARK: Personas (see AppModel+Personas.swift)

    var personas: [Persona] = []
    var selectedPersonaID: Persona.ID?
    var personaSearchText = ""
    /// Persona of the chat that is being started; it can't be changed once the chat has begun.
    var newChatPersonaID: Persona.ID?
    /// The persona list in the composer.
    var isPersonaPickerShown = false
    /// Persona that was just created; its editor puts the cursor into the name.
    var newPersonaID: Persona.ID?
    /// Files per persona that are still being read.
    var importingPersonaFiles: [Persona.ID: Int] = [:]
    @ObservationIgnored var personaSaveTasks: [Persona.ID: Task<Void, Never>] = [:]

    // MARK: Memory (see AppModel+Thalamus.swift)

    /// The memory's database of each persona.
    var thalamus: [Persona.ID: ThalamusLibrary] = [:]
    /// The consolidation that is running, and the result of the last one per persona.
    var thalamusConsolidation: ThalamusConsolidationState?
    var thalamusNotes: [Persona.ID: String] = [:]
    @ObservationIgnored var thalamusQueue: [(Persona.ID, Chat.ID)] = []
    @ObservationIgnored var thalamusWorker: Task<Void, Never>?
    @ObservationIgnored var thalamusQuietTasks: [Chat.ID: Task<Void, Never>] = [:]

    /// Where each message and the visible part of the message list sit in the window (SwiftUI global
    /// coordinates). The right-click menu (`MessageContextMenu`) uses this to find the clicked message.
    @ObservationIgnored private var messageFrames: [ChatMessage.ID: CGRect] = [:]
    @ObservationIgnored private var messageViewport: CGRect = .zero

    /// Message or chat IDs whose PDF is currently being typeset.
    var exportingIDs: Set<UUID> = []
    /// Flow charts being put into a document (see `adoptFlowchart`), by document and chart.
    var adoptingFlowcharts: Set<String> = []
    /// Flow charts that went into the document or presentation in this session, to show "übernommen".
    var adoptedFlowcharts: Set<String> = []
    var exportError: String?

    // MARK: Models

    private(set) var models: [LMModel] = []
    private(set) var connection: ConnectionState = .connecting
    private(set) var preferredModelId: String? {
        didSet { settings.set(preferredModelId, forKey: Keys.preferredModel(of: provider)) }
    }

    // MARK: Chats

    private(set) var chats: [Chat] = []
    var selectedChatID: Chat.ID? {
        // A chat chosen (or begun on the start page) leaves the start page.
        didSet { if selectedChatID != nil { homeOpen = false } }
    }
    /// The start page ("Home") is shown instead of the empty chat page: after an application's cross and at launch.
    /// "Neuer Chat" shows the empty chat page (see AppModel+Home.swift).
    var homeOpen = true
    /// What was open lately, newest first; the start page lists it (see AppModel+Home.swift).
    var recentItems = RecentItems()
    /// The agents' terminal on the start page is open; kept in the library's settings.
    var homeAgentsOpen = true {
        didSet { if homeAgentsOpen != oldValue { settings.set(homeAgentsOpen, forKey: Self.homeAgentsOpenKey) } }
    }
    static let homeAgentsOpenKey = "startseiteAgentenOffen"
    /// What the main area showed at the last look, so only a change is noted.
    @ObservationIgnored var lastHomeItem: RecentItem.Key?
    var searchText = ""
    private(set) var streamingMessageIDs: [Chat.ID: ChatMessage.ID] = [:]
    /// The text of the answers being written (see `LiveAnswer`); set and removed together with `streamingMessageIDs`.
    @ObservationIgnored private var liveAnswers: [ChatMessage.ID: LiveAnswer] = [:]
    private var drafts: [UUID: String] = [:]

    @ObservationIgnored let newChatDraftKey = UUID()
    @ObservationIgnored private var explicitModelChoice = false
    @ObservationIgnored private var generationTasks: [Chat.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var refreshDebounce: Task<Void, Never>?
    @ObservationIgnored private let store = ChatStore()

    // MARK: Mini chat (see AppModel+MiniChat.swift)

    /// The narrow window with a chat of its own, beside the main window.
    let miniChat = MiniChat()
    /// The glowing search bar in front of all apps (see `QuickBar`).
    let quickBar = QuickBar()
    /// The black window where the person talks with the agents (see `VoiceChat`).
    let voiceChat = VoiceChat()

    // MARK: Writer Studio (see AppModel+Writer.swift)

    var documents: [WriterDocument] = []
    /// The document open in Writer Studio; while it is set, the main area shows Writer Studio instead of the chat.
    var selectedDocumentID: WriterDocument.ID?
    /// Citation Studio is shown in the main area.
    var citationStudioOpen = false
    /// A source Citation Studio should show when it opens.
    var citationStudioRequest: UUID?
    /// What an action wants Citation Studio to show; the open screen takes it over (see `CitationStudioModel.apply`).
    var citationStudioCommand: CitationStudioCommand?
    /// An action opens or closes the background picker of the open presentation.
    var presenterBackgroundPickerOpen = false
    /// Stories Studio is shown in the main area.
    var storiesStudioOpen = false
    /// What an action wants Stories Studio to show; the open screen takes it over.
    var storiesStudioCommand: StoriesStudioCommand?
    /// The Notes studio is shown in the main area.
    var notesStudioOpen = false
    /// What an action or another studio wants the Notes studio to show; the open screen takes it over.
    var notesStudioCommand: NotesStudioCommand?
    /// Data Studio takes the main area (see AppModel+Data.swift).
    var dataStudioOpen = false
    var dataStudioCommand: DataStudioCommand?
    /// The document that was open before a studio took the main area (Data Studio makes templates from it).
    var lastClosedDocumentID: UUID?
    /// A template whose "erstellen" sheet is open (roles → data blocks).
    var templateUseRequest: UUID?
    /// Rechercherista takes the main area (see AppModel+Research.swift).
    var researchStudioOpen = false
    var researchStudioCommand: ResearchStudioCommand?
    /// CodeBakery takes the main area (see AppModel+Bakery.swift).
    var bakeryStudioOpen = false
    /// Learning Studio takes the main area (see AppModel+Learning.swift).
    var learningStudioOpen = false
    var learningStudioCommand: LearningStudioCommand?
    /// FinanceStudio takes the main area (see AppModel+Finance.swift).
    var financeStudioOpen = false
    var financeStudioCommand: FinanceStudioCommand?
    /// The calendar takes the main area, showing `openCalendarID` (see AppModel+Calendar.swift).
    var calendarStudioOpen = false
    var calendarStudioCommand: CalendarStudioCommand?
    /// The calendar shown last; new events and actions without a calendar go there. Kept in the library's settings.
    var openCalendarID: UUID? {
        didSet { settings.set(openCalendarID?.uuidString, forKey: CalendarSettings.openKey) }
    }
    /// The address book takes the main area, showing `openAddressBookID` (see AppModel+Contacts.swift).
    var contactsStudioOpen = false
    var contactsStudioCommand: ContactsStudioCommand?
    var openAddressBookID: UUID? {
        didSet { settings.set(openAddressBookID?.uuidString, forKey: ContactsSettings.openKey) }
    }
    /// The inbox takes the main area; what it shows, and a mail being written, is in `emailStudio` (see
    /// AppModel+Email.swift).
    var emailStudioOpen = false
    let emailStudio = EmailStudioModel()
    /// The project shown in the main area (see AppModel+Projects.swift).
    var openProjectID: UUID?
    /// Its page or its board of tasks.
    var projectTab: ProjectTab = .page
    /// What an action wants the open project to show; the open screen takes it over.
    var projectCommand: ProjectCommand?
    /// The project page is being arranged: blocks show their handles.
    var projectPageEditing = false
    /// The category "Collections" in the sidebar (projects, Learning Studios, novel worlds, accounts, calendars, address
    /// books) is folded.
    var projectsSectionCollapsed: Bool {
        didSet { settings.set(projectsSectionCollapsed, forKey: Keys.projectsSectionCollapsed) }
    }
    /// The novel world open in Stories Studio, for the sidebar (the studio's own model holds it).
    var storiesWorldID: UUID?
    /// PodcastStudio is shown in the main area, with `selectedPodcastID` open (see AppModel+Podcast.swift).
    var podcastStudioOpen = false
    var selectedPodcastID: UUID?
    /// The note open in the Notes studio; nil shows all notes (see AppModel+Notes.swift).
    var selectedNoteID: UUID?
    /// The research open in Rechercherista; nil shows all of them (see AppModel+Research.swift).
    var selectedResearchID: UUID?
    /// The container open in CodeBakery; nil shows all of them.
    var selectedBakeryID: UUID?
    /// How far the running and waiting podcasts are.
    var podcastProgress: [UUID: PodcastProgress] = [:]
    /// Podcasts whose cast the model is proposing.
    var podcastSuggesting: Set<UUID> = []
    /// Podcasts started while another one runs, in order.
    var podcastQueue: [UUID] = []
    var runningPodcastID: UUID?
    @ObservationIgnored var podcastStarts: [UUID: PodcastStart] = [:]
    @ObservationIgnored var podcastTask: Task<Void, Never>?

    // MARK: Git (see AppModel+Git.swift)

    /// Git for this library; off until the person turns it on.
    let git = LibraryGit(root: AppLibrary.current.url)
    /// Set by the session: reads the same library anew, as a library switch does.
    @ObservationIgnored var onLibraryReload: (() -> Void)?
    /// Records whose pending changes must not be written when the model closes: the version on disk won.
    @ObservationIgnored var discardOnClose: Set<UUID> = []
    /// Two versions shown side by side (see `CompareView`).
    var compareRequest: CompareRequest?
    /// The conflict view of a merge in progress (see `MergeView`).
    var mergeViewOpen = false
    /// Git Studio is shown in the main area.
    var gitStudioOpen = false

    // MARK: AgentSteps (see AppModel+Agents.swift)

    /// Agentic tasks, their runs, the queue and the questions for the person.
    let agents = AgentCenter(root: AppLibrary.current.url)
    /// AgentSteps' dashboard is shown in the main area.
    var agentStepsOpen = false
    /// Every model at work for the app, as agents to watch, pause and stop (start page, AgentSteps).
    let aiActivity = AIActivity(log: ActivityLog(root: AppLibrary.current.url))
    /// The agents' activity log of the library (`AgentSteps/Protokolle/Aktivitaet/`).
    var activityLog: ActivityLog? { aiActivity.log }
    /// Documents a model works on now, with how many agents do. An empty one stays when the person leaves it
    /// (`closeDocument`), so what the agent writes doesn't go into a document that is gone.
    @ObservationIgnored var aiDocumentHolds: [WriterDocument.ID: Int] = [:]
    /// The checks every order from an input passes before its text goes to the model (`submitAI`), in this order.
    /// More guards go into this list.
    @ObservationIgnored var aiGuards: [any AIGuard] = [BusyAgentsGuard()]

    /// What runs now and would stop if the library reloaded; nil when nothing does.
    var runningWorkDescription: String? {
        if !generationTasks.isEmpty || !streamingMessageIDs.isEmpty { return "Eine Antwort" }
        if podcastTask != nil { return "Ein Podcast" }
        if research.records.records.contains(where: { $0.phase.isRunning }) { return "Eine Recherche" }
        if !bakeries.work.isEmpty { return "Eine CodeBakery" }
        if agents.activeRunID != nil { return "Ein Agent" }
        return nil
    }
    /// The voices of the Qwen TTS service.
    var podcastVoices: [QwenTTSClient.Voice] = QwenTTSClient.fallbackVoices
    @ObservationIgnored var podcastVoicesLoaded = false
    /// Plays a finished podcast.
    @ObservationIgnored let podcastPlayer = PodcastPlayer()
    /// Where Qwen TTS answers; tests put a stand-in there, so they never reach the real service.
    @ObservationIgnored var podcastSpeechServer = URL(string: QwenTTSClient.defaultServer)!
    /// An action wants the mini chat window open; the main window's view opens it.
    var miniChatOpenRequest: UUID?
    /// Writer Studio shows a white sheet instead of the dark one (the user's choice in the dark design).
    var writerLightPaper: Bool {
        didSet { settings.set(writerLightPaper, forKey: Keys.writerLightPaper) }
    }

    /// The sheet is always white in the light design; in the dark one it is the user's choice.
    func writerUsesLightPaper(_ colorScheme: ColorScheme) -> Bool {
        writerLightPaper || colorScheme == .light
    }
    /// The sheet for the open document's pages (its own format, or its head and foot lines).
    var writerPageSheet: WriterPageSheet?
    /// Page formats of the user's own, kept in the library so any document can be set in them.
    var writerPageTemplates: [WriterPageSetup] = [] {
        didSet {
            let json = (try? JSONEncoder().encode(writerPageTemplates)).flatMap { String(data: $0, encoding: .utf8) }
            settings.set(json, forKey: Keys.writerPageTemplates)
        }
    }
    @ObservationIgnored let documentStore = WriterDocumentStore()
    @ObservationIgnored var documentSaveTasks: [WriterDocument.ID: Task<Void, Never>] = [:]
    /// Documents whose last save failed, with the reason; it stays until a save succeeds.
    var documentSaveErrors: [WriterDocument.ID: String] = [:]
    /// Set by the open editor: hands over edits it hasn't reported yet (see `flushEdits`).
    @ObservationIgnored var writerFlush: (() -> Void)?
    /// The same for the speaker card below a slide, which hands over what is typed on it after a pause.
    @ObservationIgnored private var notesFlush: (() -> Void)?
    @ObservationIgnored private weak var notesFlushOwner: AnyObject?

    /// Hands over what the open editor and the speaker card haven't reported yet. Everything that reads or changes
    /// a document or a presentation from elsewhere (an action, the model, an export) calls it first.
    func flushEdits() {
        writerFlush?()
        notesFlush?()
    }

    func registerNotesFlush(_ owner: AnyObject, _ flush: @escaping () -> Void) {
        notesFlushOwner = owner
        notesFlush = flush
    }

    func unregisterNotesFlush(_ owner: AnyObject) {
        guard notesFlushOwner === owner else { return }
        notesFlushOwner = nil
        notesFlush = nil
    }

    /// The find bar of the open document or presentation (⌘F).
    @ObservationIgnored weak var documentFind: DocumentFind?
    /// The document the running dictation writes into instead of the composer.
    var dictationDocumentID: WriterDocument.ID?
    var dictationIntoDocument: Bool { dictationDocumentID != nil }
    /// Set by the open editor: receives dictated text for a document (and ignores other documents).
    @ObservationIgnored var writerDictation: ((WriterDictationEvent, WriterDocument.ID) -> Void)?
    /// The document being read aloud.
    var speakingDocumentID: WriterDocument.ID?
    /// Called once reading the document ends, so the editor can remove its highlight: true when it was read to its
    /// end, false when it was stopped (by the person, another reading, or because there was nothing to read it in).
    @ObservationIgnored var writerSpeechEnded: ((Bool) -> Void)?
    /// The tab of a document's side panel (contents or bookmarks); the panel itself follows `outlinePanelVisible`.
    var documentPanelTab: SidePanelTab = .contents
    /// Documents whose dynamic table of contents is being made, and why it failed.
    var documentOutlineGeneratingIDs: Set<WriterDocument.ID> = []
    var documentOutlineErrors: [WriterDocument.ID: String] = [:]
    @ObservationIgnored var documentOutlineTasks: [WriterDocument.ID: Task<Void, Never>] = [:]
    /// Writer Studio shows the open document or its content analysis (see AppModel+Analysis.swift).
    var writerTab: WriterTab = .document
    /// Content analyses, read from disk when a document's analysis is first shown.
    var documentAnalyses: [WriterDocument.ID: ContentAnalysis] = [:]
    /// Analyses being made: the part the model is working on and the parts still to come.
    var analysisProgress: [WriterDocument.ID: ContentAnalysisProgress] = [:]
    var analysisErrors: [WriterDocument.ID: [ContentAnalysisModule: String]] = [:]
    @ObservationIgnored var analysisTasks: [WriterDocument.ID: Task<Void, Never>] = [:]
    @ObservationIgnored var loadedAnalysisIDs: Set<WriterDocument.ID> = []
    @ObservationIgnored let analysisStore = ContentAnalysisStore()
    /// What agents asked the model to do in documents (see `WriterAIActions.swift`).
    @ObservationIgnored let writerAIJobs = WriterAIJobs()
    /// Pictures made with Draw Things, one after the other in the background.
    @ObservationIgnored let imageGeneration = ImageGenerationCenter(settings: AppLibrary.current.settings)
    /// Citation Studio: sources and quotes of the library (read when first needed).
    @ObservationIgnored let citations = CitationLibrary(store: .library())
    /// Stories Studio: the novel worlds of the library (read when first needed).
    @ObservationIgnored let stories = StoryLibrary(store: .library())
    /// Notes: to-do lists with their progress, on their own or belonging to documents and novel worlds.
    @ObservationIgnored let notes = NoteLibrary(store: .library())
    /// Projects: pages of blocks and boards of tasks that point to chats, documents, notes and novel worlds.
    @ObservationIgnored let projects = ProjectLibrary(store: .library())
    /// Data Studio: data blocks for `{{…}}` fields and templates for Writer and Presenter.
    @ObservationIgnored let dataStudio = DataStudio()
    /// Rechercherista: research assignments with their tree of questions, sources and report.
    @ObservationIgnored let research = ResearchLibrary()
    /// CodeBakery: containers with the files of a web project each.
    @ObservationIgnored let bakeries = BakeryLibrary()
    /// Learning Studio: disciplines, courses, flash cards and their schedule.
    @ObservationIgnored let learning = LearningLibrary()
    /// FinanceStudio's accounts, one folder each (see FinanceAccounts.swift).
    @ObservationIgnored let financeAccounts: FinanceAccountList
    /// FinanceStudio: the open account's bookings, categories and the plan of income, fixed costs, projects and goals.
    /// Another account opened replaces it (see `selectFinanceAccount`).
    var finance: FinanceLibrary
    /// Kalender: calendars with their events, one file each (see AppModel+Calendar.swift).
    @ObservationIgnored let calendars = RecordLibrary<CalendarBook>(store: RecordStore(directory: AppLibrary.current.folder("Kalender"), root: "kalender"))
    /// Adressbuch: address books with their contacts, one file each (see AppModel+Contacts.swift).
    @ObservationIgnored let addressBooks = RecordLibrary<AddressBook>(store: RecordStore(directory: AppLibrary.current.folder("Adressbuecher"), root: "adressbuch"))
    /// E-Mail: accounts and their mails in `E-Mail/`, secrets in the keychain (see AppModel+Email.swift).
    @ObservationIgnored let email = EmailCenter(folder: AppLibrary.current.url.appendingPathComponent("E-Mail", isDirectory: true))
    /// Learning Studio's automatic course creation from a PDF, lesson by lesson (see AppModel+CourseBuild.swift).
    @ObservationIgnored let courseBuild = CourseBuildCenter()
    /// Lesson tests: questions being written, answers being graded (see AppModel+LessonTest.swift).
    @ObservationIgnored let lessonTests = LessonTestCenter()
    /// PodcastStudio: conversations about a question, researched, written and spoken by the model and Qwen TTS.
    @ObservationIgnored let podcasts = PodcastLibrary(store: .library())
    /// The instruction being written in Writer Studio's assistant bar.
    var writerInstruction = ""
    /// The assistant bar has the keyboard focus (⌘D then dictates into it).
    var isWriterInstructionFocused = false
    /// The running dictation writes into the assistant bar.
    var dictationIntoInstruction = false
    /// Answers of the Writer Studio assistant are read aloud as soon as they are complete.
    var writerReadsAnswers: Bool {
        didSet { settings.set(writerReadsAnswers, forKey: Keys.writerReadsAnswers) }
    }

    // MARK: Presenter Studio (see AppModel+Presenter.swift)

    /// The slide open in the editor of the open presentation.
    var selectedSlideID: PresentationSlide.ID?
    /// The free picture selected on the open slide (moved with the mouse, deleted with ⌫).
    var selectedSlideImageID: SlideImage.ID?
    /// The text field of the open slide whose text is in the editor; nil: the slide's own text.
    var editingSlideFieldID: SlideImage.ID?
    /// The slide's own text area shows its frame, to be moved and resized.
    var editingSlideTextArea = false
    /// The small versions of the applications in the right-hand panel.
    let power = PowerAccess()
    /// A slide that was just deleted and can still be brought back.
    var deletedSlide: DeletedSlide?
    @ObservationIgnored var deletedSlideTask: Task<Void, Never>?
    /// Slides whose speaker notes the model is writing, and why it failed.
    var notesWriting: Set<PresentationSlide.ID> = []
    var notesErrors: [PresentationSlide.ID: String] = [:]
    /// The one worker that writes the waiting cards one after the other (see `writeSpeakerNotes`).
    @ObservationIgnored var notesTask: Task<Void, Never>?
    /// The cards still to write, in order, and the one being written.
    @ObservationIgnored var notesQueue: [NotesJob] = []
    @ObservationIgnored var notesRunning: NotesJob?
    /// Counts the workers: one that was cancelled sees it is no longer the current one and changes nothing.
    @ObservationIgnored var notesWorker = 0
    /// The card a slide had before the model wrote it anew, for "Vorherige Karte".
    var replacedNotes: [PresentationSlide.ID: String] = [:]
    /// The speaker notes show below the slide.
    var presenterNotesVisible: Bool {
        didSet { settings.set(presenterNotesVisible, forKey: Keys.presenterNotesVisible) }
    }
    /// Plays the open presentation (tab "Abspielen" and full screen).
    @ObservationIgnored let presentationPlayer = PresentationPlayer()
    /// The model making a whole presentation from the assistant bar (see AppModel+PresenterGeneration.swift).
    var deckGeneration: DeckGeneration?
    /// For slides made from a document: the passage each was made from, which the speaker card draws on. Only in
    /// memory (the file format stays as it is): after a restart the cards are written from the slides alone.
    @ObservationIgnored var deckSources: [UUID: String] = [:]
    /// The sheet that makes a presentation from a document (see `DeckFromDocumentSheet`).
    var deckSourceRequest: DeckSourceRequest?
    @ObservationIgnored var deckGenerationTask: Task<Void, Never>?
    /// A presentation's PDF being drawn, slide by slide (see `exportPresentationPDF`).
    var presentationExportProgress: [WriterDocument.ID: SlideExportProgress] = [:]
    @ObservationIgnored var presentationExportTasks: [WriterDocument.ID: Task<Void, Never>] = [:]
    /// The model writing out a handout made from a presentation (see AppModel+PresenterExport.swift).
    var handoutGeneration: HandoutGeneration?
    @ObservationIgnored var handoutTask: Task<Void, Never>?

    init() {
        let accounts = FinanceAccountList()
        financeAccounts = accounts
        finance = FinanceLibrary(folder: accounts.folder(of: accounts.currentID))
        let defaults = settings
        // Before there was a choice the app was always dark.
        let appearance = defaults.string(forKey: Keys.appearance).flatMap(AppAppearance.init(rawValue:)) ?? .dark
        self.appearance = appearance
        appearance.apply()
        let provider = defaults.string(forKey: Keys.provider).flatMap(LLMProvider.init(rawValue:)) ?? .lmStudio
        self.provider = provider
        endpoint = defaults.string(forKey: Keys.endpoint(of: provider)) ?? provider.defaultEndpoint
        apiKey = Self.storedKey(of: provider, in: defaults)
        systemPrompt = defaults.string(forKey: Keys.systemPrompt) ?? ""
        temperature = defaults.object(forKey: Keys.temperature) as? Double ?? 0.7
        useCustomTemperature = defaults.bool(forKey: Keys.useCustomTemperature)
        sidebarVisible = defaults.object(forKey: Keys.sidebarVisible) as? Bool ?? true
        pdfPaperSize = defaults.string(forKey: Keys.pdfPaperSize).flatMap(PaperSize.init(rawValue:)) ?? .a4
        pdfSpeakerLineEnabled = defaults.bool(forKey: Keys.pdfSpeakerLineEnabled)
        pdfSpeakerTemplate = defaults.string(forKey: Keys.pdfSpeakerTemplate) ?? Self.defaultSpeakerTemplate
        pdfOpenAfterExport = defaults.object(forKey: Keys.pdfOpenAfterExport) as? Bool ?? true
        recentItems = RecentItems(propertyList: defaults.object(forKey: RecentItems.settingsKey))
        homeAgentsOpen = defaults.object(forKey: Self.homeAgentsOpenKey) as? Bool ?? true
        outlinePanelVisible = defaults.object(forKey: Keys.outlinePanelVisible) as? Bool ?? true
        suggestFollowUps = defaults.object(forKey: Keys.suggestFollowUps) as? Bool ?? true
        dictationMode = defaults.string(forKey: Keys.dictationMode).flatMap(DictationMode.init(rawValue:)) ?? .accurate
        speechEngine = defaults.string(forKey: Keys.speechEngine).flatMap(SpeechEngine.init(rawValue:)) ?? .qwenSmall
        qwenVoice = defaults.string(forKey: Keys.qwenVoice) ?? "serena"
        speechRate = defaults.object(forKey: Keys.speechRate) as? Double ?? 0.5
        conversationPause = defaults.object(forKey: Keys.conversationPause) as? Double ?? Self.defaultConversationPause
        webReaderFallback = defaults.object(forKey: Keys.webReaderFallback) as? Bool ?? true
        conversationFloats = defaults.object(forKey: Keys.conversationFloats) as? Bool ?? true
        preferredModelId = defaults.string(forKey: Keys.preferredModel(of: provider)) ?? provider.defaultModel
        newChatThinking = defaults.bool(forKey: Keys.thinkingDefault)
        let tools = defaults.codable(ChatToolSettings.self, forKey: Keys.defaultChatTools) ?? ChatToolSettings()
        let style = defaults.codable(ChatAnswerStyle.self, forKey: Keys.defaultAnswerStyle) ?? ChatAnswerStyle()
        defaultChatTools = tools
        newChatTools = tools
        defaultAnswerStyle = style
        newChatAnswerStyle = style
        newChatMemory = defaults.string(forKey: Keys.memoryDefault).map(MemoryLevel.init(stored:)) ?? .off
        newChatContextLength = (defaults.object(forKey: Keys.contextDefault) as? Int).flatMap { ContextChoice.lengths.contains($0) ? $0 : nil }
            ?? ContextChoice.defaultLength
        writerLightPaper = defaults.bool(forKey: Keys.writerLightPaper)
        writerPageTemplates = defaults.string(forKey: Keys.writerPageTemplates)
            .flatMap { try? JSONDecoder().decode([WriterPageSetup].self, from: Data($0.utf8)) } ?? []
        writerReadsAnswers = defaults.bool(forKey: Keys.writerReadsAnswers)
        presenterNotesVisible = defaults.object(forKey: Keys.presenterNotesVisible) as? Bool ?? true
        projectsSectionCollapsed = defaults.bool(forKey: Keys.projectsSectionCollapsed)
        openCalendarID = defaults.string(forKey: CalendarSettings.openKey).flatMap(UUID.init(uuidString:))
        openAddressBookID = defaults.string(forKey: ContactsSettings.openKey).flatMap(UUID.init(uuidString:))
        chats = store.loadAll()
        documents = documentStore.loadAll()
        // The sidebar lists the projects from the start.
        projects.loadIfNeeded()
        // Writer's data fields draw their values from the start.
        dataStudio.loadIfNeeded()
        DataFields.openBlock = { [weak self] key in
            guard let self else { return }
            self.openDataStudio(DataStudioCommand(tab: .blocks, block: self.dataStudio.block(key: key)?.id))
        }
        chatFolders = library.loadChatFolders()
        loadSidebarStacks()
        let skillLibrary = library.loadSkills()
        skills = skillLibrary.skills
        skillFolders = skillLibrary.folders
        personas = PersonaStore.loadAll()
        for persona in personas {
            thalamus[persona.id] = PersonaStore.loadThalamus(of: persona.id)
        }
        saveSkillsOnQuit()
        // Impressions of chats that went quiet while the app was closed; the model server needs a moment first.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            self?.catchUpThalamus()
        }
        startPolling()
        setUpSpeechReader()
        removeUnusedAttachments()
        // Notes are small and the title bars of documents show their rings, so they are read at once.
        notes.loadIfNeeded()
        // Podcasts and researches are entries of the sidebar; Collections lists the Learning Studios, novel worlds and
        // accounts (only their names are needed, but a world's file is the world).
        podcasts.loadIfNeeded()
        research.loadIfNeeded()
        loadBakeries()
        learning.loadSpacesIfNeeded()
        stories.loadIfNeeded()
        // Calendars and address books are collections of the sidebar; the calendar also shows the birthdays.
        calendars.loadIfNeeded()
        addressBooks.loadIfNeeded()
        Task { await email.preload() }
        bindFinanceAccount()
        git.app = self
        git.start()
        startAgents()
        trackRecentItems()
    }

    // MARK: Closing

    /// Before another library opens: writes what is still waiting to be saved and stops everything that runs
    /// (answers, outlines, memory work, voice, polling), so nothing of this library goes on in the next one.
    func close() async {
        await stopAgents()
        if !discardOnClose.isEmpty { discardPendingSaves(discardOnClose) }
        if conversation != nil { endConversation() }
        if isDictating { await stopDictation() }
        stopReadingDocument()
        speechReader.stop()
        imageGeneration.cancelAll()
        citations.saveAll()
        stories.saveAll()
        notes.saveAll()
        projects.saveAll()
        dataStudio.saveAll()
        research.saveAll()
        bakeries.tasks.values.forEach { $0.cancel() }
        bakeries.saveAll()
        learning.saveAll()
        finance.saveAll()
        calendars.saveAll()
        addressBooks.saveAll()
        keepEmailComposer()
        email.saveAll()
        podcastPlayer.stop()
        stopAllPodcasts()
        flushEdits()
        // The person chose the version git wrote; what the editor still held must not overwrite it.
        if !discardOnClose.isEmpty { discardPendingSaves(discardOnClose) }
        git.stop()
        if skillSaveTask != nil { saveSkillLibrary() }
        savePendingPersonas()
        savePendingDocuments()
        pollTask?.cancel()
        refreshDebounce?.cancel()
        noticeTask?.cancel()
        let running = Array(generationTasks.values) + Array(outlineTasks.values) + Array(followUpTasks.values)
            + Array(documentOutlineTasks.values) + Array(analysisTasks.values) + Array(thalamusQuietTasks.values)
            + [thalamusWorker, podcastTask].compactMap { $0 }
        running.forEach { $0.cancel() }
        // Cancelled work ends quickly (an answer is saved as far as it got); it gets a few seconds at most.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for task in running { await task.value } }
            group.addTask { try? await Task.sleep(for: .seconds(4)) }
            await group.next()
            group.cancelAll()
        }
    }

    // MARK: Derived state

    /// The model client of the app; its requests show as agents (`aiActivity`).
    var client: LLMClient? {
        guard var client = try? LLMClient(provider: provider, endpoint: endpoint, apiKey: apiKey) else { return nil }
        client.activity = aiActivity
        aiActivity.log?.addSecret(apiKey)
        return client
    }
    var hostDescription: String { client?.hostDescription ?? endpoint }

    var chatModels: [LMModel] { models.filter(\.isChatCapable) }
    var loadedModels: [LMModel] { chatModels.filter(\.isLoaded) }
    var availableModels: [LMModel] { chatModels.filter { !$0.isLoaded } }

    var selectedChat: Chat? {
        guard let selectedChatID else { return nil }
        return chats.first { $0.id == selectedChatID }
    }
    /// Writer Studio uses the model chosen last, not the one of the chat that was open before.
    var currentModelId: String? {
        selectedDocumentID != nil ? preferredModelId : selectedChat.flatMap(modelId(for:)) ?? preferredModelId
    }

    /// The model that answers in a chat: its own, as long as the current source offers it. A chat begun with the other
    /// source, or with a model that is gone, goes on with the chosen one (Kapitsa serves only the model it runs).
    func modelId(for chat: Chat) -> String? {
        guard let id = chat.modelId else { return preferredModelId }
        if models.isEmpty || chatModels.contains(where: { $0.id == id }) { return id }
        return preferredModelId ?? id
    }
    var currentModel: LMModel? {
        guard let currentModelId else { return nil }
        return models.first { $0.id == currentModelId }
    }

    var draft: String {
        get { drafts[selectedChatID ?? newChatDraftKey] ?? "" }
        set {
            drafts[selectedChatID ?? newChatDraftKey] = newValue
            // Writing on frees the model: a consolidation that is running gives way and follows later.
            if !newValue.isEmpty { cancelThalamusConsolidation() }
        }
    }

    /// Whether the user has started a message in this chat's composer.
    func hasDraft(in chatID: Chat.ID) -> Bool {
        !(drafts[chatID] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var draftImages: [ImageAttachment] {
        get { draftImageLists[selectedChatID ?? newChatDraftKey] ?? [] }
        set { draftImageLists[selectedChatID ?? newChatDraftKey] = newValue }
    }

    /// A chat's composer without opening the chat (for actions).
    func draftText(of chatID: Chat.ID) -> String { drafts[chatID] ?? "" }
    func setDraftText(_ text: String, of chatID: Chat.ID) { drafts[chatID] = text }
    func draftImages(of chatID: Chat.ID) -> [ImageAttachment] { draftImageLists[chatID] ?? [] }
    func setDraftImages(_ images: [ImageAttachment], of chatID: Chat.ID) { draftImageLists[chatID] = images }
    var importingDraftImages: Int { draftImports[selectedChatID ?? newChatDraftKey] ?? 0 }

    var isGenerating: Bool { selectedChatID.map(isGenerating) ?? false }
    func isGenerating(_ chatID: Chat.ID) -> Bool { streamingMessageIDs[chatID] != nil }
    func liveAnswer(_ messageID: ChatMessage.ID) -> LiveAnswer? { liveAnswers[messageID] }

    /// The background colour of the selected chat (or the new one being written).
    var activeChatColor: FolderColor? {
        guard let chat = selectedChat else { return newChatColor }
        return chat.color
    }

    func setChatColor(_ color: FolderColor?) {
        guard let id = selectedChatID else { return newChatColor = color }
        updateChat(id) { $0.color = color }
    }

    var isThinkingOn: Bool {
        selectedChat.map { $0.thinking == true } ?? newChatThinking
    }

    /// Web and Wikipedia search need a model that can call tools.
    var canUseLookupTools: Bool { currentModel?.acceptsTools ?? false }

    /// Takes the model's own web and Wikipedia search away from a chat that still has it: from before Grounding, from the
    /// search bar or from a program.
    func turnOffLookups(_ chatID: Chat.ID) {
        updateChat(chatID) { chat in
            chat.webSearch = nil
            chat.wikipediaSearch = nil
        }
    }

    // The composer's menu of tool groups: for the selected chat, or the next one.

    /// The tools of the selected chat, or of the next one, as the person set them.
    var activeTools: ChatToolSettings { selectedChat?.tools ?? newChatTools }

    /// The same as they count now: AUTO rests while the model answers from outside this Mac.
    var effectiveTools: ChatToolSettings { activeTools.effective(isRemote: financeLocked) }

    func setTools(_ tools: ChatToolSettings) {
        // The menu doesn't offer it; this is for whatever else may call.
        guard tools.mode != .auto || !financeLocked else { return }
        guard let id = selectedChatID else { return newChatTools = tools }
        updateChat(id) { $0.tools = tools }
    }

    /// Length, structure and language of the answers: for the selected chat, or the next one.
    var activeAnswerStyle: ChatAnswerStyle { selectedChat.map { $0.answerStyle ?? ChatAnswerStyle() } ?? newChatAnswerStyle }

    func setAnswerStyle(_ style: ChatAnswerStyle) {
        guard let id = selectedChatID else { return newChatAnswerStyle = style }
        updateChat(id) { $0.answerStyle = style.orNil }
    }

    /// Changes a chat's settings and saves it.
    func updateChat(_ id: Chat.ID, _ change: (inout Chat) -> Void) {
        guard let index = index(of: id) else { return }
        change(&chats[index])
        store.save(chats[index])
    }

    /// The thinking switch new chats start with: the last choice, in the main window or the mini chat.
    var thinkingDefault: Bool {
        get { settings.bool(forKey: Keys.thinkingDefault) }
        set { settings.set(newValue, forKey: Keys.thinkingDefault) }
    }

    /// Switches thinking for this chat; new chats start with the last choice.
    func toggleThinking() {
        settings.set(!isThinkingOn, forKey: Keys.thinkingDefault)
        guard selectedIndex != nil else { return newChatThinking.toggle() }
        toggleChatFlag(\.thinking)
    }

    private func toggleChatFlag(_ flag: WritableKeyPath<Chat, Bool?>) {
        guard let index = selectedIndex else { return }
        chats[index][keyPath: flag] = chats[index][keyPath: flag] == true ? nil : true
        store.save(chats[index])
    }

    /// Lookup tools the user switched on for a chat.
    func lookupSources(of chat: Chat) -> WebTools.Sources {
        var sources: WebTools.Sources = []
        if chat.webSearch == true { sources.insert(.web) }
        if chat.wikipediaSearch == true { sources.insert(.wikipedia) }
        return sources
    }

    var canSend: Bool {
        let hasText = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (hasText || !draftImages.isEmpty || !draftDocuments.isEmpty) && importingDraftImages == 0 && draftDocumentImports.isEmpty
            && currentModelId != nil && !isGenerating
    }

    var chatSearchQuery: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    func chatMatchesSearch(_ chat: Chat) -> Bool {
        let query = chatSearchQuery
        return query.isEmpty || chat.title.localizedStandardContains(query)
            || chat.messages.contains { $0.content.localizedStandardContains(query) }
    }

    /// Chats and documents of the sidebar matching the search, newest first.
    var sidebarEntries: [SidebarEntry] {
        let query = chatSearchQuery
        let entries = chats.filter(chatMatchesSearch).map(SidebarEntry.chat)
            + documents.filter { $0.matches(query) }.map(SidebarEntry.document)
            + podcasts.podcasts.filter { $0.matches(query) }.map(SidebarEntry.podcast)
            + notes.notes.filter { $0.matches(query) }.map(SidebarEntry.note)
            + research.records.records.filter { $0.matches(query) }.map(SidebarEntry.research)
            + bakeries.records.records.filter { bakeryMatches($0, query) }.map(SidebarEntry.bakery)
        return entries.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Everything the sidebar lists among chats and documents, search left aside.
    var allSidebarEntries: [SidebarEntry] {
        chats.map(SidebarEntry.chat) + documents.map(SidebarEntry.document) + podcasts.podcasts.map(SidebarEntry.podcast)
            + notes.notes.map(SidebarEntry.note) + research.records.records.map(SidebarEntry.research)
            + bakeries.records.records.map(SidebarEntry.bakery)
    }

    /// Chats and documents outside any folder, grouped by date.
    var chatGroups: [ChatGroup] {
        let folderIDs = Set(chatFolders.map(\.id))
        let filtered = sidebarEntries.filter { !($0.folderID.map(folderIDs.contains) ?? false) }

        let calendar = Calendar.current
        let now = Date()
        var buckets: [(title: String, entries: [SidebarEntry])] = [
            ("Heute", []), ("Gestern", []), ("Letzte 7 Tage", []), ("Letzte 30 Tage", []), ("Älter", []),
        ]
        for entry in filtered {
            let date = entry.updatedAt
            let days = calendar.dateComponents([.day], from: date, to: now).day ?? 0
            let bucket: Int
            if calendar.isDateInToday(date) { bucket = 0 }
            else if calendar.isDateInYesterday(date) { bucket = 1 }
            else if days < 7 { bucket = 2 }
            else if days < 30 { bucket = 3 }
            else { bucket = 4 }
            buckets[bucket].entries.append(entry)
        }
        return buckets.filter { !$0.entries.isEmpty }.map { ChatGroup(id: $0.title, entries: $0.entries) }
    }

    // MARK: Model server

    /// `force` asks CometAPI anew instead of taking its list from the cache (the picker's "Aktualisieren").
    func refreshModels(force: Bool = false) async {
        guard let client else {
            setConnection(.failed("Ungültiger Endpoint: \(endpoint)"))
            return
        }
        do {
            let list = try await client.fetchModels(force: force)
            // The source was switched while the list was on its way.
            guard client.provider == provider else { return }
            if list != models { models = list }
            setConnection(.connected)
            ensureModelSelection()
        } catch {
            guard client.provider == provider else { return }
            if !models.isEmpty { models = [] }
            setConnection(.failed(error.localizedDescription))
        }
    }

    func selectModel(_ id: String) {
        explicitModelChoice = true
        preferredModelId = id
        if selectedDocumentID == nil, let index = selectedIndex {
            chats[index].modelId = id
            store.save(chats[index])
        }
    }

    private func setConnection(_ state: ConnectionState) {
        if connection != state { connection = state }
    }

    /// Falls back to a loaded model unless the user deliberately picked one that LM Studio loads on demand.
    /// Kapitsa lists only the model it runs, so the choice follows it. CometAPI lists its default first, so a model it
    /// no longer offers gives way to Qwen 3.5 27B.
    private func ensureModelSelection() {
        let preferred = preferredModelId.flatMap { id in chatModels.first { $0.id == id } }
        if let preferred, preferred.isLoaded || explicitModelChoice { return }
        if let firstLoaded = loadedModels.first { preferredModelId = firstLoaded.id }
    }

    private func startPolling() {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshModels()
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    private func scheduleRefresh() {
        refreshDebounce?.cancel()
        refreshDebounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.setConnection(.connecting)
            await self?.refreshModels()
        }
    }

    // MARK: Chat management

    func toggleSidebar() {
        withAnimation(.smooth(duration: 0.28)) {
            if sidebarCollapsed {
                sidebarOverlay.toggle()
                if sidebarOverlay { panelOverlay = false }
            } else {
                sidebarVisible.toggle()
            }
        }
    }

    func newChat() {
        let previous = selectedChatID
        selectedChatID = nil
        homeOpen = false
        editingMessageID = nil
        newChatColor = nil
        newChatTools = defaultChatTools
        newChatAnswerStyle = defaultAnswerStyle
        newChatLinks = []
        draftGroundings[newChatDraftKey] = nil
        newChatThinking = settings.bool(forKey: Keys.thinkingDefault)
        newChatSkillIDs = []
        newChatPersonaID = nil
        newChatFolderID = nil
        closeDocument()
        showChats()
        if let previous { consolidateThalamus(previous) }
    }

    func selectChat(_ id: Chat.ID) {
        let previous = selectedChatID
        closeDocument()
        showChats()
        selectedChatID = id
        noteSidebarActivity(id)
        editingMessageID = nil
        if isPanelShown { refreshOutlineIfNeeded(id) }
        // Leaving a chat catches up on a memory that gave way to typing.
        // Leaving a chat makes it quiet: its impressions are consolidated.
        if let previous, previous != id { consolidateThalamus(previous) }
    }

    func renameChat(_ id: Chat.ID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = index(of: id) else { return }
        chats[index].title = trimmed
        chats[index].hasCustomTitle = true
        store.save(chats[index])
    }

    /// Hands the title back to the outline, which names the chat after its content.
    func useAutomaticTitle(_ id: Chat.ID) {
        guard let index = index(of: id) else { return }
        chats[index].hasCustomTitle = false
        if let title = chats[index].outline?.title {
            chats[index].title = title
        } else {
            refreshOutline(id)
        }
        store.save(chats[index])
    }

    func deleteChat(_ id: Chat.ID) {
        generationTasks[id]?.cancel()
        thalamusQuietTasks[id]?.cancel()
        thalamusQuietTasks[id] = nil
        outlineTasks[id]?.cancel()
        chats.removeAll { $0.id == id }
        drafts[id] = nil
        draftImageLists[id] = nil
        draftDocumentLists[id] = nil
        draftGroundings[id] = nil
        store.delete(id)
        if selectedChatID == id { selectedChatID = nil }
        if miniChat.chatID == id { miniChat.chatID = nil }
        removeUnusedAttachments()
    }

    // MARK: Generation

    func send() {
        // Sending while dictating: wait for the last words first, then send everything.
        if isDictating {
            Task {
                await stopDictation()
                send()
            }
            return
        }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let images = draftImages
        let documents = draftDocuments
        guard !text.isEmpty || !images.isEmpty || !documents.isEmpty, importingDraftImages == 0, draftDocumentImports.isEmpty,
              currentModelId != nil, !isGenerating else { return }
        draft = ""
        draftImages = []
        draftDocuments = []
        send(text: text, images: images, documents: documents, from: .chat)
    }

    /// Sends a suggested follow-up question as the next message.
    func sendFollowUp(_ question: String) {
        guard selectedChatID != nil, !isGenerating else { return }
        send(text: question, from: .chat)
    }

    /// Sends a message in the selected chat, or starts a new chat with it. `spoken` marks a turn of conversation mode.
    /// With an `origin` the person typed it: the answer passes the gate (`submitAI`).
    @discardableResult
    func send(text: String, images: [ImageAttachment] = [], documents: [DocumentAttachment] = [], spoken: Bool = false,
              from origin: AIOrigin? = nil) -> Chat.ID? {
        guard let modelId = currentModelId else { return nil }
        // Read before a new chat changes which composer is meant. Only what the person sends takes it.
        let grounding = origin == nil ? nil : draftGrounding
        if origin != nil { draftGrounding = nil }

        let chatID: Chat.ID
        if let selectedIndex {
            chatID = chats[selectedIndex].id
        } else {
            let name = text.isEmpty ? documents.first.map { ($0.name as NSString).deletingPathExtension } ?? text : text
            let chat = makeNewChat(title: Self.title(for: name), modelId: modelId)
            clearNewChatOptions()
            chats.insert(chat, at: 0)
            selectedChatID = chat.id
            chatID = chat.id
        }

        guard index(of: chatID) != nil else { return nil }
        ask(text, images: images, documents: documents, in: chatID, model: modelId, spoken: spoken, grounding: grounding, from: origin)
        return chatID
    }

    /// A chat with what was chosen for the next one in the composer (persona, skills, switches, links). It isn't in the
    /// list yet, and the choices stay until `clearNewChatOptions`.
    func makeNewChat(title: String, modelId: String) -> Chat {
        var chat = Chat(title: title, modelId: modelId)
        chat.hasCustomTitle = false
        chat.color = newChatColor
        if newChatTools != ChatToolSettings() { chat.tools = newChatTools }
        chat.answerStyle = newChatAnswerStyle.orNil
        if !newChatLinks.isEmpty { chat.links = newChatLinks }
        if newChatThinking { chat.thinking = true }
        if let personaID = newChatPersonaID, persona(personaID) != nil {
            chat.personaID = personaID
        } else if !newChatSkillIDs.isEmpty {
            chat.skillIDs = newChatSkillIDs
        }
        if let folderID = newChatFolderID, chatFolders.contains(where: { $0.id == folderID }) { chat.folderID = folderID }
        // The memory belongs to a persona; chats without one have none.
        if chat.personaID != nil { chat.memory = newChatMemory }
        // With Kapitsa the chat runs in the context Kapitsa was started with; back in LM Studio it takes the loaded one.
        chat.contextLength = provider.loadsModels ? newChatContextLength : nil
        return chat
    }

    /// The choices went with a chat; the next one starts without them.
    func clearNewChatOptions() {
        newChatColor = nil
        newChatTools = defaultChatTools
        newChatAnswerStyle = defaultAnswerStyle
        newChatLinks = []
        newChatSkillIDs = []
        newChatPersonaID = nil
        newChatFolderID = nil
    }

    /// Adds the question to a chat (the main window's or the mini chat's) and lets the model answer it. With an
    /// `origin` the person typed it at that input: the question shows at once, the answer passes the gate
    /// (`submitAI`), and if the person cancels there, the question goes back into the input.
    func ask(_ text: String, images: [ImageAttachment], documents: [DocumentAttachment] = [], in chatID: Chat.ID, model modelId: String,
             spoken: Bool = false, grounding: GroundingLevel? = nil, from origin: AIOrigin? = nil) {
        guard let index = index(of: chatID) else { return }
        // The chat model has priority; outline and suggestions are rebuilt once the answer is complete.
        outlineTasks[chatID]?.cancel()
        followUpTasks[chatID]?.cancel()
        var question = ChatMessage(role: .user, content: text, images: images.isEmpty ? nil : images, documents: documents.isEmpty ? nil : documents)
        question.grounding = grounding
        let asked = question
        chats[index].messages.append(question)
        chats[index].modelId = modelId
        chats[index].updatedAt = Date()
        chats.sort { $0.updatedAt > $1.updatedAt }
        if let index = self.index(of: chatID) { store.save(chats[index]) }

        guard let origin else {
            generate(in: chatID, spoken: spoken)
            return
        }
        gateChat(chatID, origin: origin, text: text, refused: { [weak self] in
            self?.withdrawQuestion(asked, from: chatID, origin: origin)
        }) { [weak self] in
            // Meanwhile the person may have asked again in this chat (it goes with this answer) or stopped waiting.
            guard let self, !self.isGenerating(chatID), self.chat(chatID)?.messages.last?.role == .user else { return }
            self.generate(in: chatID, spoken: spoken)
        }
    }

    /// The model's work in a chat that the person asked for at `origin`, through the gate: while agents work, the
    /// person decides whether it waits. While an answer of the chat waits, a further question goes with it.
    func gateChat(_ chatID: Chat.ID, origin: AIOrigin, text: String, title: String? = nil, refused: (@MainActor () -> Void)? = nil,
                  run: @escaping @MainActor () -> Void) {
        guard !aiActivity.isWaiting(chat: chatID) else { return }
        let name = chat(chatID)?.title.trimmingCharacters(in: .whitespaces) ?? ""
        let window: AIWindow = switch origin {
        case .miniChat: .miniChat
        case .quickBar: .quickBar
        default: .main
        }
        // The question itself says best what the person wants; a chat named after its first question would read twice.
        let fallback = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (name.isEmpty ? "Chat-Antwort" : "Antwort in „\(name)“") : Self.shortTitle(text)
        let input = AIInput(text: text, title: title ?? fallback, symbol: "bubble.left.and.bubble.right",
                            origin: origin, chatID: chatID, window: window)
        submitAI(input, refused: refused) { _ in run() }
    }

    /// The person cancelled at the gate: the question leaves the chat (a chat it began goes with it) and goes back
    /// into the input it came from, attachments included.
    private func withdrawQuestion(_ question: ChatMessage, from chatID: Chat.ID, origin: AIOrigin) {
        guard let index = index(of: chatID), chats[index].messages.last?.id == question.id else { return }
        chats[index].messages.removeLast()
        let isEmpty = chats[index].messages.isEmpty
        switch origin {
        case .miniChat:
            if miniChat.draft.isEmpty {
                miniChat.draft = question.content
                miniChat.images = question.images ?? []
                miniChat.documents = question.documents ?? []
            }
        case .quickBar:
            if quickBar.draft.isEmpty { quickBar.draft = question.content }
        default:
            // Into the composer that shows the chat, or the new chat's when the chat goes; before the chat goes, so
            // its attachments count as used.
            if selectedChatID == chatID {
                let key = isEmpty ? newChatDraftKey : chatID
                if (drafts[key] ?? "").isEmpty {
                    drafts[key] = question.content
                    draftImageLists[key] = question.images
                    draftDocumentLists[key] = question.documents
                    draftGroundings[key] = question.grounding
                }
            }
        }
        if isEmpty { deleteChat(chatID) } else { store.save(chats[index]) }
    }

    /// Puts a chat that was started outside the main window (in the mini chat) at the top of the list.
    func insert(_ chat: Chat) {
        chats.insert(chat, at: 0)
    }

    /// A chat an action made: it is saved right away and not opened, so an agent doesn't take the screen.
    func addChatFromAction(_ chat: Chat) {
        guard index(of: chat.id) == nil else { return }
        chats.insert(chat, at: 0)
        store.save(chat)
    }

    func stop() {
        guard let selectedChatID else { return }
        stopGeneration(in: selectedChatID)
    }

    func stopGeneration(in chatID: Chat.ID) {
        generationTasks[chatID]?.cancel()
    }

    func regenerate() {
        guard let id = selectedChatID else { return }
        regenerate(id, from: .chat)
    }

    /// A new answer the person asked for at `origin` (the button under the answer): through the gate.
    func regenerate(_ id: Chat.ID, from origin: AIOrigin) {
        guard !isGenerating(id), let chat = chat(id) else { return }
        let name = chat.title.trimmingCharacters(in: .whitespaces)
        gateChat(id, origin: origin, text: chat.messages.last { $0.role == .user }?.content ?? "",
                 title: name.isEmpty ? "Neue Antwort" : "Neue Antwort in „\(name)“") { [weak self] in
            self?.regenerate(id)
        }
    }

    func regenerate(_ id: Chat.ID) {
        guard !isGenerating(id), let index = index(of: id) else { return }
        if chats[index].messages.last?.role == .assistant {
            let removed = chats[index].messages.removeLast()
            chats[index].bookmarks?.removeAll { $0.target.messageID == removed.id }
        }
        guard chats[index].messages.last?.role == .user else { return }
        if chats[index].modelId == nil { chats[index].modelId = preferredModelId }
        outlineTasks[id]?.cancel()
        generate(in: id)
    }

    func generate(in chatID: Chat.ID, spoken: Bool = false) {
        guard let client, let index = index(of: chatID),
              let modelId = self.modelId(for: chats[index]) else { return }
        // A chat with finance results stays on this Mac, also when it was begun with a local source.
        if let refusal = financeRefusal(for: chats[index], client: client) {
            var refused = ChatMessage(role: .assistant, content: "", model: modelId)
            refused.error = refusal
            chats[index].messages.append(refused)
            store.save(chats[index])
            return
        }

        let model = models.first { $0.id == modelId }
        // A chat with a chosen context length needs the model loaded with exactly that length. Kapitsa keeps the
        // context it was started with; there the choice only sets the budget.
        let wantedContext = chats[index].contextLength
        // Plain OpenAI-compatible servers (no state reported) can't be reloaded.
        let canReload = client.provider.loadsModels && (model.map { $0.state != nil } ?? true)
        let reloadContext = wantedContext.flatMap { canReload && $0 != model?.loadedContextLength ? $0 : nil }
        let canCallTools = model?.acceptsTools == true
        let sources: WebTools.Sources = canCallTools ? lookupSources(of: chats[index]) : []
        // A persona with files may look into them whenever it needs to.
        // Documents too long for the chat come along with the same tools.
        let fileTools = canCallTools ? PersonaFileTools(persona: persona(of: chats[index]), documents: shortenedDocuments(of: chats[index])) : nil
        // A turn that an action started runs without action tools (see `startTurn` in ChatActions).
        let actionTools = canCallTools && !chatsBeingAskedByActions.contains(chatID)
            ? actionRegistry.flatMap { ChatActionTools(registry: $0, chat: chats[index], linked: linkedItems(of: chats[index]), isRemote: client.provider.sendsDataAway) } : nil
        if actionTools != nil {
            prepareActionRun(for: chats[index])
            // The registry shuts FinanceStudio for this run as long as this answer goes to CometAPI, also if the
            // source is switched while it is being written.
            actionRegistry?.runState(id: chatID.uuidString, channel: .chat).modelIsRemote = client.provider.sendsDataAway
        }
        let lookupTools = WebTools.definitions(for: sources) + (fileTools?.definitions ?? [])
        let maxRounds = actionTools == nil ? WebTools.maxRounds : ChatActionTools.maxRounds
        let maxCalls = actionTools == nil ? WebTools.maxCallsPerRound : ChatActionTools.maxCallsPerRound
        // The strong memory sorts the question first; the moments it recalls go with the question (see
        // `ChatPayloadBuilder` for why not into the system prompt).
        let thalamusJob = thalamusJob(for: chats[index], model: modelId)
        // Kapitsa switches thinking per request. In LM Studio, Gemma 4 thinks only with its token at the very start of
        // the system prompt; Qwen 3.5 always thinks there.
        let grounding = chats[index].messages.last?.role == .user ? chats[index].messages.last?.grounding : nil
        let thinking = chats[index].thinking == true || grounding?.thinks == true
        let chat = chats[index]
        let history = chats[index].messages.filter { $0.error == nil && $0.hasContent }.map { message in
            var entry = ChatPayloadMessage(role: message.role.rawValue, content: modelContent(of: message, in: chat, toolsAvailable: canCallTools))
            if message.role == .user, let images = message.images {
                entry.images = images.compactMap(AttachmentStore.dataURL)
            }
            return entry
        }
        let payload = ChatPayloadBuilder.messages(
            system: systemPrompt(for: chats[index]),
            hints: [sources.isEmpty ? nil : WebTools.systemHint(for: sources), fileTools?.systemHint, actionTools?.systemHint].compactMap { $0 },
            thinkToken: thinking && !client.provider.switchesThinking && (model ?? LMModel(id: modelId)).thinksOnThinkToken,
            history: history
        )
        // The answer will be read aloud: short, spoken sentences without Markdown.
        let spokenNote = spoken ? [ConversationSession.systemHint] : []
        let styleNote = chat.answerStyle?.note(isSpoken: spoken)

        // Search results must leave room for the chat and the answer (roughly 3–4 characters per token).
        let contextTokens = contextLength(of: chats[index])
        let resultLimit = min(12_000, max(3_000, contextTokens / 2))
        var resultBudget = max(6_000, contextTokens * 4 / 3)

        let assistant = ChatMessage(role: .assistant, content: "", model: modelId)
        let messageID = assistant.id
        chats[index].messages.append(assistant)
        if actionTools != nil { actionRegistry?.runState(id: chatID.uuidString, channel: .chat).currentTurn = messageID }
        let live = LiveAnswer()
        liveAnswers[messageID] = live
        streamingMessageIDs[chatID] = messageID

        let temperature = useCustomTemperature ? temperature : nil
        let readerFallback = webReaderFallback

        // The answer is an agent of its own: the stop button and the agents' trash both stop it.
        let chatName = chats[index].title.trimmingCharacters(in: .whitespaces)
        generationTasks[chatID] = aiTask(chatName.isEmpty ? "Chat-Antwort" : "Antwort in „\(chatName)“", symbol: "bubble.left.and.bubble.right",
                                         stop: { [weak self] in self?.stopGeneration(in: chatID) },
                                         open: { [weak self] in self?.selectChat(chatID) }) { [weak self] in
            var conversation = payload
            // In AUTO the model can fetch further modules while it works; the next round then has their tools.
            var actionTools = actionTools
            var offeredTools = lookupTools + (actionTools?.definitions ?? [])
            let started = Date()
            var firstToken: Date?
            // Text of finished rounds; a round ends when the model calls tools.
            var earlierContent = ""
            var earlierReasoning = ""
            // The round that is streaming right now.
            var raw = ""
            var reasoningField = ""
            var roundStart: Date?
            var roundFirstContent: Date?
            var roundEvents = 0
            var roundCompletion: Int?
            var promptTokens: Int?
            // Only the first request's: whether the chat's beginning was still cached decides the wait.
            var cachedPromptTokens: Int?
            var sawUsage = false
            var completionTokens = 0
            var timedTokens = 0
            var streamingSeconds = 0.0
            var reasoningSeconds = 0.0
            var reportedModel: String?
            var failure: String?

            // Shows the accumulated stream in the answer; `StreamRound` calls it at most ~20×/s.
            @MainActor func flush() {
                let parts = ThinkingSplitter.split(raw)
                if roundFirstContent == nil, !parts.content.isEmpty { roundFirstContent = Date() }
                let content = Self.joined(earlierContent, parts.content)
                let reasoning = Self.joined(earlierReasoning, reasoningField + parts.reasoning)
                live.content = content
                live.reasoning = reasoning
                if spoken {
                    self?.conversation?.answerChanged(messageID, content: content, isThinking: content.isEmpty && !reasoning.isEmpty)
                }
            }

            /// Books the round's text and timing and starts a fresh one. Returns the round's answer text.
            @MainActor func closeRound() -> String {
                flush()
                let end = Date()
                let parts = ThinkingSplitter.split(raw)
                let tokens = roundCompletion ?? roundEvents
                completionTokens += tokens
                if let roundStart {
                    if firstToken == nil { firstToken = roundStart }
                    streamingSeconds += end.timeIntervalSince(roundStart)
                    timedTokens += tokens
                    if !(reasoningField + parts.reasoning).isEmpty {
                        reasoningSeconds += (roundFirstContent ?? end).timeIntervalSince(roundStart)
                    }
                }
                earlierContent = Self.joined(earlierContent, parts.content)
                earlierReasoning = Self.joined(earlierReasoning, reasoningField + parts.reasoning)
                let (content, reasoning) = (earlierContent, earlierReasoning)
                self?.updateMessage(chatID, messageID) { message in
                    message.content = content
                    message.reasoning = reasoning.isEmpty ? nil : reasoning
                }
                raw = ""
                reasoningField = ""
                roundStart = nil
                roundFirstContent = nil
                roundEvents = 0
                roundCompletion = nil
                return parts.content
            }

            do {
                if let reloadContext {
                    try await self?.loadModel(modelId, contextLength: reloadContext)
                }
                var notes = spokenNote
                if let thalamusJob, let recall = await self?.runThalamus(thalamusJob, answerID: messageID) {
                    notes.insert(recall, at: 0)
                }
                // Looked up by the app before the model begins; what it brings takes its share of the room for results.
                if let grounding, let found = await self?.runGrounding(grounding, chatID: chatID, messageID: messageID, model: modelId, budget: resultBudget * 4 / 5) {
                    notes.append(found)
                    resultBudget -= found.count
                }
                // Last, so nothing stands between it and the question: what comes last weighs most with small models.
                if let styleNote { notes.append(styleNote) }
                conversation = ChatPayloadBuilder.adding(notes: notes, toNewestOf: conversation)
                try Task.checkCancellation()
                for round in 0... {
                    // The last round goes without tools, so the model answers with what it found so far.
                    let offered = round < maxRounds && !offeredTools.isEmpty ? offeredTools : nil
                    let stream = client.streamChat(
                        model: modelId, messages: conversation, temperature: temperature, tools: offered, thinking: thinking
                    )
                    @MainActor func take(_ round: StreamRound) {
                        raw = round.raw
                        reasoningField = round.reasoning
                        roundStart = round.start
                        roundEvents = round.events
                        if let answering = round.model, answering != reportedModel {
                            reportedModel = answering
                            self?.updateMessage(chatID, messageID) { $0.model = answering }
                        }
                    }
                    let outcome = await StreamRound.read(stream) { round in
                        take(round)
                        flush()
                    }
                    let round = outcome.round
                    take(round)
                    if round.sawUsage {
                        promptTokens = round.promptTokens
                        roundCompletion = round.completionTokens
                        if !sawUsage {
                            sawUsage = true
                            cachedPromptTokens = round.cachedPromptTokens
                        }
                    }
                    let calls = round.toolCalls
                    if let error = outcome.error { throw error }

                    let roundText = closeRound()
                    if offered == nil, !offeredTools.isEmpty {
                        // Out of rounds: drop a call written as text and say how to go on.
                        let notice = WebTools.limitNotice(rounds: maxRounds)
                        let kept: String
                        if let start = WebTools.leakedCallStart(in: earlierContent) {
                            kept = String(earlierContent[..<start]).trimmingCharacters(in: .whitespacesAndNewlines)
                        } else {
                            kept = earlierContent
                        }
                        earlierContent = Self.joined(kept, notice)
                        let content = earlierContent
                        self?.updateMessage(chatID, messageID) { $0.content = content }
                    }
                    guard offered != nil, !calls.isEmpty else { break }

                    // Every call needs an answer, otherwise the chat template rejects the conversation.
                    conversation.append(ChatPayloadMessage(role: "assistant", content: roundText, toolCalls: calls))
                    for (position, call) in calls.enumerated() {
                        try Task.checkCancellation()
                        let output: String
                        if position >= maxCalls {
                            output = WebTools.skippedOutput
                        } else if resultBudget < 800 {
                            output = WebTools.budgetExhaustedOutput
                        } else if let loaded = actionTools?.loadingModule(for: call) {
                            output = loaded.answer
                            if let more = loaded.tools {
                                actionTools = more
                                offeredTools = lookupTools + more.definitions
                            }
                        } else {
                            output = await self?.runTool(
                                call, chatID: chatID, messageID: messageID, sources: sources, fileTools: fileTools, actionTools: actionTools,
                                offered: offeredTools, limit: min(resultLimit, resultBudget), readerFallback: readerFallback
                            ) ?? ""
                            resultBudget -= output.count
                        }
                        conversation.append(ChatPayloadMessage(role: "tool", content: output, toolCallID: call.id))
                    }
                    try Task.checkCancellation()
                }
            } catch {
                _ = closeRound()
                if !Task.isCancelled && !(error is CancellationError) {
                    failure = error.localizedDescription
                }
            }

            let cancelled = Task.isCancelled
            self?.updateMessage(chatID, messageID) { message in
                if let firstToken {
                    var stats = GenerationStats()
                    stats.promptTokens = promptTokens
                    stats.cachedPromptTokens = cachedPromptTokens
                    stats.completionTokens = completionTokens
                    stats.timeToFirstToken = firstToken.timeIntervalSince(started)
                    if streamingSeconds > 0.05 { stats.tokensPerSecond = Double(timedTokens) / streamingSeconds }
                    if message.reasoning != nil { stats.reasoningSeconds = reasoningSeconds }
                    message.stats = stats
                }
                message.error = failure
                if cancelled { message.stopped = true }
                if message.thalamus?.status == .running {
                    message.thalamus?.status = .failed
                    message.thalamus?.error = "Abgebrochen"
                }
                // A step still running was interrupted by the stop button.
                if let steps = message.toolSteps, steps.contains(where: { $0.status == .running }) {
                    message.toolSteps = steps.map { step in
                        guard step.status == .running else { return step }
                        var interrupted = step
                        interrupted.status = .failed
                        interrupted.error = "Abgebrochen"
                        return interrupted
                    }
                }
            }
            self?.finishGeneration(chatID, answerID: messageID, completed: !cancelled && failure == nil)
        }
    }

    /// Shows a tool call as a step of the answer, runs it and returns the text for the model.
    private func runTool(
        _ call: ToolCall, chatID: Chat.ID, messageID: ChatMessage.ID, sources: WebTools.Sources, fileTools: PersonaFileTools?,
        actionTools: ChatActionTools?, offered: [ToolDefinition], limit: Int, readerFallback: Bool
    ) async -> String {
        if let actionTools, let action = actionTools.action(forTool: call.function.name) {
            let running = ToolStep(kind: .action, argument: action.id)
            updateMessage(chatID, messageID) { $0.toolSteps = ($0.toolSteps ?? []) + [running] }
            var (finished, output) = await actionTools.execute(call, action: action, app: self, limit: limit)
            finished.id = running.id
            updateMessage(chatID, messageID) { message in
                if let position = message.toolSteps?.firstIndex(where: { $0.id == running.id }) { message.toolSteps?[position] = finished }
            }
            return output
        }
        let fileStep = fileTools?.step(for: call)
        guard let step = fileStep ?? WebTools.step(for: call, allowed: sources) else {
            return WebTools.unknownToolOutput(call, available: offered)
        }
        let run = actionTools == nil ? nil : actionRegistry?.runState(id: chatID.uuidString, channel: .chat)
        if let refusal = await webToolRefusal(for: step, messages: index(of: chatID).map { chats[$0].messages } ?? [], runHasSensitive: run?.hasReadSensitive == true) {
            var refused = step
            refused.status = .failed
            refused.error = "Nicht erlaubt"
            updateMessage(chatID, messageID) { $0.toolSteps = ($0.toolSteps ?? []) + [refused] }
            return refusal
        }
        updateMessage(chatID, messageID) { $0.toolSteps = ($0.toolSteps ?? []) + [step] }
        let (finished, output) = if let fileTools, fileStep != nil {
            await fileTools.execute(step, limit: limit)
        } else {
            await WebTools.execute(step, limit: limit, readerFallback: readerFallback)
        }
        updateMessage(chatID, messageID) { message in
            if let position = message.toolSteps?.firstIndex(where: { $0.id == step.id }) {
                message.toolSteps?[position] = finished
            }
        }
        // In a chat with action tools, what the lookups bring counts for the safety rule, and a foreign text is framed.
        guard let run else { return output }
        if finished.status == .done {
            if finished.kind.isFile { run.markSensitive() } else { run.markUntrusted() }
        }
        return finished.kind.isFile ? output : ForeignFrame.wrap(output)
    }

    /// Applies `WebToolGuard` to a step in a chat with these messages. Returns the text for the model when the step may not run.
    func webToolRefusal(for step: ToolStep, messages: [ChatMessage], runHasSensitive: Bool = false) async -> String? {
        var evidence = WebToolGuard.ChatEvidence(messages: messages)
        if runHasSensitive { evidence.hasReadPersonaFiles = true }
        switch WebToolGuard.verdict(for: step, evidence: evidence) {
        case .allowed:
            return nil
        case .denied(let text):
            return text
        case .needsConsent(let request):
            if await toolConsent(request) { return nil }
            return "Nicht ausgeführt: Die Person hat „\(request.action)“ nicht erlaubt. Antworte mit dem, was du hast."
        }
    }

    /// Asks the person whether a tool call may reach the outside. They see the unabridged address or search terms.
    static func askForToolConsent(_ request: ToolConsentRequest) async -> Bool {
        let alert = NSAlert()
        alert.messageText = "\(request.action) erlauben?"
        alert.informativeText = "\(request.detail)\n\n\(request.reason)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Nicht erlauben")
        alert.addButton(withTitle: "Erlauben")
        return alert.runModal() == .alertSecondButtonReturn
    }

    private nonisolated static func joined(_ first: String, _ second: String) -> String {
        if first.isEmpty { return second }
        if second.isEmpty { return first }
        return first + "\n\n" + second
    }

    // MARK: Branches & editing

    /// Copies the chat up to and including this message into a new chat and opens it. The original stays as it is.
    /// A branch of the mini chat opens in the mini chat, one of the search bar in the search bar.
    func branchChat(at messageID: ChatMessage.ID, inMiniChat: Bool = false, inQuickBar: Bool = false) {
        let source = inQuickBar ? currentQuickBarChat : inMiniChat ? currentMiniChat : selectedChat
        guard let source, streamingMessageIDs[source.id] != messageID,
              let position = source.messages.firstIndex(where: { $0.id == messageID }) else { return }
        let branch = makeBranch(of: source, keeping: position + 1, from: messageID, editedQuestion: false)
        guard inMiniChat || inQuickBar else { return open(branch) }
        chats.insert(branch, at: 0)
        store.save(branch)
        if inQuickBar { quickBar.chatID = branch.id } else { miniChat.chatID = branch.id }
    }

    func startEditing(_ messageID: ChatMessage.ID) {
        guard message(messageID)?.role == .user else { return }
        editingMessageID = messageID
    }

    func cancelEditing() {
        editingMessageID = nil
    }

    /// Asks the edited question in a new branch: the messages before it are copied, the original chat stays as it is.
    func submitEdit(of messageID: ChatMessage.ID, text: String, images: [ImageAttachment], documents: [DocumentAttachment] = []) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !images.isEmpty || !documents.isEmpty, let source = selectedChat,
              let position = source.messages.firstIndex(where: { $0.id == messageID }) else { return }
        var chat = makeBranch(of: source, keeping: position, from: messageID, editedQuestion: true)
        // The first question names the chat, unless the user chose the title.
        if position == 0 && !source.isTitleCustom { chat.title = Self.title(for: text) }
        var question = ChatMessage(role: .user, content: text, images: images.isEmpty ? nil : images, documents: documents.isEmpty ? nil : documents)
        // The same question, put better: it is looked up as before.
        question.grounding = source.messages[position].grounding
        chat.messages.append(question)
        open(chat)
        // Cancelled at the gate, the branch goes again and the chat it came from shows.
        let branchID = chat.id, sourceID = source.id
        gateChat(branchID, origin: .chat, text: text, refused: { [weak self] in
            guard let self, self.chat(branchID)?.messages.last?.role == .user else { return }
            self.deleteChat(branchID)
            self.selectChat(sourceID)
        }) { [weak self] in
            guard let self, !self.isGenerating(branchID), self.chat(branchID)?.messages.last?.role == .user else { return }
            self.generate(in: branchID)
        }
    }

    /// Opens the chat a branch was made from, at the message it branched off.
    func openBranchSource(_ branch: ChatBranch) {
        guard index(of: branch.sourceChatID) != nil else { return }
        selectChat(branch.sourceChatID)
        Task {
            // The other chat's message list has to be on screen before it can scroll.
            try? await Task.sleep(for: .milliseconds(250))
            guard selectedChatID == branch.sourceChatID else { return }
            jump(to: OutlineTarget(messageID: branch.sourceMessageID, block: nil))
        }
    }

    func chatTitle(_ id: Chat.ID) -> String? {
        chat(id)?.title
    }

    /// A new chat with the first `count` messages of `source`. Messages get new IDs, so bookmarks are carried over
    /// with them; the table of contents is rebuilt for the branch.
    func makeBranch(of source: Chat, keeping count: Int, from messageID: ChatMessage.ID, editedQuestion: Bool) -> Chat {
        var newIDs: [ChatMessage.ID: ChatMessage.ID] = [:]
        let messages = source.messages.prefix(count).map { message in
            var copy = message
            copy.id = UUID()
            newIDs[message.id] = copy.id
            return copy
        }
        var chat = Chat(title: source.title, modelId: source.modelId ?? preferredModelId, messages: messages)
        chat.hasCustomTitle = source.isTitleCustom
        chat.webSearch = source.webSearch
        chat.wikipediaSearch = source.wikipediaSearch
        chat.actionGroups = source.actionGroups
        chat.actionApproval = source.actionApproval
        chat.actionMode = source.actionMode
        chat.actionRights = source.actionRights
        chat.answerStyle = source.answerStyle
        chat.links = source.links
        chat.color = source.color
        chat.thinking = source.thinking
        chat.folderID = source.folderID
        chat.skillIDs = source.skillIDs
        chat.personaID = source.personaID
        chat.memory = source.memory
        chat.contextLength = source.contextLength
        let bookmarks = (source.bookmarks ?? []).compactMap { bookmark -> Bookmark? in
            guard let newID = newIDs[bookmark.target.messageID] else { return nil }
            var copy = bookmark
            copy.id = UUID()
            copy.target.messageID = newID
            return copy
        }
        chat.bookmarks = bookmarks.isEmpty ? nil : bookmarks
        chat.branch = ChatBranch(
            sourceChatID: source.id,
            sourceTitle: source.title,
            sourceMessageID: messageID,
            lastCopiedMessageID: messages.last?.id,
            editedQuestion: editedQuestion ? true : nil
        )
        return chat
    }

    func open(_ chat: Chat) {
        chats.insert(chat, at: 0)
        store.save(chat)
        selectChat(chat.id)
    }

    static func title(for text: String) -> String {
        text.isEmpty ? "Bild" : Chat.makeTitle(from: text)
    }

    // MARK: Images

    /// Reads and scales pictures for a message. Files that are not pictures end up as a notice under the composer.
    func importImages(_ sources: [AttachmentStore.Source]) async -> [ImageAttachment] {
        var imported: [ImageAttachment] = []
        for source in sources {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try AttachmentStore.importImage(source) }
            }.value
            switch result {
            case .success(let attachment): imported.append(attachment)
            case .failure(let error): showNotice(error.localizedDescription)
            }
        }
        return imported
    }

    /// Adds pictures to the composer of the chat that is open now.
    func attachImages(_ sources: [AttachmentStore.Source]) {
        let key = selectedChatID ?? newChatDraftKey
        draftImports[key, default: 0] += sources.count
        Task {
            let images = await importImages(sources)
            draftImports[key, default: 0] -= sources.count
            draftImageLists[key, default: []] += images
        }
    }

    func removeDraftImage(_ id: ImageAttachment.ID) {
        draftImages.removeAll { $0.id == id }
    }

    /// Pictures for the main window's composer, or for the mini chat's.
    func chooseImages(forMiniChat: Bool = false) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Anhängen"
        panel.message = "Bilder für die nächste Nachricht auswählen"
        Task {
            let chosen: Bool
            if let window = NSApp.keyWindow ?? NSApp.mainWindow {
                chosen = await panel.beginSheetModal(for: window) == .OK
            } else {
                chosen = panel.runModal() == .OK
            }
            guard chosen else { return }
            let sources: [AttachmentStore.Source] = panel.urls.map { .file($0) }
            if forMiniChat { attachMiniChatImages(sources) } else { attachImages(sources) }
        }
    }

    /// Deletes picture files that no chat and no draft refers to any more.
    private func removeUnusedAttachments() {
        var used = Set(chats.flatMap { $0.messages.flatMap { ($0.images ?? []).map(\.fileName) } })
        used.formUnion(draftImageLists.values.flatMap { $0.map(\.fileName) })
        used.formUnion(miniChat.images.map(\.fileName))
        used.formUnion(chats.flatMap { $0.messages.flatMap { ($0.documents ?? []).flatMap(DocumentStore.fileNames(of:)) } })
        used.formUnion(draftDocumentLists.values.flatMap { $0.flatMap(DocumentStore.fileNames(of:)) })
        used.formUnion(miniChat.documents.flatMap(DocumentStore.fileNames(of:)))
        Task.detached(priority: .utility) { AttachmentStore.removeUnused(keeping: used) }
    }

    // MARK: Copy & export

    func setMessageFrame(_ frame: CGRect, for messageID: ChatMessage.ID) {
        messageFrames[messageID] = frame
    }

    func setMessageViewport(_ frame: CGRect) {
        messageViewport = frame
    }

    /// The message of the selected chat at `point`, if the point lies in the visible part of the message list.
    func messageID(at point: CGPoint) -> ChatMessage.ID? {
        // The skill library and the studios replace the message list; its last frames are stale then, and a
        // right-click into a document must open the document's menu, not the chat's.
        guard sidebarMode == .chats, activeApplication == nil,
              messageViewport.contains(point), let chat = selectedChat else { return nil }
        return chat.messages.first { message in
            message.hasContent && messageFrames[message.id]?.contains(point) == true
        }?.id
    }

    func message(_ messageID: ChatMessage.ID) -> ChatMessage? {
        chat(holding: messageID)?.messages.first { $0.id == messageID }
    }

    /// The chat a message on screen belongs to: the main window's, or the mini chat's.
    func chat(holding messageID: ChatMessage.ID) -> Chat? {
        [selectedChat, miniChat.chatID.flatMap { chat($0) }].compactMap { $0 }.first { $0.messages.contains { $0.id == messageID } }
    }

    func copyAnswer(_ messageID: ChatMessage.ID) {
        guard let message = selectedChat?.messages.first(where: { $0.id == messageID }) else { return }
        copyToPasteboard(message.content)
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// The whole chat as Markdown, with a speaker label before every message.
    func transcript(of chat: Chat) -> String {
        let personaName = persona(of: chat)?.displayName
        return chat.messages
            .filter { $0.hasContent && $0.role != .system }
            .map { message in
                let speaker = message.role == .user ? "Du" : (personaName ?? LaTeXWriter.speakerName(forModel: message.model))
                let images = message.images?.count ?? 0
                let note = images == 0 ? nil : (images == 1 ? "[Bild]" : "[\(images) Bilder]")
                let text = [note, message.content.isEmpty ? nil : message.content].compactMap { $0 }.joined(separator: "\n\n")
                return "**\(speaker):**\n\n\(text)"
            }
            .joined(separator: "\n\n---\n\n")
    }

    func exportAnswer(_ messageID: ChatMessage.ID) {
        guard let chat = chat(holding: messageID), let message = chat.messages.first(where: { $0.id == messageID }),
              !message.content.isEmpty else { return }
        let label = pdfSpeakerLineEnabled
            ? LaTeXWriter.speakerLine(template: pdfSpeakerTemplate, model: message.model, name: persona(of: chat)?.displayName)
            : nil
        runExport(
            id: messageID,
            parts: [LaTeXWriter.Part(label: label, text: message.content)],
            fileName: "\(chat.title) – Antwort"
        )
    }

    func exportChat(withOutline: Bool) {
        guard let chat = selectedChat, !exportingIDs.contains(chat.id) else { return }
        guard withOutline else {
            runExport(id: chat.id, parts: exportParts(of: chat, outline: nil).parts, fileName: chat.title)
            return
        }

        // An outdated outline is rebuilt first, so the table of contents covers the whole chat.
        exportingIDs.insert(chat.id)
        Task {
            if OutlineBuilder.isOutdated(chat) {
                await refreshOutline(chat.id)?.value
            }
            exportingIDs.remove(chat.id)
            guard let current = self.chat(chat.id), let outline = current.outline else {
                exportError = outlineErrors[chat.id] ?? "Das Inhaltsverzeichnis konnte nicht erstellt werden."
                return
            }
            let export = exportParts(of: current, outline: outline)
            runExport(id: chat.id, parts: export.parts, outline: export.outline, fileName: "\(current.title) – mit Inhaltsverzeichnis")
        }
    }

    /// Message parts for the PDF; with an outline, every jump target gets a LaTeX label for the table of contents.
    func exportParts(of chat: Chat, outline: ChatOutline?) -> (parts: [LaTeXWriter.Part], outline: LaTeXWriter.Outline?) {
        var labels: [OutlineTarget: String] = [:]
        func label(for target: OutlineTarget) -> String {
            if let existing = labels[target] { return existing }
            let new = "llmd:\(labels.count + 1)"
            labels[target] = new
            return new
        }

        var latexOutline: LaTeXWriter.Outline?
        if let outline {
            var entries: [LaTeXWriter.OutlineEntry] = []
            for section in outline.sections {
                entries.append(.init(title: section.title, level: 0, label: label(for: section.target)))
                for item in section.items {
                    entries.append(.init(title: item.title, level: 1, label: label(for: item.target)))
                }
            }
            latexOutline = LaTeXWriter.Outline(summary: outline.summary, entries: entries)
        }

        let personaName = persona(of: chat)?.displayName
        let parts = chat.messages
            .filter { $0.hasContent && $0.role != .system }
            .map { message in
                var part = message.role == .user
                    ? LaTeXWriter.Part(label: "Du:", text: message.content, isPlainText: true)
                    : LaTeXWriter.Part(
                        label: LaTeXWriter.speakerLine(template: pdfSpeakerTemplate, model: message.model, name: personaName),
                        text: message.content
                    )
                part.images = (message.images ?? []).map(AttachmentStore.url(for:))
                part.anchor = labels[OutlineTarget(messageID: message.id, block: nil)]
                for (target, name) in labels where target.messageID == message.id {
                    if let block = target.block { part.blockAnchors[block] = name }
                }
                return part
            }
        return (parts, latexOutline)
    }

    private func runExport(id: UUID, parts: [LaTeXWriter.Part], outline: LaTeXWriter.Outline? = nil, fileName: String) {
        guard !exportingIDs.contains(id) else { return }
        guard let engine = LaTeXEngine.locate() else {
            exportError = PDFExportError.noEngine.localizedDescription
            return
        }
        exportingIDs.insert(id)
        let paper = pdfPaperSize
        Task {
            do {
                let pdf = try await engine.makePDF(parts: parts, outline: outline, paper: paper)
                exportingIDs.remove(id)
                guard let url = await askForDestination(fileName: fileName, type: .pdf) else { return }
                try pdf.write(to: url, options: .atomic)
                if pdfOpenAfterExport { NSWorkspace.shared.open(url) }
            } catch {
                exportingIDs.remove(id)
                exportError = error.localizedDescription
            }
        }
    }

    /// Asks where to save an export; the name is cleaned of characters a file name can't have.
    func askForDestination(fileName: String, type: UTType) async -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let cleaned = fileName
            .components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        panel.nameFieldStringValue = String((cleaned.isEmpty ? "Export" : cleaned).prefix(80)) + "." + (type.preferredFilenameExtension ?? "pdf")

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
        }
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: Outline

    /// The side panel is offered once there is something to show: an outline (or a chat long enough for one) or bookmarks.
    func showsSidePanel(for chat: Chat) -> Bool {
        chat.outline != nil || OutlineBuilder.isLongEnough(chat) || !(chat.bookmarks ?? []).isEmpty
    }

    var isOutlinePanelShown: Bool {
        isPanelShown && selectedChat.map(showsSidePanel) == true
    }

    func toggleOutlinePanel() {
        withAnimation(.smooth(duration: 0.28)) {
            if panelCollapsed {
                panelOverlay.toggle()
                if panelOverlay { sidebarOverlay = false }
            } else {
                outlinePanelVisible.toggle()
            }
        }
        // In Writer Studio the panel makes its own table of contents when it needs one.
        if isPanelShown, selectedDocumentID == nil, let id = selectedChatID { refreshOutlineIfNeeded(id) }
    }

    @discardableResult
    func refreshOutlineIfNeeded(_ chatID: Chat.ID) -> Task<Void, Never>? {
        guard let chat = chat(chatID), OutlineBuilder.isLongEnough(chat), OutlineBuilder.isOutdated(chat),
              outlineErrors[chatID] == nil else { return nil }
        return refreshOutline(chatID)
    }

    /// Asks the chat's model for a fresh outline. Returns the running task, e.g. to await it before an export.
    @discardableResult
    func refreshOutline(_ chatID: Chat.ID) -> Task<Void, Never>? {
        if let running = outlineTasks[chatID] { return running }
        guard !isGenerating(chatID), let client, let snapshot = chat(chatID),
              let model = modelId(for: snapshot), financeRefusal(for: snapshot, client: client) == nil else { return nil }

        outlineGeneratingIDs.insert(chatID)
        outlineErrors[chatID] = nil
        let request = OutlineBuilder.requestMessages(for: snapshot)
        let task = Task { [weak self] in
            do {
                let answer = try await client.complete(
                    model: model, messages: request, temperature: 0.1, maxTokens: 1_500,
                    jsonSchema: (OutlineBuilder.schemaName, OutlineBuilder.schema), purpose: "Inhaltsverzeichnis des Chats"
                )
                let outline = try OutlineBuilder.parse(answer, chat: snapshot, model: model)
                self?.storeOutline(outline, in: chatID)
            } catch {
                if !Task.isCancelled { self?.outlineErrors[chatID] = error.localizedDescription }
            }
            self?.outlineGeneratingIDs.remove(chatID)
            self?.outlineTasks[chatID] = nil
        }
        outlineTasks[chatID] = task
        return task
    }

    private func storeOutline(_ outline: ChatOutline, in chatID: Chat.ID) {
        guard let index = index(of: chatID) else { return }
        chats[index].outline = outline
        if !chats[index].isTitleCustom, let title = outline.title {
            chats[index].title = title
        }
        store.save(chats[index])
    }

    // MARK: Bookmarks

    /// The marked text if it belongs to this message; a selection left over in another message doesn't count.
    func selection(_ text: String?, in messageID: ChatMessage.ID) -> String? {
        guard let text, let message = message(messageID),
              BookmarkLocator.target(for: text, in: message) != nil else { return nil }
        return text
    }

    /// Bookmarks the marked passage of a message, or the whole message when nothing in it is marked.
    func addBookmark(selectedText: String?, near messageID: ChatMessage.ID) {
        guard let index = selectedIndex,
              let message = chats[index].messages.first(where: { $0.id == messageID }) else { return }
        let selection = selectedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let excerpt = selection.isEmpty ? message.content : selection
        let target = BookmarkLocator.target(for: selection, in: message) ?? OutlineTarget(messageID: messageID, block: nil)

        let bookmark = Bookmark(title: BookmarkLocator.title(from: excerpt), excerpt: String(excerpt.prefix(500)), target: target)
        chats[index].bookmarks = (chats[index].bookmarks ?? []) + [bookmark]
        store.save(chats[index])

        sidePanelTab = .bookmarks
        revealSidePanel()
        recentBookmarkID = bookmark.id
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if recentBookmarkID == bookmark.id { recentBookmarkID = nil }
        }
    }

    func renameBookmark(_ id: Bookmark.ID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = selectedIndex,
              let position = chats[index].bookmarks?.firstIndex(where: { $0.id == id }) else { return }
        chats[index].bookmarks?[position].title = trimmed
        store.save(chats[index])
    }

    func deleteBookmark(_ id: Bookmark.ID) {
        guard let index = selectedIndex else { return }
        chats[index].bookmarks?.removeAll { $0.id == id }
        store.save(chats[index])
    }

    /// Scrolls the message list to `target` and highlights it briefly.
    func jump(to target: OutlineTarget) {
        scrollRequest = ScrollRequest(target: target)
        highlightedTarget = target
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            if highlightedTarget == target { highlightedTarget = nil }
        }
    }

    func chat(_ id: Chat.ID) -> Chat? {
        index(of: id).map { chats[$0] }
    }

    /// Changes a chat and saves it.
    func modifyChat(_ id: Chat.ID, _ change: (inout Chat) -> Void) {
        guard let index = index(of: id) else { return }
        change(&chats[index])
        store.save(chats[index])
    }

    private func message(_ messageID: ChatMessage.ID, in chatID: Chat.ID) -> ChatMessage? {
        chat(chatID)?.messages.last { $0.id == messageID }
    }

    func updateMessage(_ chatID: Chat.ID, _ messageID: ChatMessage.ID, _ change: (inout ChatMessage) -> Void) {
        guard let chatIndex = index(of: chatID),
              let messageIndex = chats[chatIndex].messages.lastIndex(where: { $0.id == messageID }) else { return }
        change(&chats[chatIndex].messages[messageIndex])
    }

    private func finishGeneration(_ chatID: Chat.ID, answerID: ChatMessage.ID, completed: Bool) {
        chatsBeingAskedByActions.remove(chatID)
        actionRegistry?.runState(id: chatID.uuidString, channel: .chat).currentTurn = nil
        streamingMessageIDs[chatID] = nil
        liveAnswers[answerID] = nil
        generationTasks[chatID] = nil
        if let index = index(of: chatID) { store.save(chats[index]) }
        outlineErrors[chatID] = nil
        if let answer = message(answerID, in: chatID) { conversation?.answerFinished(answer) }
        scheduleThalamusQuiet(chatID)
        // In a conversation the model's time goes to the next answer; the outline follows when it ends.
        guard conversation?.chatID != chatID else { return }
        // Follow-ups and the outline are agents of their own, not part of the answer that is ending now.
        AIJobHandle.$current.withValue(nil) { Task {
            // Suggestions first: they appear right under the answer the user is reading.
            if completed && suggestFollowUps { await generateFollowUps(chatID, answerID: answerID) }
            guard isPanelShown, !isGenerating(chatID) else { return }
            try? await Task.sleep(for: .milliseconds(500))
            refreshOutlineIfNeeded(chatID)
        } }
    }

    private func generateFollowUps(_ chatID: Chat.ID, answerID: ChatMessage.ID) async {
        guard let client, let snapshot = chat(chatID), financeRefusal(for: snapshot, client: client) == nil,
              let answer = snapshot.messages.first(where: { $0.id == answerID }), !answer.content.isEmpty,
              let model = answer.model ?? modelId(for: snapshot) else { return }
        let request = FollowUpBuilder.requestMessages(for: snapshot, answer: answer)
        let task = Task { [weak self] in
            guard let reply = try? await client.complete(
                model: model, messages: request, temperature: 0.5, maxTokens: 400,
                jsonSchema: (FollowUpBuilder.schemaName, FollowUpBuilder.schema), purpose: "Folgefragen vorschlagen"
            ), !Task.isCancelled else { return }
            let questions = FollowUpBuilder.parse(reply)
            guard !questions.isEmpty, let self else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.updateMessage(chatID, answerID) { $0.followUps = questions }
            }
            if let index = self.index(of: chatID) { self.store.save(self.chats[index]) }
        }
        followUpTasks[chatID] = task
        await task.value
        if followUpTasks[chatID] == task { followUpTasks[chatID] = nil }
    }

    private var selectedIndex: Int? { selectedChatID.flatMap(index(of:)) }

    private func index(of id: Chat.ID) -> Int? {
        chats.firstIndex { $0.id == id }
    }
}
