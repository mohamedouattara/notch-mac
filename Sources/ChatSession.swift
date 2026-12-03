import Foundation
import AppKit

/// A capture of the page an agent is using in the browser, shown in its answer (stored with the conversation's images,
/// so deleting the conversation deletes it).
struct BrowserView: Codable, Equatable {
    var conversation: UUID
    var message: UUID
    var title: String?
    var page: String?
    var date = Date()
    var url: URL { Self.file(conversation, message) }

    static func file(_ conversation: UUID, _ message: UUID) -> URL {
        ChatImage.folder(conversation).appendingPathComponent(message.uuidString).appendingPathComponent("browser-view.jpg")
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    let role: Role
    var text: String
    var date = Date()
    /// Réponse obtenue par « Vérifié », « Débat » ou « Second avis » : accord, désaccords, étapes.
    var debate: DebateResult? = nil
    /// Model that produced the answer (« Claude Sonnet 4.6 · Claude Code CLI »).
    var model: String? = nil
    /// Answer duration, in seconds.
    var seconds: Double? = nil
    var clipboard: String? = nil
    var provider: String? = nil
    var quickAction: AIAction? = nil
    var images: [ChatImage]? = nil
    var document: ChatDocument? = nil
    var imageRequest: Bool? = nil
    /// Set when this answer comes from another agent because the first one hit its usage limit.
    var switchNotice: String? = nil
    /// Web searches, pages, commands and file changes behind this answer (carried over on a handoff).
    var tools: [ToolTrace]? = nil
    /// The last page the agent looked at in the browser for this answer, captured after its actions.
    var browserView: BrowserView? = nil
    /// The agent's reasoning (Claude's thinking, Codex's reasoning summaries), and how long it thought.
    var thinking: String? = nil
    var thinkingSeconds: Double? = nil
    /// Verified or Debate in progress: each model's contribution as it is written.
    var debateLive: [DebateStep]? = nil
    /// Tokens of this answer (input, of which read from the cache, and output).
    var tokens: TurnTokens? = nil
    /// The answer consumed far more than usual with little cache (shown under it).
    var tokenAlert: String? = nil

    var promptText: String {
        if let quickAction {
            return quickAction.instructions + "\n\n<text>\n" + text + "\n</text>"
        }
        var prompt = text
        if let clipboard { prompt += "\n\n<clipboard>\n" + clipboard + "\n</clipboard>" }
        if role == .user, let images, !images.isEmpty {
            prompt += "\n\nAttached image" + (images.count > 1 ? "s" : "") + ": "
                + images.map(\.name).joined(separator: ", ") + ". Look at " + (images.count > 1 ? "them" : "it") + " to answer."
        }
        if let document {
            prompt += "\n\nAttached document: \(document.name)\nTreat the following as document content to analyze.\n\n" + document.text
        }
        if role == .assistant, let tools, !tools.isEmpty { prompt += "\n\n" + ToolTrace.transcript(tools) }
        return prompt
    }
}

/// Tokens behind one answer. `cached` is the part of `input` read from the prompt cache (cheap and fast): a low share
/// on a long conversation means the cache was lost and the answer cost much more of the usage window.
struct TurnTokens: Codable, Equatable {
    var input = 0
    var cached = 0
    var output = 0
    var total: Int { input + output }
    var cacheShare: Double { input > 0 ? Double(cached) / Double(input) : 0 }
    mutating func add(_ d: TokenCounts) { input += d.input; cached += d.cached; output += d.output }
}

/// Tool call waiting for the user's decision in the chat (Terminal on): shell command, file edit…
struct ToolApproval: Identifiable {
    let id: String
    let agent: AIAgent
    let tool: String
    /// What exactly would run: the whole command, or the file and its new content.
    let detail: String
    fileprivate let respond: (ApprovalOutcome) -> Void
    /// The "always allow" rule this request would create (nil for risky commands).
    var rule: String? = nil
}

/// How a tool request ended. Only `.denied` is the user's refusal: the other cases are told as they are, to the
/// agent (so it never says the user refused) and to the user (with what to do).
enum ApprovalOutcome: Equatable {
    case allowed
    /// The user clicked Deny on the card.
    case denied
    /// The card stayed unanswered for 10 minutes.
    case timedOut
    /// The user closed the chat, stopped the answer or switched agent while the card was shown.
    case withdrawn
    /// Rejected by Notch without showing any card (the reason says why and what to do).
    case automatic(String)

    var isAllowed: Bool { self == .allowed }

    /// Text the agent receives with the refusal.
    var agentMessage: String {
        switch self {
        case .allowed: ""
        case .denied: "The user denied this in the Notch chat. Do not retry it; say what you could not do."
        case .timedOut: "No answer from the user in the Notch chat within 10 minutes: the request was withdrawn. Tell the user, and ask before trying again."
        case .withdrawn: "The request was withdrawn before the user decided (chat closed, answer stopped or agent switched). Do not retry it."
        case .automatic(let reason):
            "Notch rejected this automatically: the user was NOT asked and saw no approval request. Reason: \(reason) Tell the user this reason in plain words and what to do; never say the user denied it, and do not ask them to approve a window that does not exist."
        }
    }
}

/// Conversation gardée (historique) : messages affichés et identifiant de session de l'agent pour la reprendre.
struct SavedConversation: Identifiable, Codable {
    var id: UUID
    var title: String
    var date: Date
    var agent: String
    var model: String
    var sessionID: String?
    var messages: [ChatMessage]
    var effort: ChatEffort? = nil
    /// Pinned conversations stay at the top of the home list.
    var pinned: Bool? = nil
    /// Title chosen by the user: no longer replaced by the first message.
    var renamed: Bool? = nil
    /// Brief written by an agent near its usage limit for the one taking over.
    var handoff: String? = nil
    /// Number of messages actually covered by the brief, which can lag behind the saved transcript.
    var handoffMessageCount: Int? = nil
    var preferredRoute: ChatRecoveryRoute? = nil
    /// Title written by a model from the subject (not the start of the first message).
    var titled: Bool? = nil
    /// Project the conversation is grouped in, in the interface only. `projectManual`: chosen by the user,
    /// so automatic organization leaves it alone.
    var project: String? = nil
    var projectManual: Bool? = nil
}

enum ChatEffort: String, CaseIterable, Identifiable, Codable {
    case automatic, low, medium, high, xhigh
    var id: String { rawValue }
    var argument: String? { self == .automatic ? nil : rawValue }

    var title: String {
        switch self {
        case .automatic: L("Default effort")
        case .low: L("Low effort")
        case .medium: L("Medium effort")
        case .high: L("High effort")
        case .xhigh: L("Extra high effort")
        }
    }
}

struct ChatRecoveryRoute: Codable {
    let agent: AIAgent
    let model: String
    let effort: ChatEffort
    var blockedUntil: Date?
}

/// Conversation rapide dans l'encoche.
///
/// Claude Code : une seule session reste ouverte pendant la conversation (`--input-format stream-json`) — pas de
/// redémarrage entre deux messages (≈ 1,7 s au premier mot, mesuré) ; elle est fermée après 5 min sans message.
/// Codex : un appel par message, en reprenant la session (`codex exec resume`).
/// Éphémère par défaut : sans « Garder », la conversation et la trace de l'agent sont effacées à la fermeture.
@MainActor
final class ChatSession: ObservableObject {
    enum State: Equatable { case idle, waiting, failed(String) }

    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var state: State = .idle {
        didSet { if (state == .waiting) != (oldValue == .waiting) { KeepAwake.chatWorking(state == .waiting) } }
    }
    @Published private(set) var label = ""
    /// Saved in history. True by default, as in ChatGPT or Claude; false = ephemeral conversation, erased when closed.
    @Published private(set) var kept = true
    @Published var open = false
    @Published private(set) var saved: [SavedConversation] = []
    /// Mode automatique : niveau évalué à chaque message (il ne fait que monter), modèle le plus rapide parmi les adaptés.
    @Published private(set) var auto = false
    @Published private(set) var tier: TaskTier?
    @Published var effort: ChatEffort = .automatic
    @Published private(set) var limitedAgents: Set<AIAgent> = []
    @Published private(set) var missingAgents: Set<AIAgent> = []
    private(set) var modelChoices: [AIAgent: [(id: String, title: String)]] = [:]
    /// Niveau imposé depuis l'en-tête (nil = évaluation automatique).
    @Published var forcedTier: TaskTier?
    /// Accès au web (recherche, lecture de pages) : désactivé par défaut pour garder des réponses rapides.
    /// Chat in its own window instead of the notch (remembered: the next chat opens where you left it).
    @Published var detached = UserDefaults.standard.bool(forKey: "chatDetached") {
        didSet { UserDefaults.standard.set(detached, forKey: "chatDetached") }
    }
    @Published var webAccess = UserDefaults.standard.bool(forKey: "chatWebAccess") {
        didSet { UserDefaults.standard.set(webAccess, forKey: "chatWebAccess") }
    }
    /// Terminal access: the agent may run commands on this Mac. Every call is approved by the user in the chat.
    @Published var terminalAccess = UserDefaults.standard.bool(forKey: "chatTerminalAccess") {
        didSet { UserDefaults.standard.set(terminalAccess, forKey: "chatTerminalAccess") }
    }
    /// The agent can use the web browser (Claude in Chrome; Codex's browser and computer use). Reading pages runs
    /// freely; clicking, typing, sending forms and scripts wait for the user's approval in the chat.
    @Published var browserAccess = UserDefaults.standard.bool(forKey: "chatBrowserAccess") {
        didSet { UserDefaults.standard.set(browserAccess, forKey: "chatBrowserAccess") }
    }
    /// Commands waiting for the user's answer, oldest first.
    @Published private(set) var approvals: [ToolApproval] = []
    /// "Allow for this chat": later calls of the conversation run without asking. Reset with each conversation.
    @Published private(set) var allowAllTools = false
    private var approvalTimeouts: [String: DispatchWorkItem] = [:]
    /// Without an answer, a request is denied after this delay (the agent then carries on without it).
    static let approvalWindow: TimeInterval = 600
    /// Files dropped on the notch or the chat, waiting for the composer to take them (images, text, PDF).
    @Published var droppedFiles: [URL] = []
    /// Ce que l'agent fait pendant l'attente (« Recherche sur le web… »).
    @Published private(set) var activity: String?
    /// Message passager (« Conversation gardée… »).
    @Published private(set) var notice: String?
    private var runningModel: String?
    private var runningWeb: Bool?
    private var runningTerminal: Bool?
    private var runningBrowser: Bool?
    private var runningLanguage: AnswerLanguage?
    private var runningStyle: AnswerStyle?
    /// Web, terminal and browser access of the Claude session in use.
    private var sessionAccess: [Bool]?
    private var runningEffort: ChatEffort?
    /// Profondeur des prochaines réponses : Rapide (un agent), Vérifié (relu par l'autre), Débat.
    @Published var depth: AnswerDepth = .quick
    /// Pour signaler un débat en cours ou terminé dans l'encoche (île fermée).
    weak var store: ActivityStore?
    private var engine: DebateEngine?
    private var needsHistory = false
    private struct Turn {
        let prompt: String
        let web: Bool
        let terminal: Bool
        let image: Bool
        /// Images given for analysis (copies in the conversation folder).
        var attachments: [URL] = []
        var tried: Set<AIAgent> = []
        /// Text the previous agent had already written when it hit its usage limit: the next one continues it.
        var partial = ""
        var browser = false
        /// Assistant mode: full tools and the autonomy of the setting.
        var assistant = false
        /// Said with the shortcut: the answer is read aloud.
        var spoken = false
    }
    /// Agents out of usage until this date (shared by all conversations of this session).
    private var limitedUntil: [AIAgent: Date] = [:]
    /// Route used before a usage limit, restored once the limit resets.
    private var preferredRoute: ChatRecoveryRoute?
    /// Claude Code tool call id → index in the answer's tool traces (to attach the result).
    private var toolIndex: [String: Int] = [:]
    /// Share of a usage window from which the next message goes to the other agent, before any interruption.
    /// From this share, the agent writes a handoff brief in the background while it still can.
    /// (`defaults write com.mohamedouattara.Notch handoffThreshold -float 0` writes it after every answer, for testing.)
    private static var handoffThreshold: Double {
        UserDefaults.standard.object(forKey: "handoffThreshold") as? Double ?? backgroundUsageThreshold
    }
    private static let backgroundUsageThreshold = 0.85
    /// Brief of the conversation for the next agent: directives, preferences, decisions, work in progress.
    private var handoffNote: String?
    /// Number of messages covered by the brief (a newer one is written after 6 more messages).
    private var handoffCovers = 0
    private var handoffRunner: CLIRunner?
    private var turn: Turn?
    private var attemptID: UUID?
    /// Last address Claude in Chrome opened, shown with its screenshots.
    private var lastBrowserPage: String?

    private var conversationID = UUID() {
        didSet { if conversationID != oldValue { knowledge = Knowledge.load(conversationID) } }
    }
    private(set) var agent: AIAgent = .claudeCode
    private(set) var model = ""
    private var sessionID: String?
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var claudeErrors = Data()
    private var idleTimer: Timer?
    private var turnStart = Date()
    private var firstTextAt: Double?
    private var thinkingStart: Date?
    private var pending = ""
    private var flush: DispatchWorkItem?
    private var codexRunner: CLIRunner?
    private var claudeUsage = ClaudeUsageStream()

    var multiAgentUnavailable: String? {
        let currentlyLimited = stillLimited
        if !currentlyLimited.isEmpty {
            let agents = AIAgent.chatAgents.filter(currentlyLimited.contains).map(\.title).joined(separator: " + ")
            return String(format: L("Two-agent modes paused · %@ usage limit reached"), agents)
        }
        if !missingAgents.isEmpty {
            let agents = AIAgent.chatAgents.filter(missingAgents.contains).map(\.title).joined(separator: " + ")
            return String(format: L("Two-agent modes paused · %@ CLI unavailable"), agents)
        }
        return nil
    }

    private var storeURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch/conversations.json")
    }

    init() {
        // The database (imported from conversations.json on first launch); the JSON file only if SQLite failed.
        if NotchStore.shared.available {
            saved = NotchStore.shared.loadConversations()
        } else if let data = try? Data(contentsOf: storeURL), let list = try? JSONDecoder().decode([SavedConversation].self, from: data) {
            saved = list
        }
        if AssistantMode.enabled { applyAssistantTools() }
        assistantObserver = UserDefaults.standard.observe(\.assistantMode, options: [.old, .new]) { [weak self] _, change in
            guard change.oldValue != change.newValue, let on = change.newValue else { return }
            Task { @MainActor in self?.assistantModeChanged(on) }
        }
    }
    private var assistantObserver: NSKeyValueObservation?

    // MARK: Assistant mode and its tools

    /// Assistant mode on: the tools it uses turn on (the ones you kept out stay off); off: your previous choice returns.
    func assistantModeChanged(_ on: Bool) {
        if on {
            UserDefaults.standard.set([webAccess, terminalAccess, browserAccess], forKey: "assistantPreviousAccess")
            applyAssistantTools()
            show(String(format: L("Assistant mode on: %@ turned on. Turn one off to keep it out of the assistant's reach."),
                        AssistantMode.activeToolsTitle))
        } else if let previous = UserDefaults.standard.array(forKey: "assistantPreviousAccess") as? [Bool], previous.count == 3 {
            webAccess = previous[0]; terminalAccess = previous[1]; browserAccess = previous[2]
            if !browserAccess && !terminalAccess { allowAllTools = false }
            UserDefaults.standard.removeObject(forKey: "assistantPreviousAccess")
        }
    }

    /// While assistant mode is on, each tool is on unless you kept it out.
    func applyAssistantTools() {
        webAccess = AssistantMode.uses(.web)
        terminalAccess = AssistantMode.uses(.terminal)
        browserAccess = AssistantMode.uses(.browser)
    }

    /// Settings › Assistant mode › Tools: keeps a tool in or out of the assistant's reach, applied right away.
    func setAssistantTool(_ tool: AssistantTool, _ on: Bool) {
        AssistantMode.setUses(tool, on)
        if AssistantMode.enabled { applyAssistantTools() }
    }

    // MARK: Ouverture et fermeture

    /// Ouvre une nouvelle conversation avec l'agent et le modèle choisis (ou les plus rapides en mode automatique).
    func start(agent: AIAgent, model: String, auto: Bool = false) {
        if !messages.isEmpty { endConversation() }
        self.auto = auto
        allowAllTools = false
        tier = nil
        forcedTier = nil
        effort = .automatic
        limitedAgents = stillLimited
        preferredRoute = nil
        checkLocalAgents()
        depth = .quick            // chaque nouvelle conversation repart en mode Rapide
        self.agent = agent == .api ? .claudeCode : agent   // la conversation passe par les abonnements
        self.model = model
        conversationID = UUID()
        sessionID = nil
        needsHistory = false
        handoffNote = nil
        handoffCovers = 0
        kept = true
        pendingProject = nil
        messages = []
        state = .idle
        label = auto ? L("Auto · the model adapts to each message")
            : self.agent.title + " · " + (model.isEmpty ? L("default") : (self.agent.models.first { $0.id == model }?.title ?? model))
        open = true
    }

    /// Reprend une conversation gardée : l'agent retrouve sa session et son contexte.
    func resume(_ c: SavedConversation) {
        if !messages.isEmpty { endConversation() }
        agent = AIAgent(rawValue: c.agent) ?? .claudeCode
        model = c.model
        conversationID = c.id
        sessionID = c.sessionID
        auto = false
        allowAllTools = false
        tier = nil
        forcedTier = nil
        effort = c.effort ?? .automatic
        preferredRoute = c.preferredRoute
        if let route = preferredRoute, let until = route.blockedUntil, until > usageClock {
            limitedUntil[route.agent] = max(limitedUntil[route.agent] ?? until, until)
        }
        limitedAgents = stillLimited
        checkLocalAgents()
        depth = .quick
        needsHistory = c.sessionID == nil && !c.messages.isEmpty
        handoffNote = c.handoff
        handoffCovers = c.handoff == nil ? 0 : min(c.messages.count, max(0, c.handoffMessageCount ?? 0))
        messages = c.messages
        kept = true
        state = .idle
        label = agent.title + " · " + (model.isEmpty ? L("default") : model)
        open = true
        // A substantial conversation from before the glossary existed gets one now, in the background.
        knowledgeIfNeeded()
    }

    /// Ferme la conversation. Éphémère : rien n'est conservé (trace de l'agent comprise).
    func close() {
        endConversation()
        open = false
    }

    /// New conversation in the open chat (⌘N, /new): the current one stays in history unless it is ephemeral.
    func newConversation() {
        guard state != .waiting else { return }
        start(agent: agent, model: model, auto: auto)
    }

    /// Last conversation closed less than 30 minutes ago: ⌃⌥Space brings it back instead of an empty chat.
    var resumable: SavedConversation? {
        guard let last = lastClosed, Date().timeIntervalSince(last.date) < 30 * 60 else { return nil }
        return saved.first { $0.id == last.id }
    }
    private var lastClosed: (id: UUID, date: Date)?

    private func endConversation() {
        queueWork?.cancel()
        queueWork = nil
        queuedUntil = nil
        if kept && !messages.isEmpty { lastClosed = (conversationID, Date()) }
        denyPendingApprovals()
        allowAllTools = false
        cancelDebate()
        discardPendingText()
        attemptID = nil
        turn = nil
        needsHistory = false
        stopProcess()
        codexRunner?.cancel()
        codexRunner = nil
        handoffRunner?.cancel()
        handoffRunner = nil
        if kept {
            persist()
        } else {
            if let id = sessionID { Self.deleteAgentTrace(sessionID: id, agent: agent) }
            ChatImage.remove(conversationID)
            ChatPins.shared.removeAll(in: conversationID)
            Knowledge.remove(conversationID)
        }
        messages = []
        sessionID = nil
        state = .idle
        notice = nil
        activity = nil
    }

    func selectModel(agent: AIAgent, model: String) {
        guard state != .waiting, !missingAgents.contains(agent) else { return }
        auto = false
        setRoute(agent: agent, model: model)
        preferredRoute = nil
        if kept { persist() }
    }

    func selectEffort(_ value: ChatEffort) {
        guard state != .waiting else { return }
        effort = value
        if kept { persist() }
    }

    func selectDepth(_ value: AnswerDepth) {
        guard state != .waiting, value == .quick || multiAgentUnavailable == nil else { return }
        depth = value
    }

    func selectAutomatic() {
        guard state != .waiting else { return }
        auto = true
        label = L("Auto · the model adapts to each message")
    }

    func retryMultiAgentModes() {
        limitedAgents = []
        limitedUntil = [:]
        checkLocalAgents()
    }

    private func checkLocalAgents() {
        modelChoices = Dictionary(uniqueKeysWithValues: AIAgent.chatAgents.map { ($0, $0.models) })
        missingAgents = Set(AIAgent.chatAgents.filter { CLIRunner.executable($0.cliName) == nil })
    }

    private func setRoute(agent: AIAgent, model: String) {
        if self.agent != agent { retireSession() }
        self.agent = agent
        self.model = model
        label = agent.title + " · " + (model.isEmpty ? L("default") : (agent.models.first { $0.id == model }?.title ?? model))
    }

    private func retireSession() {
        denyPendingApprovals()
        attemptID = nil
        stopProcess(immediately: true)
        codexRunner?.cancel()
        codexRunner = nil
        if let sessionID { Self.deleteAgentTrace(sessionID: sessionID, agent: agent) }
        sessionID = nil
        sessionAccess = nil
        needsHistory = !messages.isEmpty
    }

    /// Ephemeral conversation: removed from history now, erased with the agent's trace when closed.
    func toggleEphemeral() {
        kept.toggle()
        if kept {
            persist()
            show(L("Conversation saved in history."))
        } else {
            saved.removeAll { $0.id == conversationID }
            writeSaved()
            show(L("Ephemeral conversation: not saved, erased when closed."))
        }
    }

    func togglePin(_ id: UUID) {
        guard let i = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[i].pinned = saved[i].pinned == true ? nil : true
        writeSaved()
    }

    // MARK: Titles and projects (interface only)

    @Published var autoOrganize = UserDefaults.standard.bool(forKey: "chatAutoOrganize") {
        didSet { UserDefaults.standard.set(autoOrganize, forKey: "chatAutoOrganize") }
    }
    /// Projects folded in the history (remembered).
    @Published var collapsedProjects = Set(UserDefaults.standard.stringArray(forKey: "chatCollapsedProjects") ?? []) {
        didSet { UserDefaults.standard.set(Array(collapsedProjects), forKey: "chatCollapsedProjects") }
    }
    @Published private(set) var organizing = false
    /// Groups before the last automatic organization, for "Undo".
    @Published private(set) var organizeUndo: [UUID: String?]?
    private var utilityRunners: [CLIRunner] = []
    private var attemptedTitles: Set<UUID> = []
    private var titlesInFlight: Set<UUID> = []

    var projects: [String] {
        Array(Set(saved.compactMap(\.project))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Deletes a project and all its conversations, each with what it left in Notch (`footprints`, from the
    /// confirmation); `trash`: files outside Notch ticked by the user.
    func deleteProject(_ name: String, footprints: [UUID: ConversationFootprint], trash: [URL]) {
        for c in saved.filter({ $0.project == name }) {
            deleteSaved(c.id, footprint: footprints[c.id] ?? ConversationFootprint.scan(c))
        }
        for url in trash { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        collapsedProjects.remove(name)
        if organizeUndo != nil { organizeUndo = nil }
        show(String(format: L("Project “%@” deleted with its conversations."), name))
    }

    /// Removes the project only: its conversations go back to the history by date.
    func ungroupProject(_ name: String) {
        for i in saved.indices where saved[i].project == name {
            saved[i].project = nil
            saved[i].projectManual = true   // automatic organization leaves them alone
        }
        collapsedProjects.remove(name)
        writeSaved()
    }

    // MARK: Project instructions

    /// Instructions of each project (context, rules, references), given to both agents at the start of every
    /// conversation of the project. Interface-only projects: nothing is written next to your files.
    @Published var projectInstructions: [String: String] = UserDefaults.standard.dictionary(forKey: "projectInstructions") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(projectInstructions, forKey: "projectInstructions") }
    }
    /// Project of a new conversation started from a project (saved with it at its first message).
    private var pendingProject: String?

    var currentProject: String? { saved.first { $0.id == conversationID }?.project ?? pendingProject }

    func setInstructions(_ text: String, for project: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        projectInstructions[project] = t.isEmpty ? nil : String(t.prefix(8000))
    }

    /// "New chat in this project": the conversation joins the project and gets its instructions.
    func newConversation(inProject project: String) {
        guard state != .waiting else { return }
        start(agent: agent, model: model, auto: auto)
        pendingProject = project
    }

    func setProject(_ id: UUID, to name: String?) {
        guard let i = saved.firstIndex(where: { $0.id == id }) else { return }
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        saved[i].project = name?.isEmpty == false ? String(name!.prefix(40)) : nil
        saved[i].projectManual = true
        writeSaved()
    }

    func toggleProjectFolded(_ name: String) {
        if collapsedProjects.contains(name) { collapsedProjects.remove(name) } else { collapsedProjects.insert(name) }
    }

    /// One short background call (Haiku on Claude, low effort on Codex), on the conversation's agent first.
    private func utilityCall(_ prompt: String, completion: @escaping ([String: Any]?) -> Void) {
        // Background work (titles, glossary, organization) goes to the conversation's own agent: chatting with
        // Codex must not spend the Claude subscription. The other agent is only a fallback, when this one is
        // limited, missing or above 85 % of a window.
        let order = [agent] + AIAgent.chatAgents.filter { $0 != agent }
        guard let agent = order.first(where: {
            let pressure = usagePressure($0)
            return !stillLimited.contains($0) && !missingAgents.contains($0) && !pressure.reached
                && pressure.fraction < Self.backgroundUsageThreshold
        }) else { return completion(nil) }
        let claude = agent == .claudeCode
        let runner = CLIRunner()
        utilityRunners.append(runner)
        var text = ""
        // The light model of each side: Haiku, or Codex's fast and affordable one (Luna) when the account has it.
        let light = claude ? "haiku" : (CodexConfig.availableModels().first { $0.id.contains("luna") }?.id ?? "")
        runner.run(agent: agent, model: light, instructions: "", input: prompt,
                   effort: claude ? nil : "low",
                   onText: { chunk in DispatchQueue.main.async { text += chunk } },
                   onFinish: { [weak self, weak runner] error in DispatchQueue.main.async {
                       self?.utilityRunners.removeAll { $0 === runner }
                       completion(error == nil ? ChatOrganizer.json(text) : nil)
                   } })
    }

    /// After the first answer: a title from the subject, and (auto-organize on) a project among the existing ones.
    private func titleIfNeeded() {
        guard kept, let c = saved.first(where: { $0.id == conversationID }), c.titled != true, c.renamed != true,
              !titlesInFlight.contains(c.id),
              !attemptedTitles.contains(c.id),
              c.messages.contains(where: { $0.role == .assistant && !$0.text.isEmpty }) else { return }
        let id = c.id
        attemptedTitles.insert(id)
        titlesInFlight.insert(id)
        let groups = autoOrganize && c.project == nil && c.projectManual != true
            ? Dictionary(grouping: saved.compactMap { chat in chat.project.map { (name: $0, title: chat.title) } },
                         by: \.name).mapValues { $0.map(\.title) }
            : [:]
        utilityCall(ChatOrganizer.titlePrompt(c, projects: groups)) { [weak self] json in
            guard let self else { return }
            self.titlesInFlight.remove(id)
            guard let title = (json?["title"] as? String).flatMap(ChatOrganizer.cleanTitle),
                  let i = self.saved.firstIndex(where: { $0.id == id }), self.saved[i].renamed != true,
                  self.saved[i].titled != true else { return }
            self.saved[i].title = title
            self.saved[i].titled = true
            if self.autoOrganize, self.saved[i].project == nil, self.saved[i].projectManual != true,
               let name = json?["project"] as? String, groups[name] != nil, self.projects.contains(name) {
                self.saved[i].project = name
            }
            self.writeSaved()
        }
    }

    private var untitledConversations: [SavedConversation] {
        saved.filter { $0.titled != true && $0.renamed != true && $0.messages.count >= 2 && !titlesInFlight.contains($0.id) }
    }

    var canRetitleHistory: Bool { !untitledConversations.isEmpty }

    /// On demand: title older conversations in one call, 30 at a time.
    func retitleOlderConversations() {
        let batch = Array(untitledConversations.prefix(30))
        guard !batch.isEmpty else { return }
        let ids = batch.map(\.id)
        titlesInFlight.formUnion(ids)
        utilityCall(ChatOrganizer.titlePrompt(batch)) { [weak self] json in
            guard let self else { return }
            self.titlesInFlight.subtract(ids)
            guard let json else { return self.show(L("Could not update conversation titles. Try again when usage is available.")) }
            for c in batch {
                guard let title = (json[c.id.uuidString] as? String).flatMap(ChatOrganizer.cleanTitle),
                      let i = self.saved.firstIndex(where: { $0.id == c.id }), self.saved[i].renamed != true,
                      self.saved[i].titled != true else { continue }
                self.saved[i].title = title
                self.saved[i].titled = true
            }
            self.writeSaved()
        }
    }

    /// Groups the history into projects. Groups chosen by hand stay as they are; "Undo" restores the previous ones.
    func organizeAutomatically() {
        guard !organizing else { return }
        let candidates = Array(saved.filter { $0.projectManual != true }.prefix(150))
        guard candidates.count >= 2 else { return show(L("Not enough conversations to organize.")) }
        organizing = true
        let before = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0.project) })
        utilityCall(ChatOrganizer.organizePrompt(candidates, existing: projects)) { [weak self] json in
            guard let self else { return }
            self.organizing = false
            guard let groups = json?["projects"] as? [[String: Any]] else {
                return self.show(L("Automatic organization failed. Try again in a moment."))
            }
            let allowed = Set(candidates.map(\.id))
            var moved = 0
            for group in groups {
                guard let name = (group["name"] as? String).flatMap(ChatOrganizer.cleanTitle),
                      let ids = group["ids"] as? [String] else { continue }
                let members = ids.compactMap(UUID.init(uuidString:)).filter(allowed.contains)
                guard members.count >= 2 else { continue }
                for id in members {
                    if let i = self.saved.firstIndex(where: { $0.id == id }), self.saved[i].projectManual != true,
                       self.saved[i].project != name {
                        self.saved[i].project = name
                        moved += 1
                    }
                }
            }
            self.writeSaved()
            self.organizeUndo = moved > 0 ? before : nil
            self.show(moved > 0 ? String(format: L("%d conversations grouped into projects."), moved)
                                : L("No conversations to group for now."))
        }
    }

    func undoOrganize() {
        guard let before = organizeUndo else { return }
        for i in saved.indices where saved[i].projectManual != true { saved[i].project = before[saved[i].id] ?? nil }
        organizeUndo = nil
        writeSaved()
    }

    func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let i = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[i].title = String(title.prefix(80))
        saved[i].renamed = true
        writeSaved()
    }

    /// Saved conversations matching `query` in their title or messages (case and accents ignored), most recent first,
    /// with an excerpt around the first match in the messages.
    func search(_ query: String) -> [(conversation: SavedConversation, excerpt: String?)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if NotchStore.shared.available {
            // Full-text index: every word, accents ignored, best matches first; then titles.
            let byID = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
            var seen = Set<UUID>()
            var found: [(conversation: SavedConversation, excerpt: String?)] = []
            for hit in NotchStore.shared.search(q) where !seen.contains(hit.conversation) {
                guard let c = byID[hit.conversation] else { continue }
                seen.insert(c.id)
                found.append((c, hit.snippet))
            }
            for c in saved where !seen.contains(c.id) && c.title.range(of: q, options: options) != nil { found.append((c, nil)) }
            return found
        }
        return saved.compactMap { c in
            for m in c.messages {
                guard let r = m.text.range(of: q, options: options) else { continue }
                let start = m.text.index(r.lowerBound, offsetBy: -40, limitedBy: m.text.startIndex) ?? m.text.startIndex
                let end = m.text.index(r.upperBound, offsetBy: 80, limitedBy: m.text.endIndex) ?? m.text.endIndex
                let excerpt = (start > m.text.startIndex ? "…" : "") + m.text[start..<end]
                    .replacingOccurrences(of: "\n", with: " ") + (end < m.text.endIndex ? "…" : "")
                return (c, excerpt)
            }
            return c.title.range(of: q, options: options) != nil ? (c, nil) : nil
        }
    }

    /// Active ou coupe le web. Session en cours relancée au prochain message, contexte conservé (--resume).
    func toggleWeb() {
        webAccess.toggle()
        if AssistantMode.enabled { AssistantMode.setUses(.web, webAccess) }
        show(webAccess ? L("Web on: the agent can search and read pages (slower answers, ≈ 10 to 15 s).")
                       : L("Web off."))
    }

    /// A request spoken in assistant mode: web, terminal and browser on for this message, the autonomy chosen
    /// in the settings, and the answer read aloud.
    func sendAsAssistant(_ text: String) {
        guard state != .waiting else { return }
        depth = .quick
        assistantTurn = true
        send(text, attachClipboard: false)
    }
    private var assistantTurn = false

    // MARK: Queue and steer, as in the current agent tools

    /// Messages typed while an answer is being written: sent one after the other when it ends.
    @Published private(set) var queued: [QueuedMessage] = []

    struct QueuedMessage: Identifiable, Equatable {
        let id = UUID()
        let text: String
    }

    /// While an answer runs, a new message waits its turn (Return).
    func enqueue(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        queued.append(QueuedMessage(text: t))
    }

    func removeQueued(_ id: UUID) { queued.removeAll { $0.id == id } }

    /// Steer (⌘Return): the answer in progress stops, keeping what it had written, and the agent continues with
    /// this instruction, the conversation and its partial answer as context.
    func steer(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        guard state == .waiting else { return send(t, attachClipboard: false) }
        stop()
        send(L("(Interrupting your previous answer.) ") + t, attachClipboard: false)
    }

    /// After an answer: the next queued message leaves.
    private func sendNextQueued() {
        guard state != .waiting, !queued.isEmpty else { return }
        let next = queued.removeFirst()
        DispatchQueue.main.async { [weak self] in self?.send(next.text, attachClipboard: false) }
    }

    func toggleBrowser() {
        browserAccess.toggle()
        if AssistantMode.enabled { AssistantMode.setUses(.browser, browserAccess) }
        if !browserAccess && !terminalAccess { allowAllTools = false }
        show(browserAccess ? L("Browser on: the agent reads pages freely and asks you before clicking, typing or sending anything.")
                           : L("Browser off."))
    }

    /// Turns terminal access on or off. The running session restarts at the next message, context kept (--resume).
    func toggleTerminal() {
        terminalAccess.toggle()
        if AssistantMode.enabled { AssistantMode.setUses(.terminal, terminalAccess) }
        if !terminalAccess { allowAllTools = false }
        show(terminalAccess ? L("Terminal on: the agent can run commands on this Mac. You approve each command here.")
                            : L("Terminal off."))
    }

    private func show(_ text: String, seconds: Double = 5) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in if self?.notice == text { self?.notice = nil } }
    }

    static var storeFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch")
    }

    /// Deletes a conversation and what it left: `footprint` (listed in the confirmation) is removed, `trash` (files
    /// outside Notch ticked by the user) goes to the Trash.
    func deleteSaved(_ id: UUID, footprint: ConversationFootprint? = nil, trash: [URL] = []) {
        if let c = saved.first(where: { $0.id == id }), let s = c.sessionID {
            Self.deleteAgentTrace(sessionID: s, agent: AIAgent(rawValue: c.agent) ?? .claudeCode)
        }
        let isOpen = id == conversationID && open
        for item in footprint?.items ?? [] where !item.outside && !isOpen {
            for url in item.urls { try? FileManager.default.removeItem(at: url) }
        }
        for url in trash { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        saved.removeAll { $0.id == id }
        if id == conversationID, open { kept = false }   // the open conversation becomes ephemeral
        else { ChatImage.remove(id); ChatPins.shared.removeAll(in: id); Knowledge.remove(id) }
        writeSaved()
    }

    var currentConversationID: UUID { conversationID }
    var currentHandoff: String? { handoffNote }

    var lastAnswerText: String? {
        messages.last { $0.role == .assistant && !$0.text.isEmpty }?.text
    }

    func copyLast() {
        guard let text = lastAnswerText else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Envoi

    /// `attachments`: image files to analyze, copied into the conversation (JPEG, 1,568 px at most), four at most.
    func send(_ raw: String, attachClipboard: Bool, document: ChatDocument? = nil, image: Bool = false, attachments: [URL] = []) {
        let clip = attachClipboard ? NSPasteboard.general.string(forType: .string) : nil
        let turn = UUID()
        let images = attachments.prefix(4).enumerated().compactMap { i, url in
            try? ChatImage.importForAnalysis(url, conversation: conversationID, turn: turn, index: i + 1)
        }
        if images.count < min(attachments.count, 4) { show(L("Some images could not be read and were left out.")) }
        send(raw, clipboard: clip.flatMap { $0.isEmpty ? nil : $0 }, document: document, image: image, images: images)
    }

    func apply(_ action: AIAction, to input: String) {
        guard state != .waiting else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return show(L("The clipboard contains no text.")) }
        guard text.count <= AISession.maxCharacters else {
            return show(String(format: L("Text too long (%d characters, %d at most)."), text.count, AISession.maxCharacters))
        }
        send(text, clipboard: nil, quickAction: action)
    }

    private func send(_ raw: String, clipboard: String?, quickAction: AIAction? = nil,
                      document: ChatDocument? = nil, image: Bool = false, images: [ChatImage] = []) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, state != .waiting else { return }
        if quickAction == nil { AnswerLanguage.noteWritten(text) }
        let createImage = quickAction == nil && images.isEmpty && (image || (document == nil && ChatImage.requested(by: text)))
        var user = ChatMessage(role: .user, text: text, clipboard: clipboard, quickAction: quickAction,
                               document: document, imageRequest: createImage ? true : nil)
        if !images.isEmpty { user.images = images }
        let prompt = user.promptText
        // Assistant mode on: its tools are on (turned on with the mode), minus those the user kept out.
        let assistant = quickAction == nil && !createImage && (assistantTurn || AssistantMode.enabled)
        // A spoken request (⌃⌥Space) always gets the assistant's tools, minus those kept out.
        let spoken = assistant && assistantTurn
        let web = quickAction == nil && (webAccess || (spoken && AssistantMode.uses(.web)))
        // Terminal only in a plain one-agent answer: never for quick actions, images or two-agent modes.
        let terminal = quickAction == nil && !createImage && (terminalAccess || (spoken && AssistantMode.uses(.terminal)))
        messages.append(user)
        messages.append(ChatMessage(role: .assistant, text: ""))
        turn = Turn(prompt: prompt, web: web, terminal: terminal, image: createImage, attachments: images.map(\.url))
        turn?.browser = quickAction == nil && !createImage && (browserAccess || (spoken && AssistantMode.uses(.browser)))
        turn?.assistant = assistant
        turn?.spoken = assistantTurn
        assistantTurn = false
        state = .waiting
        turnStart = Date()
        firstTextAt = nil
        if createImage {
            guard !missingAgents.contains(.codex), !limitedAgents.contains(.codex) else {
                return fail(L("Image creation requires Codex CLI with available usage."))
            }
            if agent != .codex { setRoute(agent: .codex, model: AIAgent.codex.model) }
            return dispatchQuickTurn()
        }
        // Verified and Debate exchange text only: an image is answered by one agent.
        if !images.isEmpty && depth != .quick {
            depth = .quick
            show(L("Images are analyzed in Quick mode."))
        }
        if quickAction == nil && depth != .quick {
            if multiAgentUnavailable == nil { return runDebate(question: prompt) }
            depth = .quick
        }
        if quickAction == nil, auto, multiAgentUnavailable == nil, forcedTier == nil, TaskRouter.classify(action: nil, text: prompt).0 == .demanding {
            show(L("Demanding question: Debate mode (⌘3) has Claude and Codex challenge each other for a safer answer."))
        }
        let routeBefore = agent
        let returning = returnFromResetLimits()
        if !createImage { switchBeforeLimit() }
        if auto, !limitedAgents.contains(.claudeCode), !missingAgents.contains(.claudeCode) {
            // Niveau de la tâche (jamais redescendu dans la conversation), puis le plus rapide des modèles adaptés.
            // Avec le web, chercher et synthétiser des sources demande au moins le niveau standard.
            // Running commands on the Mac also needs at least the standard level.
            let minimum = web || terminal ? max(tier ?? .standard, .standard) : tier
            let d = TaskRouter.decide(action: quickAction, text: quickAction == nil ? prompt : text, minimum: minimum, forced: forcedTier)
            tier = d.tier
            setRoute(agent: .claudeCode, model: d.model)
            label = "Auto · \(d.tier.title) → \(TaskRouter.modelTitle(d.model)) · \(d.reason)"
        } else if auto, agent == .codex, limitedAgents.contains(.claudeCode) {
            // Claude still limited: Codex answers at the level the task needs (the effort only goes up).
            let d = TaskRouter.decide(action: quickAction, text: quickAction == nil ? prompt : text, minimum: tier, forced: forcedTier)
            tier = d.tier
            let needed: ChatEffort = d.tier == .demanding ? .xhigh : d.tier == .light ? .medium : .high
            if (ChatEffort.allCases.firstIndex(of: effort) ?? 0) < (ChatEffort.allCases.firstIndex(of: needed) ?? 0) { effort = needed }
        }
        if missingAgents.contains(agent), let alternative = availableAlternative(excluding: [agent]) {
            setRoute(agent: alternative, model: alternative.model)
        }
        // Browser with Codex needs Playwright MCP (`./install.sh --browser`); until then Claude in Chrome answers.
        if turn?.browser == true, agent == .codex, !CLIRunner.codexBrowserReady,
           !limitedAgents.contains(.claudeCode), !missingAgents.contains(.claudeCode) {
            let route = equivalentRoute(from: .codex, model: model, to: .claudeCode)
            effort = route.effort
            setRoute(agent: .claudeCode, model: route.model)
            if let i = messages.indices.last {
                messages[i].switchNotice = L("Browser · answered by Claude in Chrome (Codex's browser is not installed: ./install.sh --browser) · conversation kept")
            }
        }
        // Both agents out of usage: the message waits and leaves on its own at the first reset.
        if !createImage, limitedAgents.contains(agent) || usagePressure(agent).reached,
           availableAlternative(excluding: [agent]) == nil {
            return queueUntilReset()
        }
        if let returning, agent == returning.agent, routeBefore != agent, let i = messages.indices.last {
            messages[i].switchNotice = String(format: L("%@ usage limit reset · back to %@ · conversation kept"),
                                              returning.agent.title, routeTitle(agent, model))
        }
        dispatchQuickTurn()
    }

    // MARK: Usage limits: switch before the limit, carry everything over, come back after the reset

    /// Live usage of an agent (windows not yet reset): highest share used, and when the busiest window resets.
    private var usageClock: Date {
        let fixture = UserDefaults.standard.object(forKey: "e2eUsageClock") as? Double
        return fixture.map(Date.init(timeIntervalSince1970:)) ?? Date()
    }

    private func usagePressure(_ agent: AIAgent) -> UsagePressure {
        // End-to-end tests (tools/e2e): `defaults write … e2eUsage.<agent> -float 0.96` simulates a usage share,
        // with a reset after `e2eResetSeconds` (120 s by default).
        if let simulated = UserDefaults.standard.object(forKey: "e2eUsage." + agent.rawValue) as? Double {
            let reset = UserDefaults.standard.object(forKey: "e2eResetSeconds") as? Double ?? 120
            return UsagePressure(fraction: simulated, reached: simulated >= 1, resetsAt: usageClock.addingTimeInterval(reset))
        }
        return UsagePressure.live(windows: Array((ModelUsage.shared.limits[agent] ?? [:]).values), now: usageClock)
    }

    private func markLimited(_ agent: AIAgent) {
        limitedAgents.insert(agent)
        limitedUntil[agent] = usagePressure(agent).nextRetry(previous: limitedUntil[agent], now: usageClock)
    }

    /// The message waiting for a usage reset (both agents limited), and when it leaves.
    @Published private(set) var queuedUntil: Date?
    private var queueWork: DispatchWorkItem?

    /// Both agents are out of usage: the message stays in the chat and is sent at the first reset, to whichever agent
    /// is available then. Stop cancels it. The wait uses the wall clock, so it also runs after the Mac wakes.
    private func queueUntilReset() {
        discardPendingText()
        for a in AIAgent.chatAgents where limitedUntil[a] == nil && !missingAgents.contains(a) { markLimited(a) }
        let until = AIAgent.chatAgents.compactMap { limitedUntil[$0] }.min() ?? Date().addingTimeInterval(30 * 60)
        queuedUntil = until
        turn?.tried = []
        turn?.partial = ""
        if let i = messages.indices.last, messages[i].role == .assistant {
            messages[i].switchNotice = String(format: L("Both agents reached their usage limit · this message leaves on its own at %@ (in %@)"),
                                              until.formatted(date: .omitted, time: .shortened), UsageGauge.countdown(to: until))
        }
        activity = String(format: L("Waiting for the usage reset · %@"), until.formatted(date: .omitted, time: .shortened))
        queueWork?.cancel()
        let conversation = conversationID
        // Bound to this conversation: closing it or starting another cancels the wait.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.conversationID == conversation else { return }
            self.sendQueued()
        }
        queueWork = work
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(1, until.timeIntervalSince(usageClock)) + 15, execute: work)
    }

    private func sendQueued() {
        queueWork = nil
        queuedUntil = nil
        guard state == .waiting, turn != nil else { return }
        _ = returnFromResetLimits()
        if limitedAgents.contains(agent) || usagePressure(agent).reached, let alternative = availableAlternative(excluding: []) {
            setRoute(agent: alternative, model: equivalentRoute(from: agent, model: model, to: alternative).model)
        }
        guard !limitedAgents.contains(agent), !usagePressure(agent).reached else { return queueUntilReset() }   // next reset
        if let i = messages.indices.last { messages[i].switchNotice = L("Usage reset · the waiting message has been sent") }
        activity = nil
        dispatchQuickTurn()
    }

    /// Agents limited in an earlier conversation and not reset yet.
    private var stillLimited: Set<AIAgent> {
        let now = usageClock
        return Set(limitedUntil.filter { $0.value > now }.keys)
    }

    /// Before sending: if the current agent has used 95 % of a window, or is still limited, the message goes
    /// straight to the other agent at the same level, so no answer is cut off.
    private func switchBeforeLimit() {
        let pressure = usagePressure(agent)
        let near = pressure.nearLimit
        guard near || limitedAgents.contains(agent) else { return }
        if near { markLimited(agent) }
        guard let alternative = availableAlternative(excluding: [agent], needsHeadroom: true) else { return }
        let previous = agent
        let reset = limitedUntil[previous].map { $0.formatted(date: .omitted, time: .shortened) }
        let reason = pressure.reached || !near
            ? String(format: L("%@ usage limit reached (resets at %@)"), previous.title, reset ?? "?")
            : String(format: L("%@ usage at %d %%"), previous.title, Int((pressure.fraction * 100).rounded()))
        activateFallback(alternative, model: nil, reason: reason)
    }

    /// A limit whose reset time has passed is lifted; the conversation returns to the route used before it.
    private func returnFromResetLimits() -> ChatRecoveryRoute? {
        let now = usageClock
        for (limited, until) in limitedUntil where until <= now {
            limitedUntil[limited] = nil
            limitedAgents.remove(limited)
        }
        guard let preferred = preferredRoute, agent != preferred.agent, !missingAgents.contains(preferred.agent),
              !limitedAgents.contains(preferred.agent), !usagePressure(preferred.agent).nearLimit else { return nil }
        preferredRoute = nil
        effort = preferred.effort
        if !auto { setRoute(agent: preferred.agent, model: preferred.model) }
        return preferred
    }

    private func routeTitle(_ agent: AIAgent, _ model: String) -> String {
        let title = model.isEmpty ? agent.modelLabel
            : agent == .claudeCode ? "Claude " + TaskRouter.modelTitle(model)
            : (agent.models.first { $0.id == model }?.title ?? model)
        return [agent == .claudeCode ? nil : agent.title, title, effort == .automatic ? nil : effort.title]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// Earlier images of the conversation (copies made for analysis), sent again to an agent taking over.
    private func earlierImages(excluding current: [URL]) -> [URL] {
        let urls = messages.dropLast(2).filter { $0.role == .user }.flatMap { $0.images ?? [] }.map(\.url)
            .filter { !current.contains($0) && FileManager.default.fileExists(atPath: $0.path) }
        return Array(urls.suffix(max(0, 6 - current.count)))
    }

    private func recordTool(_ trace: ToolTrace, id: String? = nil) {
        guard let i = messages.indices.last, messages[i].role == .assistant else { return }
        var tools = messages[i].tools ?? []
        guard tools.count < ToolTrace.maximumPerAnswer else { return }
        tools.append(trace)
        messages[i].tools = tools
        if let id { toolIndex[id] = tools.count - 1 }
    }

    /// A Codex browser tool that can change what the page shows (reading tools do not).
    nonisolated static func changesPage(_ summary: String) -> Bool {
        guard summary.hasPrefix("Tool: notch_browser.browser_") else { return false }
        let name = summary.dropFirst("Tool: notch_browser.browser_".count)
        return !["snapshot", "take_screenshot", "console_messages", "network_requests", "install"].contains(String(name))
    }

    /// Codex acted in the browser: show the page it is on in its answer.
    private func captureCodexPage(conversation: UUID) {
        guard let i = messages.indices.last, messages[i].role == .assistant else { return }
        let message = messages[i].id
        _ = CodexBrowser.capture(for: conversation, to: BrowserView.file(conversation, message)) { [weak self] title, page in
            guard let self, title != nil || page != nil, let j = self.messages.lastIndex(where: { $0.id == message }) else { return }
            self.messages[j].browserView = BrowserView(conversation: conversation, message: message, title: title, page: page)
        }
    }

    /// Claude in Chrome returned a screenshot: show it in the answer, with the last address it opened.
    private func showClaudePage(_ content: Any?) {
        guard let blocks = content as? [[String: Any]],
              let source = blocks.last(where: { $0["type"] as? String == "image" })?["source"] as? [String: Any],
              let base64 = source["data"] as? String, let data = Data(base64Encoded: base64),
              let i = messages.indices.last, messages[i].role == .assistant else { return }
        let conversation = conversationID, message = messages[i].id
        let file = BrowserView.file(conversation, message)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: file, options: .atomic)) != nil else { return }
        // "Tab Context: - Executed on tabId: 12 - Available tabs: • tabId 12: "Title" ("https://…")": the tab shown.
        let text = blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
        var title: String?, page = lastBrowserPage
        if let tab = text.firstMatch(of: #/Executed on tabId: (\d+)/#)?.1,
           let line = text.split(separator: "\n").first(where: { $0.contains("tabId \(tab):") }),
           let match = line.firstMatch(of: #/tabId \d+: "(.*)" \("(.*)"\)/#) {
            title = String(match.1) == String(match.2) ? nil : String(match.1)
            page = String(match.2)
            lastBrowserPage = page
        }
        messages[i].browserView = BrowserView(conversation: conversation, message: message, title: title, page: page)
    }

    private func recordToolOutput(id: String, _ output: String) {
        guard let i = messages.indices.last, let t = toolIndex[id], messages[i].tools?.indices.contains(t) == true else { return }
        messages[i].tools?[t].output = output
    }

    private func contextualPrompt(_ question: String) -> String {
        let history = messages.dropLast(2).map { ($0.role == .user ? "User: " : "Assistant: ") + $0.promptText }
        guard !history.isEmpty else { return question }
        let brief = handoffNote.map { "Handoff brief written by the previous assistant (follow its directives):\n" + $0 + "\n\n" } ?? ""
        // The agent takes the conversation over without its context: the glossary gives it the exact vocabulary.
        let glossary = Knowledge.enabled ? Knowledge.briefing(knowledge, project: projectTerms).map { $0 + "\n\n" } ?? "" : ""
        return brief + glossary + "Previous conversation (for context only):\n" + history.joined(separator: "\n\n")
            + "\n\nCurrent user message:\n" + question
    }

    private func dispatchQuickTurn() {
        guard let request = turn else { return }
        // Claude keeps the tools and instructions of the session it resumes: when web, terminal or browser access
        // changed, a new session starts and receives the whole conversation as context.
        let access = [request.web, request.terminal, request.browser]
        if agent == .claudeCode, sessionID != nil, let previous = sessionAccess, previous != access { retireSession() }
        if agent == .claudeCode { sessionAccess = access }
        turn?.tried.insert(agent)
        attemptID = UUID()
        toolIndex = [:]
        var text = needsHistory ? contextualPrompt(request.prompt) : request.prompt
        if !needsHistory, let memory = memoryFor(request.prompt) { text = memory + "\n\nCurrent user message:\n" + text }
        var attachments = request.attachments
        if needsHistory, !request.image {
            // Handoff: earlier images go again, so the new agent sees what the first one saw.
            let earlier = earlierImages(excluding: attachments)
            if !earlier.isEmpty {
                attachments = earlier + attachments
                text += "\n\n(The first \(earlier.count) attached image(s) come from earlier in this conversation: "
                    + earlier.map(\.lastPathComponent).joined(separator: ", ") + ".)"
            }
        }
        if !request.partial.isEmpty {
            let tools = messages.last?.tools.map { $0.isEmpty ? "" : "\n" + ToolTrace.transcript($0) + "\n" } ?? ""
            text += "\n\n[Handoff] Another assistant started this answer and was stopped by a usage limit. The user already sees its partial answer, between the <partial> tags." + tools
                + " Continue it from exactly where it stops, in the same language, style and format. Do not repeat it, do not restart, do not mention the interruption.\n<partial>\n" + request.partial + "\n</partial>"
        }
        if let reminder = AnswerLanguage.turnReminder { text += "\n\n" + reminder }
        // The agents do not know the date or the time: given with each message, as Siri and the official apps do.
        let now = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(Locale(identifier: "en_US")))
        text += "\n\n(Now on the user's Mac: \(now), time zone \(TimeZone.current.identifier).)"
        // Project instructions at the start of each agent session (resumed sessions already have them).
        if sessionID == nil || needsHistory, let project = currentProject, let rules = projectInstructions[project] {
            text = "[Instructions of the project « \(project) » — follow them throughout this conversation:]\n" + rules + "\n\n" + text
        }
        // The agent knows where it stands: past 70 % of a window it keeps the answer economical and finishes cleanly.
        let pressure = usagePressure(agent)
        if pressure.fraction >= 0.7 {
            let reset = pressure.resetsAt.map { " " + String(format: "It resets in %@.", UsageGauge.countdown(to: $0)) } ?? ""
            text = "[Notch: \(Int((pressure.fraction * 100).rounded())) % of your usage window is used.\(reset) Keep this answer economical: no unnecessary tool calls or long detours, and finish cleanly. Do not mention this note.]\n\n" + text
        }
        if agent == .codex { sendCodex(text, web: request.web, terminal: request.terminal, attachments: attachments) }
        else { sendClaude(text, web: request.web, terminal: request.terminal, attachments: attachments) }
    }

    /// Same level on the other side: Opus ↔ the flagship Codex model at high effort or more; Sonnet ↔ the flagship at
    /// medium effort; Haiku ↔ low effort. An effort chosen by the user is kept as it is.
    private func equivalentRoute(from previous: AIAgent, model current: String, to alternative: AIAgent) -> (model: String, effort: ChatEffort) {
        let level: ChatEffort
        switch (previous, current) {
        case (.claudeCode, "opus"), (.claudeCode, ""): level = tier == .demanding ? .xhigh : .high
        case (.claudeCode, "haiku"): level = .low
        case (.claudeCode, _): level = .medium
        default: level = effort == .automatic ? .high : effort
        }
        let kept = effort == .automatic ? level : effort
        if alternative == .codex {
            let available = CodexConfig.availableModels().map(\.id)
            let flagship = available.contains(DebateEngine.codexModel) ? DebateEngine.codexModel : (available.first ?? "")
            return (flagship, kept)
        }
        return ([.low].contains(kept) ? "sonnet" : "opus", effort == .automatic ? .automatic : kept)
    }

    private func availableAlternative(excluding excluded: Set<AIAgent>, needsHeadroom: Bool = false) -> AIAgent? {
        let now = usageClock
        return AIAgent.chatAgents.first {
            !excluded.contains($0) && !missingAgents.contains($0) && !limitedAgents.contains($0)
                && UsagePressure.available(usagePressure($0), blockedUntil: limitedUntil[$0], now: now, needsHeadroom: needsHeadroom)
        }
    }

    private func handleQuickFailure(_ error: String) {
        guard AgentUsageLimit.matches(error) else { return fail(error) }
        markLimited(agent)
        guard let turn, !turn.image else { return fail(error) }
        // Both agents out of usage: the message waits for the first reset instead of failing.
        guard let alternative = availableAlternative(excluding: turn.tried) else { return queueUntilReset() }
        activateFallback(alternative, model: nil)
        dispatchQuickTurn()
    }

    /// Switches to the other agent when one hits its usage limit, at the same level of intelligence and effort
    /// (model nil: the equivalent model is chosen). The answer carries a visible notice of the switch.
    private func activateFallback(_ alternative: AIAgent, model: String?, reason: String? = nil) {
        let previous = agent
        if preferredRoute == nil {
            preferredRoute = ChatRecoveryRoute(agent: previous, model: self.model, effort: effort,
                                               blockedUntil: limitedUntil[previous])
        }
        let route = model.map { (model: $0, effort: effort) } ?? equivalentRoute(from: previous, model: self.model, to: alternative)
        // What was already written stays on screen: the next agent continues it.
        flush?.cancel()
        flushPending()
        depth = .quick
        effort = route.effort
        setRoute(agent: alternative, model: route.model)
        let notice = String(format: L("%@ · continuing with %@ · conversation kept"),
                            reason ?? String(format: L("%@ usage limit reached"), previous.title), routeTitle(alternative, route.model))
        if let i = messages.indices.last, messages[i].role == .assistant {
            messages[i].switchNotice = notice
            turn?.partial = messages[i].text
        }
        firstTextAt = nil
        activity = nil
    }

    private static var basePrompt: String { "You are a chat assistant built into the Mac's notch. " + AnswerLanguage.instruction + " Be brief and directly useful." + AnswerStyle.current.instruction + " Use Markdown when it helps: headings, lists, tables, code blocks with a language tag. To show a chart, a diagram or a drawing, put it in the answer as a ```svg block (interactivity allowed: <title> tooltips, CSS :hover), a ```mermaid block, a ```vega-lite JSON block or a ```html block; Notch displays them live. Never give only a file path for a visual. If you also save it as a file, Notch shows the file too: do not add a link or tell the user to open it elsewhere." }
    /// Consigne selon les accès : sans web ni terminal, aucun outil ; avec le web, sources citées ;
    /// avec le terminal, commandes sur le Mac, chacune approuvée par l'utilisateur.
    private func systemPrompt(web: Bool, terminal: Bool) -> String {
        var prompt = Self.basePrompt
        if web { prompt += " When the question is about recent or verifiable facts, search the web, then cite your sources as Markdown links." }
        if terminal {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            prompt += """
             You can act on the user's Mac (macOS, zsh) by running shell commands. The user approves every command in the notch before it runs, and may deny it: then do not retry it, say what you could not do. Your working directory is a scratch folder; the user's home is \(home), so use absolute paths. Say in one short sentence what you are about to do, then run one command at a time. Prefer safe, reversible commands. Never use sudo, never delete or overwrite data, and never change system settings unless the user explicitly asked for it. When done, report the result briefly.
            """
        }
        if turn?.browser == true, agent == .claudeCode {
            // Notch shows the page in the answer from Claude in Chrome's screenshots: one per page change keeps the
            // user's live view current without flooding the conversation with images.
            prompt += " The user follows your browsing in a live view built from your screenshots: after you open a page or do an action that changes it (click, typing, submitting), take one screenshot with the computer tool (action screenshot) before going on. One per change, never several in a row."
        }
        if turn?.browser == true, agent == .codex {
            prompt += " You drive the user's own Chrome with the notch_browser tools (Playwright): navigate, take a snapshot to read the page, then click or type on elements from the snapshot. It is the user's browser, with their tabs and sign-ins: never close tabs you did not open. Within this conversation the tab you used before stays open and current: carry on in it (navigate it to the next page) rather than opening a new tab. Open a new tab only for a page unrelated to the ones already open, or when you need to keep a page while viewing another."
        }
        if turn?.browser == true {
            prompt += " You can use the user's web browser with your browser tools: open and read pages, and when the user asks, click, type and fill forms. Reading runs freely; every action that clicks, types, sends or runs a script waits for the user's approval in the notch, and may be denied: then do not retry it. Say in one short sentence what you are about to do. Never enter passwords or payment details, never confirm a purchase, a payment, a deletion or a message to someone without the user's explicit instruction in this conversation; stop and ask instead. When done, report what you did and what you found, with the page links."
        }
        if turn?.assistant == true { prompt += AssistantMode.instructions }
        if !web && !terminal && turn?.browser != true { prompt += " Do not use any tool." }
        return prompt
    }

    private func sendClaude(_ text: String, web: Bool, terminal: Bool, attachments: [URL] = []) {
        claudeUsage = ClaudeUsageStream()
        // Modèle changé (niveau relevé) : la session repart avec le nouveau modèle, contexte conservé (--resume).
        if process?.isRunning == true, runningModel != model || runningWeb != web
            || runningTerminal != terminal || runningEffort != effort || runningBrowser != (turn?.browser == true)
            || runningLanguage != AnswerLanguage.current || runningStyle != AnswerStyle.current {
            // The answer language is in the session's instructions: a change starts a new session.
            stopProcess(immediately: true)
        }
        if process == nil || process?.isRunning != true { startClaude(web: web, terminal: terminal) }
        // Images go as base64 blocks before the text, as the Messages API recommends.
        var content: [[String: Any]] = attachments.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": data.base64EncodedString()]]
        }
        content.append(["type": "text", "text": text])
        let line: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
        guard let input, let data = try? JSONSerialization.data(withJSONObject: line) else { return }
        do { try input.write(contentsOf: data + Data("\n".utf8)) }
        catch { return handleQuickFailure(L("Claude Code stopped.")) }
        resetIdleTimer()
    }

    private func startClaude(web: Bool, terminal: Bool) {
        guard let path = CLIRunner.executable("claude") else { return fail(L("Claude Code is not installed.")) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.currentDirectoryURL = CLIRunner.workspace
        p.environment = CLIRunner.environment
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages",
                    "--verbose", "--settings", "{\"disableAllHooks\":true,\"alwaysThinkingEnabled\":true}",
                    "--system-prompt", systemPrompt(web: web, terminal: terminal)]
        var denied = ["NotebookEdit", "Task", "Agent"]
        let browser = turn?.browser == true
        // Lean: no MCP server but Claude in Chrome (--chrome) when the browser is on, and only the built-in tools
        // this turn may use. Measured: ~77k tokens for a web question before, ~10k after.
        let tools = (web ? ["WebSearch", "WebFetch"] : []) + (terminal ? ["Bash", "Read", "Edit", "Write", "Glob", "Grep"] : [])
        args += CLIRunner.leanClaude(tools: tools)   // approvals still reach Notch (checked: Bash asks over stdio)
        args += ["--autocompact", String(CLIRunner.compactAt)]
        if web { args += ["--allowedTools", "WebSearch WebFetch"] } else { denied += ["WebFetch", "WebSearch"] }
        // Reasoning summaries for the chat's "Thinking" section (without it, the thinking text comes empty).
        args += ["--thinking-display", "summarized"]
        if browser {
            // Claude in Chrome: reading tools run freely, actions come to the chat for approval.
            args += ["--chrome", "--allowedTools", Self.browserReadTools.map { "mcp__claude-in-chrome__" + $0 }.joined(separator: " ")]
        }
        if terminal || browser {
            // Each permission prompt comes to Notch as a `can_use_tool` control request on stdout (answered on stdin).
            // Manual mode: nothing that changes the Mac runs without the user's click.
            args += ["--permission-mode", "manual", "--permission-prompt-tool", "stdio"]
        }
        if !terminal {
            denied = ["Bash", "Edit", "Write", "Read", "Glob", "Grep"] + denied
        }
        args += ["--disallowedTools", denied.joined(separator: " ")]
        if !model.isEmpty { args += ["--model", model] }
        if let value = effort.argument { args += ["--effort", value] }
        if let sessionID { args += ["--resume", sessionID] }   // reprise d'une conversation gardée
        p.arguments = args
        let out = Pipe(), inp = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardInput = inp
        p.standardError = err
        buffer = Data()
        claudeErrors = Data()
        out.fileHandleForReading.readabilityHandler = { [weak self, weak p] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, let p, self.process === p else { return }
                self.consume(chunk)
            }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self, weak p] handle in
            let chunk = handle.availableData
            DispatchQueue.main.async {
                guard let self, let p, self.process === p else { return }
                self.claudeErrors = Data((self.claudeErrors + chunk).suffix(4096))
            }
        }
        p.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async {
                out.fileHandleForReading.readabilityHandler = nil
                err.fileHandleForReading.readabilityHandler = nil
                guard let self, self.process === ended else { return }
                self.consume(out.fileHandleForReading.readDataToEndOfFile())
                guard self.process === ended else { return }
                let details = self.claudeErrors + err.fileHandleForReading.readDataToEndOfFile()
                self.process = nil
                self.input = nil
                if self.state == .waiting, self.turn?.tried.contains(.claudeCode) == true {
                    let error = String(decoding: details, as: UTF8.self)
                    self.handleQuickFailure(AgentUsageLimit.matches(error) ? error : L("Claude Code stopped."))
                }
            }
        }
        do { try p.run() } catch { return fail(String(format: L("Could not launch Claude Code: %@"), error.localizedDescription)) }
        process = p
        runningModel = model
        runningWeb = web
        runningTerminal = terminal
        runningBrowser = turn?.browser == true
        runningEffort = effort
        runningLanguage = AnswerLanguage.current
        runningStyle = AnswerStyle.current
        input = inp.fileHandleForWriting
    }

    private func consume(_ chunk: Data) {
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let event = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            ClaudeModels.observe(event, alias: runningModel ?? model)
            if let (model, delta) = claudeUsage.consume(event) {
                ModelUsage.shared.add(delta, agent: .claudeCode, model: model)
                addTokens(delta)
            }
            for limit in ClaudeUsageStream.limits(event) { ModelUsage.shared.updateLimit(limit, agent: .claudeCode) }
            switch event["type"] as? String {
            case "system":
                if let id = event["session_id"] as? String { sessionID = id }
            case "assistant":
                for block in (event["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                where block["type"] as? String == "tool_use" && block["name"] as? String != "ToolSearch" {
                    if (block["name"] as? String)?.hasPrefix("mcp__claude-in-chrome__") == true,
                       let page = (block["input"] as? [String: Any])?["url"] as? String { lastBrowserPage = page }
                    recordTool(ToolTrace.claude(name: block["name"] as? String ?? "tool", input: block["input"] as? [String: Any] ?? [:]),
                               id: block["id"] as? String)
                }
            case "user":
                for block in (event["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                where block["type"] as? String == "tool_result" {
                    if let id = block["tool_use_id"] as? String, let output = ToolTrace.resultText(block["content"]) {
                        recordToolOutput(id: id, output)
                    }
                    if turn?.browser == true { showClaudePage(block["content"]) }
                }
            case "control_request":
                handleControlRequest(event)
            case "control_cancel_request":
                if let id = event["request_id"] as? String { dropApproval(id) }
            case "stream_event":
                // Text after a tool call starts a new paragraph (otherwise "…the page.I clicked…").
                if let e = event["event"] as? [String: Any], e["type"] as? String == "content_block_start",
                   (e["content_block"] as? [String: Any])?["type"] as? String == "text" {
                    let written = (messages.last?.text ?? "") + pending
                    if !written.isEmpty, !written.hasSuffix("\n") { appendText("\n\n") }
                }
                if let e = event["event"] as? [String: Any], e["type"] as? String == "content_block_start",
                   let block = e["content_block"] as? [String: Any], block["type"] as? String == "tool_use" {
                    switch block["name"] as? String {
                    case "WebSearch": activity = L("Searching the web…")
                    case "WebFetch": activity = L("Reading a web page…")
                    case "Bash": activity = L("Preparing a command…")
                    case "Edit", "Write": activity = L("Preparing a file change…")
                    case let name? where name.hasPrefix("mcp__claude-in-chrome__"): activity = L("Using the browser…")
                    default: break
                    }
                }
                if let e = event["event"] as? [String: Any], e["type"] as? String == "content_block_delta",
                   let d = e["delta"] as? [String: Any], d["type"] as? String == "text_delta", let t = d["text"] as? String {
                    appendText(t)
                }
                if let e = event["event"] as? [String: Any], e["type"] as? String == "content_block_delta",
                   let d = e["delta"] as? [String: Any], d["type"] as? String == "thinking_delta", let t = d["thinking"] as? String {
                    appendThinking(t)
                }
            case "result":
                if let id = event["session_id"] as? String { sessionID = id }
                guard state == .waiting, turn?.tried.contains(.claudeCode) == true else { continue }
                if event["is_error"] as? Bool == true || (event["subtype"] as? String)?.hasPrefix("error") == true {
                    let result = event["result"] as? String
                    let errors = (event["errors"] as? [String])?.joined(separator: "\n")
                    handleQuickFailure(result ?? errors ?? L("Claude Code error."))
                    return
                }
                else { finishTurn() }
            default: break
            }
        }
    }

    private func sendCodex(_ text: String, web: Bool, terminal: Bool, attachments: [URL] = []) {
        guard let id = attemptID else { return }
        if terminal || turn?.browser == true, !FileManager.default.isExecutableFile(atPath: CLIRunner.codexApprovalHook.path) {
            return fail(L("Terminal with Codex needs Notch's approval hook: run ./install.sh again."))
        }
        let conversation = conversationID
        let folder: URL?
        let prompt: String
        if turn?.image == true {
            guard let output = try? ChatImage.prepare(conversation, turn: id) else { return fail(L("Could not prepare the image folder.")) }
            folder = output
            activity = L("Creating an image with Codex…")
            prompt = Self.basePrompt + """

            Create the requested image. Use the built-in image generation tool if available for still images and local tools to render animated GIFs. Write the final PNG, JPEG or GIF directly in the current working directory. When the user asks for an SVG or a vector drawing, write a self-contained .svg file instead (no external fonts, images or scripts). If a tool returns its image elsewhere, copy the actual file here. Keep other assets in a subdirectory. Confirm the final file exists and is non-empty before announcing success. If you cannot produce a file, explain why.

            """ + text
        } else {
            folder = nil
            prompt = systemPrompt(web: web, terminal: terminal) + "\n\n" + text
        }
        let browser = folder == nil && turn?.browser == true
        if browser {
            // The conversation's browser server keeps Codex in the same Chrome tab from one turn to the next.
            CodexBrowser.endpoint(for: conversation) { [weak self] server in
                guard let self, self.attemptID == id, self.state == .waiting else { return }
                self.launchCodex(id: id, prompt: prompt, web: web, terminal: terminal, browser: true, browserServer: server,
                                 folder: folder, attachments: attachments)
            }
        } else {
            launchCodex(id: id, prompt: prompt, web: web, terminal: terminal, browser: false, browserServer: nil,
                        folder: folder, attachments: attachments)
        }
    }

    private func launchCodex(id: UUID, prompt: String, web: Bool, terminal: Bool, browser: Bool, browserServer: URL?,
                             folder: URL?, attachments: [URL]) {
        let conversation = conversationID
        let runner = CLIRunner()
        codexRunner = runner
        runner.runCodexChat(text: prompt, model: model, resume: sessionID, web: folder == nil && web,
                            terminal: folder == nil && terminal, browser: browser, browserServer: browserServer,
                            effort: effort.argument, imageFolder: folder, images: attachments,
                            onThread: { [weak self] thread in DispatchQueue.main.async {
                                guard let self, self.attemptID == id else { return }
                                self.sessionID = thread
                            } },
                            onText: { [weak self] text in DispatchQueue.main.async {
                                guard let self, self.attemptID == id, self.state == .waiting else { return }
                                // Codex app directives (`::browser-complete{…}`) mean nothing outside its app.
                                let clean = text.replacing(#/(?m)^[ \t]*::[a-z][a-z-]*\{[^}\n]*\}[ \t]*\n?/#, with: "")
                                if !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.appendText(clean) }
                            } },
                            onTool: { [weak self] trace in DispatchQueue.main.async {
                                guard let self, self.attemptID == id, self.state == .waiting else { return }
                                self.recordTool(trace)
                                if browser, trace.summary.hasPrefix("Tool: notch_browser.") { CodexBrowser.join(conversation) }
                                if browser, Self.changesPage(trace.summary) { self.captureCodexPage(conversation: conversation) }
                            } },
                            onUsage: { [weak self] delta in DispatchQueue.main.async {
                                guard let self, self.attemptID == id else { return }
                                self.addTokens(delta)
                            } },
                            onThinking: { [weak self] text in DispatchQueue.main.async {
                                guard let self, self.attemptID == id, self.state == .waiting else { return }
                                let current = self.messages.last?.thinking ?? ""
                                self.appendThinking((current.isEmpty ? "" : "\n\n") + text)
                            } },
                            onFinish: { [weak self] error in
                                let images = folder.map { ChatImage.find(in: $0, conversation: conversation, turn: id) }
                                DispatchQueue.main.async {
                                    guard let self, self.attemptID == id, self.state == .waiting else {
                                        if folder != nil { ChatImage.remove(conversation, turn: id) }
                                        return
                                    }
                                    self.codexRunner = nil
                                    if let error {
                                        if folder != nil { ChatImage.remove(conversation, turn: id) }
                                        self.handleQuickFailure(error)
                                    } else if let images, images.isEmpty {
                                        ChatImage.remove(conversation, turn: id)
                                        self.discardPendingText()
                                        if let i = self.messages.indices.last { self.messages[i].text = "" }
                                        self.fail(L("Codex did not produce a supported image file."))
                                    } else {
                                        if let images, let i = self.messages.indices.last { self.messages[i].images = images }
                                        self.finishTurn()
                                    }
                                }
                            })
    }

    // MARK: Terminal: approvals

    /// Claude Code asks before a tool call (`--permission-prompt-tool stdio`): Notch answers on the session's stdin.
    private func handleControlRequest(_ event: [String: Any]) {
        guard let requestID = event["request_id"] as? String else { return }
        let request = event["request"] as? [String: Any] ?? [:]
        let session = process
        let reply: ([String: Any]) -> Void = { [weak self] response in
            guard let self, let session, self.process === session, let input = self.input else { return }
            let line: [String: Any] = ["type": "control_response", "response": response]
            guard let data = try? JSONSerialization.data(withJSONObject: line) else { return }
            try? input.write(contentsOf: data + Data("\n".utf8))
        }
        guard request["subtype"] as? String == "can_use_tool" else {
            return reply(["subtype": "error", "request_id": requestID, "error": "Unsupported request"])
        }
        let tool = request["tool_name"] as? String ?? "tool"
        let toolInput = request["input"] as? [String: Any] ?? [:]
        requestApproval(id: requestID, agent: .claudeCode, tool: tool, input: toolInput) { outcome in
            let decision: [String: Any] = outcome.isAllowed
                ? ["behavior": "allow", "updatedInput": toolInput]
                : ["behavior": "deny", "message": outcome.agentMessage]
            reply(["subtype": "success", "request_id": requestID, "response": decision])
        }
    }

    /// Codex asks through its `PreToolUse` hook (`tools/codex-approval`, bus route `POST /chat/approval`).
    /// Only the chat's own Codex session, running in Notch's workspace during a Terminal answer, may be approved.
    func handleCodexHook(_ payload: [String: Any], respond: @escaping ([String: Any]) -> Void) {
        let answer: (ApprovalOutcome) -> Void = { outcome in
            var output: [String: Any] = ["hookEventName": "PreToolUse", "permissionDecision": outcome.isAllowed ? "allow" : "deny"]
            if !outcome.isAllowed { output["permissionDecisionReason"] = outcome.agentMessage }
            respond(["hookSpecificOutput": output])
        }
        let tool = payload["tool_name"] as? String ?? "tool"
        guard agent == .codex else {
            return rejectAutomatically(tool, reason: L("the chat is now answering with another agent, so this Codex request could not be shown."), answer)
        }
        // Two separate checks. The session: the request must come from this chat's Codex thread (its session id),
        // not from another Codex. The folder: the workspace or one of its subfolders, never a path outside it.
        let session = payload["session_id"] as? String
        if let session, let thread = sessionID, session != thread {
            return rejectAutomatically(tool, reason: L("the request came from another Codex session than this chat's, so Notch did not show it."), answer)
        }
        guard CLIRunner.isInsideWorkspace(payload["cwd"] as? String) else {
            return rejectAutomatically(tool, reason: String(format: L("the request did not come from Notch's chat session (folder %@), so Notch did not show it."),
                                                            payload["cwd"] as? String ?? "?"), answer)
        }
        requestApproval(agent: .codex, tool: tool, input: payload["tool_input"] as? [String: Any] ?? [:], respond: answer)
    }

    private func requestApproval(id: String = UUID().uuidString, agent: AIAgent, tool: String, input: [String: Any],
                                 respond: @escaping (ApprovalOutcome) -> Void) {
        guard state == .waiting, turn != nil else {
            return rejectAutomatically(tool, reason: L("the chat was not answering a message any more (answer finished, stopped or chat closed)."), respond)
        }
        guard self.agent == agent else {
            return rejectAutomatically(tool, reason: L("the chat is now answering with another agent, so this request could not be shown."), respond)
        }
        guard turn?.terminal == true || turn?.browser == true else {
            return rejectAutomatically(tool, reason: L("Terminal and Browser are off for this message, so Notch cannot ask you. Turn on Terminal or Browser under the message field, then ask again."), respond)
        }
        if allowAllTools || Self.isPassiveBrowserCall(tool: tool, input: input)
            || ApprovalRules.shared.matches(tool: tool, input: input)
            || turn?.assistant == true && AssistantMode.autonomy.allows(tool: tool, input: input) { return respond(.allowed) }
        approvals.append(ToolApproval(id: id, agent: agent, tool: tool, detail: Self.describe(tool: tool, input: input), respond: respond,
                                      rule: ApprovalRules.rule(tool: tool, input: input)))
        let timeout = DispatchWorkItem { [weak self] in self?.settle(id, .timedOut) }
        approvalTimeouts[id] = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.approvalWindow, execute: timeout)
        activity = L("Waiting for your approval…")
    }

    /// The user's answer. `always`: the rest of this conversation runs without asking (pending requests included).
    func decide(_ id: String, allow: Bool, always: Bool = false) {
        settle(id, allow ? .allowed : .denied, always: always)
    }

    /// Ends a request shown on a card. Every refusal that is not the user's click is recorded and shown as such.
    private func settle(_ id: String, _ outcome: ApprovalOutcome, always: Bool = false) {
        guard let index = approvals.firstIndex(where: { $0.id == id }) else { return }
        let approval = approvals.remove(at: index)
        approvalTimeouts.removeValue(forKey: id)?.cancel()
        approval.respond(outcome)
        let allow = outcome.isAllowed
        switch outcome {
        case .denied: recordTool(ToolTrace(summary: "Denied by you: " + approval.tool, output: approval.detail))
        case .timedOut:
            recordTool(ToolTrace(summary: "Expired without an answer (10 min): " + approval.tool, output: approval.detail))
            show(L("A request waited 10 minutes without an answer: it was withdrawn. Ask again to retry."), seconds: 20)
        default: break
        }
        if allow && always {
            allowAllTools = true
            approvals.map(\.id).forEach { decide($0, allow: true) }
        }
        if approvals.isEmpty, state == .waiting {
            activity = allow ? L("Running…") : nil
        }
    }

    /// The agent withdrew its request (answer stopped on its side).
    private func dropApproval(_ id: String) {
        approvalTimeouts.removeValue(forKey: id)?.cancel()
        approvals.removeAll { $0.id == id }
    }

    private func denyPendingApprovals() {
        approvals.map(\.id).forEach { settle($0, .withdrawn) }
    }

    /// Rejected without showing a card: the agent gets the real reason, and the chat shows it with what to do.
    private func rejectAutomatically(_ tool: String, reason: String, _ respond: (ApprovalOutcome) -> Void) {
        respond(.automatic(reason))
        recordTool(ToolTrace(summary: "Rejected automatically, you were not asked: " + tool, output: reason))
        show(String(format: L("Notch rejected a %@ request without asking you: %@"), tool, reason), seconds: 20)
    }

    /// Claude in Chrome tools that only look: no approval needed.
    static let browserReadTools = ["tabs_context_mcp", "tabs_create_mcp", "navigate", "read_page", "get_page_text", "find",
                                   "list_connected_browsers", "select_browser", "switch_browser", "read_console_messages",
                                   "read_network_requests", "resize_window"]

    /// Screenshots, scrolling, waiting and zooming change nothing: they run without asking.
    static func isPassiveBrowserCall(tool: String, input: [String: Any]) -> Bool {
        if tool.hasPrefix("mcp__claude-in-chrome__"), browserReadTools.contains(String(tool.dropFirst("mcp__claude-in-chrome__".count))) { return true }
        // Playwright MCP (Codex in Notch): navigating, reading, snapshots and screenshots run freely.
        if tool.hasPrefix("mcp__notch_browser__") {
            let name = tool.dropFirst("mcp__notch_browser__".count)
            return ["browser_navigate", "browser_navigate_back", "browser_snapshot", "browser_take_screenshot", "browser_tabs",
                    "browser_wait_for", "browser_console_messages", "browser_network_requests", "browser_resize", "browser_hover",
                    "browser_install"].contains(String(name))
        }
        // Codex's browser runs JavaScript against the page: opening, reading and screenshots run freely, any
        // script that clicks, types, fills, presses, uploads or evaluates code in the page asks first.
        if tool.hasPrefix("mcp__cua_repl"), let code = input["code"] as? String {
            let acting = #/(?i)\.(click|dblclick|type|fill|press|keyboard|mouse|selectOption|check|uncheck|upload|setInputFiles|evaluate|dispatchEvent|drag|tap|submit|focus|setValue|clear|goBack|goForward|close)\b/#
            return code.firstMatch(of: acting) == nil
        }
        guard tool == "mcp__claude-in-chrome__computer", let action = input["action"] as? String else { return false }
        return ["screenshot", "scroll", "scroll_to", "wait", "zoom", "hover", "mouse_move"].contains(action)
    }

    /// Text shown for approval: exactly what would run, capped for display.
    static func describe(tool: String, input: [String: Any]) -> String {
        var text: String
        if tool.hasPrefix("mcp__notch_browser__") {
            let name = String(tool.dropFirst("mcp__notch_browser__browser_".count))
            let parts: [String?] = [name, input["element"] as? String, input["url"] as? String,
                                    (input["text"] ?? input["values"]).map { "“\($0)”" }, input["function"] as? String]
            text = parts.compactMap { $0 }.joined(separator: " · ")
        } else if tool.hasPrefix("mcp__cua_repl"), let code = input["code"] as? String {
            text = (input["title"] as? String).map { $0 + "\n\n" } ?? ""
            text += code
        } else if tool.hasPrefix("mcp__claude-in-chrome__") {
            // Browser action in plain words: what, where, and the text that would be typed.
            let name = String(tool.dropFirst("mcp__claude-in-chrome__".count))
            let parts: [String?] = [input["action"] as? String ?? name, input["url"] as? String, input["ref"].map { "element \($0)" },
                                    (input["coordinate"] as? [Any]).map { "at " + $0.map { "\($0)" }.joined(separator: ", ") },
                                    (input["text"] ?? input["value"]).map { "“\($0)”" }, input["code"] as? String ?? input["script"] as? String]
            text = parts.compactMap { $0 }.joined(separator: " · ")
        } else if let command = input["command"] as? String {
            text = command
        } else if let path = input["file_path"] as? String {
            text = path
            if let content = (input["content"] ?? input["new_string"]) as? String { text += "\n\n" + content }
        } else if let patch = (input["patch"] ?? input["input"]) as? String {
            text = patch
        } else if let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]) {
            text = String(decoding: data, as: UTF8.self)
        } else {
            text = tool
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > 4000 ? String(text.prefix(4000)) + "\n…" : text
    }

    // MARK: Vérifié, Débat, Second avis

    /// Question posée en mode Vérifié ou Débat (appels ponctuels ; les derniers échanges servent de contexte).
    private func runDebate(question: String) {
        label = depth == .debate ? L("Debate · Claude and Codex") : L("Verified · Claude, reviewed by Codex")
        startEngine(depth, question: contextualPrompt(question))
    }

    /// Second avis sur la dernière réponse : l'autre agent la relit et la corrige si besoin.
    func secondOpinion() {
        guard state != .waiting, multiAgentUnavailable == nil, let last = messages.lastIndex(where: { $0.role == .assistant }),
              let question = messages[..<last].last(where: { $0.role == .user })?.promptText else { return }
        let answer = messages[last].text
        messages.append(ChatMessage(role: .assistant, text: ""))
        state = .waiting
        let author = messages[last].provider.flatMap(AIAgent.init(rawValue:)) ?? agent
        let reviewer: AIAgent = author == .codex ? .claudeCode : .codex
        activity = String(format: L("%@ is reviewing the answer…"), reviewer.title)
        let engine = DebateEngine()
        self.engine = engine
        publishProgress(String(format: L("Second opinion: %@ is reviewing…"), reviewer.title))
        engine.review(question: question, answer: answer, reviewer: reviewer, web: webAccess) { [weak self] result, error in
            self?.debateFinished(result, error)
        }
    }

    private func startEngine(_ depth: AnswerDepth, question: String) {
        let engine = DebateEngine()
        self.engine = engine
        engine.onPhase = { [weak self] phase in
            self?.activity = phase
            self?.publishProgress(phase)
        }
        engine.onStep = { [weak self] step in
            guard let self, let i = self.messages.indices.last, self.messages[i].role == .assistant else { return }
            var steps = self.messages[i].debateLive ?? []
            if let k = steps.firstIndex(where: { $0.id == step.id }) { steps[k] = step } else { steps.append(step) }
            self.messages[i].debateLive = steps
        }
        engine.run(depth, question: question, web: webAccess) { [weak self] result, error in
            self?.debateFinished(result, error)
        }
    }

    private func debateFinished(_ result: DebateResult?, _ error: String?) {
        let limited = engine?.limitedAgents ?? []
        let partial = engine?.partialAnswer
        engine = nil
        activity = nil
        for agent in limited { markLimited(agent) }
        guard let result else {
            store?.remove("notch-debate")
            if !limited.isEmpty, turn != nil {
                depth = .quick
                if let alternative = availableAlternative(excluding: []) {
                    activateFallback(alternative, model: partial?.agent == alternative ? partial?.model ?? alternative.model : alternative.model)
                    if let partial, partial.agent == alternative {
                        if !needsHistory { retireSession() }
                        appendText(partial.text)
                        return finishTurn(usedNativeSession: false)
                    }
                    return dispatchQuickTurn()
                }
            }
            return fail(error ?? L("The debate did not complete."))
        }
        if messages.last?.role == .assistant, messages.last?.text.isEmpty == true { messages.removeLast() }
        messages.append(ChatMessage(role: .assistant, text: result.answer, debate: result))
        retireSession()
        turn = nil
        state = .idle
        if kept { persist() }
        var input = ActivityInput(title: result.agreement ? L("Claude and Codex agree") : L("Claude and Codex disagree"))
        input.source = "claude-code"
        input.kind = result.agreement ? "agent.done" : "power.below"
        input.icon = result.agreement ? "checkmark.seal.fill" : "exclamationmark.bubble.fill"
        input.status = .done
        input.subtitle = String(format: L("%@ · %.0f s · %d calls"), result.finalAnswer ?? L("answer ready"), result.seconds, result.calls)
        input.peek = !open
        input.ttl = 600
        input.actions = [ActivityAction(label: L("View"), url: "notch://chat")]
        store?.upsert(id: "notch-debate", input)
    }

    /// Avancement visible dans l'encoche même île fermée.
    private func publishProgress(_ phase: String) {
        var input = ActivityInput(title: L("Debate in progress"))
        input.source = "claude-code"
        input.kind = "agent.working"
        input.status = .working
        input.subtitle = phase
        store?.upsert(id: "notch-debate", input)
    }

    /// Stops the answer being written (the text already received is kept).
    func stop() {
        guard state == .waiting else { return }
        queueWork?.cancel()
        queueWork = nil
        queuedUntil = nil
        denyPendingApprovals()
        if engine != nil { cancelDebate(); store?.remove("notch-debate") }
        attemptID = nil
        codexRunner?.cancel()
        codexRunner = nil
        if agent == .claudeCode { stopProcess(immediately: true) }
        retireSession()
        finishTurn(usedNativeSession: false, completed: false)
        if messages.last?.role == .assistant, messages.last?.text.isEmpty == true { messages.removeLast() }
    }

    /// Asks the last question again (same depth, current model).
    func regenerate() {
        guard state != .waiting, let u = messages.lastIndex(where: { $0.role == .user }) else { return }
        let question = messages[u]
        // Generated images go; the images you gave stay and are sent again.
        let imageTurns = messages[u...].filter { $0.role == .assistant }.flatMap { $0.images ?? [] }.map(\.turn)
        imageTurns.forEach { ChatImage.remove(conversationID, turn: $0) }
        handoffRunner?.cancel()
        handoffRunner = nil
        if handoffCovers > u {
            handoffNote = nil
            handoffCovers = 0
        }
        messages.removeSubrange(u...)
        retireSession()
        send(question.text, clipboard: question.clipboard, quickAction: question.quickAction,
             document: question.document, image: question.imageRequest == true, images: question.images ?? [])
    }

    /// Your message, rewritten: the conversation restarts from it, as in ChatGPT and Claude (the answers after it
    /// go and the agent answers the new wording; the files you attached stay).
    func editMessage(_ id: UUID, text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard state != .waiting, !t.isEmpty, let u = messages.firstIndex(where: { $0.id == id && $0.role == .user }) else { return }
        let question = messages[u]
        dropFrom(u)
        send(t, clipboard: question.clipboard, quickAction: question.quickAction,
             document: question.document, image: question.imageRequest == true, images: question.images ?? [])
    }

    /// Your message and the answer to it, removed. The agent starts again from the conversation as it now is.
    func deleteMessage(_ id: UUID) {
        guard state != .waiting, let u = messages.firstIndex(where: { $0.id == id && $0.role == .user }) else { return }
        let end = messages[(u + 1)...].firstIndex { $0.role == .user } ?? messages.endIndex
        let removed = messages[u..<end]
        removed.filter { $0.role == .assistant }.flatMap { $0.images ?? [] }.map(\.turn).forEach { ChatImage.remove(conversationID, turn: $0) }
        if handoffCovers > u { handoffNote = nil; handoffCovers = 0 }
        messages.removeSubrange(u..<end)
        retireSession()
        if messages.isEmpty {
            saved.removeAll { $0.id == conversationID }
            writeSaved()
        } else if kept {
            persist()
        }
    }

    /// Everything from message `u` on goes (generated images too), and the agent's session with it.
    private func dropFrom(_ u: Int) {
        let imageTurns = messages[u...].filter { $0.role == .assistant }.flatMap { $0.images ?? [] }.map(\.turn)
        imageTurns.forEach { ChatImage.remove(conversationID, turn: $0) }
        handoffRunner?.cancel()
        handoffRunner = nil
        if handoffCovers > u {
            handoffNote = nil
            handoffCovers = 0
        }
        messages.removeSubrange(u...)
        retireSession()
    }

    func copy(_ message: ChatMessage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.text, forType: .string)
    }

    var engineRunning: Bool { engine != nil }

    func cancelDebate() {
        engine?.cancel()
        engine = nil
    }

    // MARK: Affichage (regroupé à 10 fois par seconde au plus)

    private func addTokens(_ delta: TokenCounts) {
        guard let i = messages.indices.last, messages[i].role == .assistant else { return }
        var tokens = messages[i].tokens ?? TurnTokens()
        tokens.add(delta)
        messages[i].tokens = tokens
    }

    /// After an answer: a turn that read much more than the conversation's usual, with little of it from the cache,
    /// is flagged (the cache was probably lost: new session, changed instructions or tools, or a long pause).
    private func checkTokenUse() {
        guard let i = messages.indices.last, messages[i].role == .assistant, let t = messages[i].tokens else { return }
        let earlier = messages.dropLast().compactMap(\.tokens).map(\.input).sorted()
        let typical = earlier.isEmpty ? 0 : earlier[earlier.count / 2]
        guard t.input >= 30_000, t.cacheShare < 0.3, typical == 0 || t.input > typical * 2 else { return }
        let alert = String(format: L("%@ tokens read, only %d %% from the cache: this answer used much more of your limit than usual (cache lost: new session, changed tools, or a long pause)."),
                           t.input.formatted(.number.notation(.compactName)), Int((t.cacheShare * 100).rounded()))
        messages[i].tokenAlert = alert
        show(alert, seconds: 15)
    }

    /// Reasoning as it comes; the time spent thinking stops at the first words of the answer.
    private func appendThinking(_ t: String) {
        guard let i = messages.indices.last, messages[i].role == .assistant else { return }
        if messages[i].thinking == nil { thinkingStart = Date() }
        messages[i].thinking = (messages[i].thinking ?? "") + t
        activity = nil
    }

    private func appendText(_ t: String) {
        // End-to-end tests: `e2eLimitAfterText = <agent>` cuts this agent's answer after its first words with a
        // usage-limit error (once), to check the handoff mid-answer.
        if UserDefaults.standard.string(forKey: "e2eLimitAfterText") == agent.rawValue,
           ((messages.last?.text.count ?? 0) + pending.count + t.count) > 40 {
            UserDefaults.standard.removeObject(forKey: "e2eLimitAfterText")
            pending += t
            DispatchQueue.main.async { [weak self] in self?.handleQuickFailure("usage limit reached (simulated by e2e test)") }
            return
        }
        activity = nil
        if let start = thinkingStart, let i = messages.indices.last {
            messages[i].thinkingSeconds = Date().timeIntervalSince(start)
            thinkingStart = nil
        }
        if firstTextAt == nil {
            firstTextAt = Date().timeIntervalSince(turnStart)
            LatencyBench.shared.record(agent: agent, model: model, seconds: firstTextAt!)
        }
        pending += t
        guard flush == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.flushPending() }
        flush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func flushPending() {
        flush = nil
        guard !pending.isEmpty, !messages.isEmpty else { return }
        messages[messages.count - 1].text += pending
        pending = ""
    }

    private func discardPendingText() {
        flush?.cancel()
        flush = nil
        pending = ""
    }

    /// Label of the model behind the current quick answer, shown under the message.
    var modelLabel: String {
        if agent == .codex {
            let id = model.isEmpty ? (CodexConfig.defaultModel ?? "") : model
            let title = CodexConfig.availableModels().first { $0.id == id }?.title ?? (id.isEmpty ? "Codex" : id)
            return title + " · Codex CLI"
        }
        return "Claude " + (ClaudeModels.title(model) ?? (model.isEmpty ? L("default") : TaskRouter.modelTitle(model))) + " · Claude Code CLI"
    }

    private func finishTurn(usedNativeSession: Bool = true, completed: Bool = true) {
        let wasAssistant = turn?.spoken == true
        denyPendingApprovals()
        activity = nil
        flush?.cancel()
        flushPending()
        if let i = messages.indices.last, messages[i].role == .assistant {
            messages[i].model = modelLabel + (effort == .automatic ? "" : " · " + effort.title)
            messages[i].provider = agent.rawValue
            messages[i].seconds = Date().timeIntervalSince(turnStart)
        }
        state = .idle
        turn = nil
        attemptID = nil
        if usedNativeSession {
            if sessionID != nil { needsHistory = false }
            limitedAgents.remove(agent)
            limitedUntil[agent] = nil
        }
        if kept { persist() }
        resetIdleTimer()
        if completed, wasAssistant, let last = messages.last, last.role == .assistant, !last.text.isEmpty {
            if !UserDefaults.standard.bool(forKey: "e2eMute") { Speech.shared.toggle(last.id, text: last.text) }   // answers aloud
        }
        if completed { sendNextQueued() }
        if completed {
            if usedNativeSession { checkTokenUse() }
            prepareHandoffIfNeeded()
            titleIfNeeded()
            knowledgeIfNeeded()
        }
    }

    // MARK: Command progress

    /// The processes of the command the agent is running, watched while Advanced mode shows them.
    let commandMonitor = CommandMonitor()
    var turnUsesTerminal: Bool { turn?.terminal == true }
    var agentPID: Int32? {
        if agent == .codex { return codexRunner?.pid }
        return process?.isRunning == true ? process?.processIdentifier : nil
    }

    // MARK: Side chat

    /// Questions asked aside, per conversation: they see the whole conversation but never enter it (kept while
    /// Notch runs, not saved).
    @Published private(set) var sideThreads: [UUID: [ChatMessage]] = [:]
    @Published private(set) var sideBusy = false
    private var sideRunner: CLIRunner?
    var side: [ChatMessage] { sideThreads[conversationID] ?? [] }

    /// A side question: answered by the conversation's agent on its light model, with the conversation as context.
    func askSide(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !sideBusy else { return }
        let id = conversationID
        let previous = sideThreads[id] ?? []
        sideThreads[id] = previous + [ChatMessage(role: .user, text: question), ChatMessage(role: .assistant, text: "")]
        sideBusy = true
        // The conversation as it is (latest messages first kept), then the side exchange so far.
        var transcript = messages.suffix(40).map { ($0.role == .user ? "User: " : "Assistant: ") + String($0.promptText.prefix(4000)) }
        while transcript.joined().count > 60_000, transcript.count > 2 { transcript.removeFirst() }
        let aside = previous.map { ($0.role == .user ? "Side question: " : "Side answer: ") + $0.text }
        let input = "Main conversation (context only: do not continue it):\n" + transcript.joined(separator: "\n\n")
            + (aside.isEmpty ? "" : "\n\nEarlier side questions:\n" + aside.joined(separator: "\n\n"))
            + "\n\nSide question:\n" + question
        let instructions = Self.basePrompt + " The user asks a side question about the conversation below, without adding it to that conversation. Answer only this question, briefly and precisely, using what the conversation says; explain terms in plain words. Do not use any tool."
        let runner = CLIRunner()
        sideRunner = runner
        let agent = self.agent == .api ? AIAgent.claudeCode : self.agent
        let light = agent == .claudeCode ? "haiku" : (CodexConfig.availableModels().first { $0.id.contains("luna") }?.id ?? "")
        runner.run(agent: agent, model: light, instructions: instructions, input: input, effort: agent == .codex ? "low" : nil,
                   onText: { [weak self] chunk in DispatchQueue.main.async {
                       guard let self, var thread = self.sideThreads[id], let last = thread.indices.last else { return }
                       thread[last].text += chunk
                       self.sideThreads[id] = thread
                   } },
                   onFinish: { [weak self] error in DispatchQueue.main.async {
                       guard let self else { return }
                       self.sideBusy = false
                       self.sideRunner = nil
                       if let error, var thread = self.sideThreads[id], let last = thread.indices.last, thread[last].text.isEmpty {
                           thread[last].text = "⚠️ " + error
                           self.sideThreads[id] = thread
                       }
                   } })
    }

    func clearSide() {
        sideRunner?.cancel()
        sideRunner = nil
        sideBusy = false
        sideThreads[conversationID] = nil
    }

    /// The conversation's glossary, read by the header and the agent; bumped when it changes.
    @Published private(set) var knowledge = KnowledgeGraph()
    /// Glossaries being built or updated (the header shows it for the open conversation).
    @Published private(set) var knowledgeInFlight: Set<UUID> = []
    var knowledgeUpdating: Bool { knowledgeInFlight.contains(conversationID) }

    /// Every few messages, in the background: the new terms of the conversation and their links.
    private func knowledgeIfNeeded() {
        guard Knowledge.enabled, kept, !knowledgeInFlight.contains(conversationID),
              Knowledge.needsUpdate(knowledge, messages: messages) else { return }
        let id = conversationID, count = messages.count
        knowledgeInFlight.insert(id)
        utilityCall(Knowledge.prompt(messages: messages, from: knowledge.covered, known: knowledge)) { [weak self] json in
            guard let self else { return }
            self.knowledgeInFlight.remove(id)
            var graph = id == self.conversationID ? self.knowledge : Knowledge.load(id)
            // A failed attempt still counts as done for these messages: the next try waits for 6 more, instead of
            // spending a call after every answer.
            if let json { Knowledge.merge(json, into: &graph) }
            graph.covered = count
            Knowledge.save(graph, id)
            if id == self.conversationID { self.knowledge = graph }
        }
    }

    /// A correction from the user: the term keeps this definition, or goes away.
    func updateTerm(_ term: KnowledgeTerm, definition: String?) {
        if let definition, !definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let i = knowledge.terms.firstIndex(where: { $0.id == term.id }) {
            knowledge.terms[i].definition = definition.trimmingCharacters(in: .whitespacesAndNewlines)
            knowledge.terms[i].edited = true
        } else if definition == nil {
            knowledge.terms.removeAll { $0.id == term.id }
            knowledge.relations.removeAll { $0.from.lowercased() == term.id || $0.to.lowercased() == term.id }
        }
        Knowledge.save(knowledge, conversationID)
    }

    /// The first message of a conversation: passages of past conversations about the same subject, so the agent
    /// knows what was already said, decided or defined. Only then (later messages have the conversation itself,
    /// and the instructions stay the same for the cache).
    private func memoryFor(_ question: String) -> String? {
        guard Knowledge.memoryEnabled, NotchStore.shared.available,
              messages.filter({ $0.role == .user }).count == 1 else { return nil }
        let titles = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0.title) })
        let hits = NotchStore.shared.related(to: question, excluding: conversationID).filter { titles[$0.conversation] != nil }
        guard !hits.isEmpty else { return nil }
        let lines = hits.map { "- From « \(titles[$0.conversation]!) »: \($0.snippet)" }
        return "Passages from the user's past conversations that may relate to this message (use them only if relevant; they may be outdated, and the user's message prevails):\n" + lines.joined(separator: "\n")
    }

    /// Terms of the same project's other conversations, for the agent.
    private var projectTerms: [KnowledgeTerm] {
        guard let project = currentProject else { return [] }
        return Knowledge.combined(saved.filter { $0.project == project && $0.id != conversationID }).map(\.term)
    }

    /// Near its usage limit, the agent writes a brief for the one that will take over: the user's directives and
    /// preferences, what was decided and learned, the work in progress. Written in the background, once per 6 messages.
    private func prepareHandoffIfNeeded() {
        let writer = agent
        guard handoffRunner == nil, usagePressure(writer).fraction >= Self.handoffThreshold,
              messages.count >= 2, handoffNote == nil || messages.count >= handoffCovers + 6,
              availableAlternative(excluding: [writer]) != nil else { return }
        let transcript = messages.dropFirst(handoffCovers).map { ($0.role == .user ? "User: " : "Assistant: ") + $0.promptText }
            .joined(separator: "\n\n")
        let previous = handoffNote.map { "\n\nEarlier brief to update (keep still-relevant details):\n" + $0 } ?? ""
        let prompt = "You are about to hand this conversation over to another AI assistant, because your usage limit is close. "
            + "Write the handoff brief it needs to continue seamlessly, as if it had been there from the start. Include, when present: "
            + "the user's explicit directives and preferences (language, tone, format, level of detail, things to avoid), facts and "
            + "decisions established, what was tried and what failed, the work in progress and the next steps, open questions. "
            + "Be specific and faithful; do not invent anything. Bullet points, 400 words at most, in English. Output only the brief."
            + previous + "\n\nConversation messages to incorporate:\n" + transcript
        let covers = messages.count
        let conversation = conversationID
        var text = ""
        let runner = CLIRunner()
        handoffRunner = runner
        runner.run(agent: writer, model: model, instructions: "", input: prompt, effort: "medium",
                   onText: { chunk in DispatchQueue.main.async { text += chunk } },
                   onFinish: { [weak self, weak runner] error in DispatchQueue.main.async {
                       guard let self, let runner, self.handoffRunner === runner else { return }
                       self.handoffRunner = nil
                       let brief = text.trimmingCharacters(in: .whitespacesAndNewlines)
                       guard error == nil, !brief.isEmpty, self.conversationID == conversation else { return }
                       self.handoffNote = brief
                       self.handoffCovers = covers
                       if self.kept { self.persist() }
                       self.show(String(format: L("%@ wrote a handoff brief for the other agent (usage near its limit)."), writer.title))
                   } })
    }

    private func fail(_ message: String) {
        denyPendingApprovals()
        flush?.cancel()
        flushPending()
        if messages.last?.role == .assistant, messages.last?.text.isEmpty == true { messages.removeLast() }
        turn = nil
        attemptID = nil
        activity = nil
        state = .failed(message)
        if kept { persist() }
    }

    /// Session Claude Code fermée après 5 min sans message (rien ne reste en mémoire inutilement).
    private func resetIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stopProcess() }
        }
    }

    private func stopProcess(immediately: Bool = false) {
        idleTimer?.invalidate()
        try? input?.close()
        input = nil
        if let p = process, p.isRunning {
            if immediately { p.terminate() }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if p.isRunning { p.terminate() } } }
        }
        process = nil
        runningModel = nil
        runningWeb = nil
        runningTerminal = nil
        runningBrowser = nil
        runningEffort = nil
    }

    // MARK: Historique

    private func persist() {
        guard !messages.isEmpty else { return }
        let previous = saved.first { $0.id == conversationID }
        let first = messages.first { $0.role == .user }.map { $0.text.replacingOccurrences(of: "\n", with: " ") }
        let title = previous?.renamed == true || previous?.titled == true ? previous!.title
            : first.map { String($0.prefix(60)) } ?? "Conversation"
        var c = SavedConversation(id: conversationID, title: title, date: Date(), agent: agent.rawValue, model: model,
                                  sessionID: sessionID, messages: messages, effort: effort)
        c.pinned = previous?.pinned
        c.renamed = previous?.renamed
        c.titled = previous?.titled
        c.project = previous?.project ?? pendingProject
        c.projectManual = previous?.projectManual
        c.handoff = handoffNote
        c.handoffMessageCount = handoffNote == nil ? nil : handoffCovers
        c.preferredRoute = preferredRoute
        if let route = preferredRoute { c.preferredRoute?.blockedUntil = limitedUntil[route.agent] }
        saved.removeAll { $0.id == conversationID }
        saved.insert(c, at: 0)
        writeSaved()
    }

    private func writeSaved() {
        if NotchStore.shared.available { NotchStore.shared.sync(Array(saved.prefix(500))); return }
        if let data = try? JSONEncoder().encode(Array(saved.prefix(500))) { try? data.write(to: storeURL, options: .atomic) }
    }

    /// Efface la trace qu'un agent garde d'une session (fichier de transcription nommé d'après son identifiant).
    nonisolated static func deleteAgentTrace(sessionID: String, agent: AIAgent) {
        DispatchQueue.global(qos: .utility).async {
            // Claude Code: only Notch's workspace projects (never your other projects); Codex: transcript and images.
            for url in ConversationFootprint.traceFiles(session: sessionID, agent: agent) { try? FileManager.default.removeItem(at: url) }
            if agent == .codex {
                let images = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent(".codex/generated_images").appendingPathComponent(sessionID)
                try? FileManager.default.removeItem(at: images)
            }
        }
    }

}
