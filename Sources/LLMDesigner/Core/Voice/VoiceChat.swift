import Foundation

/// The voice chat with the agents: a small black window with the avatar, where the person speaks or types orders.
/// The orders go to the agents' terminal (`AgentConsole`) like typed ones, so the planner sees the same history;
/// what comes back, and what the agents started from here do, is spoken in the default voice and acted by the
/// avatar. Nothing of it is stored but the chosen personality and whether the window stays in front.
@MainActor
@Observable
final class VoiceChat {
    struct Line: Identifiable, Hashable {
        enum Kind: Hashable {
            /// What the person said or typed.
            case person
            /// What the avatar says.
            case avatar
            /// A plan step or a tool call of an agent, shown and not spoken.
            case action
            case error
        }

        let id = UUID()
        var kind: Kind
        var text: String
        var time = Date()
        /// Where a click on the line leads.
        var target: AgentSelection?
    }

    private static let pinnedKey = "voiceChatPinned"
    private static let personalityKey = "voiceChatPersonality"
    private static let silentKey = "voiceChatSilent"
    static let keptLines = 150
    /// How long an action stays on the avatar after the last tool call.
    static let activityHold: TimeInterval = 8
    static let bowDuration: TimeInterval = 1.6

    /// The window is open; the microphone and the voice only work then.
    var isOpen = false
    /// The window stays in front of all others, also those of other apps.
    var pinned: Bool {
        didSet { if pinned != oldValue { settings.set(pinned, forKey: Self.pinnedKey) } }
    }
    /// The avatar's voice is off: what it says only shows in the window. The microphone is not affected.
    var isSilent: Bool {
        didSet { if isSilent != oldValue { settings.set(isSilent, forKey: Self.silentKey) } }
    }
    var personalityID: String {
        didSet { if personalityID != oldValue { settings.set(personalityID, forKey: Self.personalityKey) } }
    }
    var personality: VoicePersonality { VoicePersonality.preset(personalityID) }
    var input = ""
    private(set) var lines: [Line] = []
    private(set) var emotion: VoiceEmotion?
    private(set) var emotionUntil = Date.distantPast
    private(set) var activity: VoiceActivity?
    private(set) var activityUntil = Date.distantPast
    /// Humble personalities bow when they get an order.
    private(set) var bowUntil = Date.distantPast
    /// Microphone, turn detection and voice; nil while the window is closed.
    var session: ConversationSession?
    /// The planner works on an order from here.
    var isPlanning = false
    /// A run started from here waits for the person's approval; the window shows the buttons.
    var questionRun: UUID?
    /// Changes when the input should take the focus.
    var focusToken = UUID()

    // What has been taken from the terminal and the runs.
    @ObservationIgnored var processed: Set<UUID> = []
    /// Orders sent from here that the terminal has not shown yet, oldest first. More than one when an order waits
    /// behind working agents and the person says the next.
    @ObservationIgnored var expectedOrders: [String] = []
    /// Orders that came while the planner still worked on the last one; they follow in turn.
    @ObservationIgnored var heldOrders: [String] = []
    /// The terminal's latest order came from here: its answers are spoken.
    @ObservationIgnored var followsConsole = false
    @ObservationIgnored var followedRuns: Set<UUID> = []
    @ObservationIgnored var seenLog: [UUID: Date] = [:]
    @ObservationIgnored private var sentences = 0
    /// Stand-in for the voice in tests: gets what would be spoken.
    @ObservationIgnored var speaker: ((String) -> Void)?

    @ObservationIgnored private let settings = AppLibrary.current.settings

    init() {
        pinned = settings.object(forKey: Self.pinnedKey) as? Bool ?? true
        isSilent = settings.object(forKey: Self.silentKey) as? Bool ?? false
        personalityID = settings.string(forKey: Self.personalityKey) ?? VoicePersonality.defaultID
    }

    func add(_ kind: Line.Kind, _ text: String, target: AgentSelection? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        lines.append(Line(kind: kind, text: text, target: target))
        if lines.count > Self.keptLines { lines.removeFirst(lines.count - Self.keptLines) }
    }

    func clear() {
        lines = []
    }

    func feel(_ emotion: VoiceEmotion, now: Date = Date()) {
        self.emotion = emotion
        emotionUntil = now.addingTimeInterval(emotion.duration)
    }

    func act(_ activity: VoiceActivity, now: Date = Date()) {
        self.activity = activity
        activityUntil = now.addingTimeInterval(Self.activityHold)
    }

    func stopActing() {
        activity = nil
        activityUntil = .distantPast
    }

    func bow(now: Date = Date()) {
        bowUntil = now.addingTimeInterval(Self.bowDuration)
    }

    func emotion(at date: Date) -> VoiceEmotion? { date < emotionUntil ? emotion : nil }
    func activity(at date: Date) -> VoiceActivity? { date < activityUntil ? activity : nil }
    func isBowing(at date: Date) -> Bool { date < bowUntil }

    /// Counts the avatar's sentences, so the personality varies its words.
    func nextSentence() -> Int {
        sentences += 1
        return sentences
    }
}
