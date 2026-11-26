import Foundation
import AppKit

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
    @Published private(set) var state: State = .idle
    @Published private(set) var label = ""
    @Published private(set) var kept = false
    @Published var open = false
    @Published private(set) var saved: [SavedConversation] = []
    /// Mode automatique : niveau évalué à chaque message (il ne fait que monter), modèle le plus rapide parmi les adaptés.
    @Published private(set) var auto = false
    @Published private(set) var tier: TaskTier?
    /// Niveau imposé depuis l'en-tête (nil = évaluation automatique).
    @Published var forcedTier: TaskTier?
    /// Accès au web (recherche, lecture de pages) : désactivé par défaut pour garder des réponses rapides.
    @Published var webAccess = UserDefaults.standard.bool(forKey: "chatWebAccess") {
        didSet { UserDefaults.standard.set(webAccess, forKey: "chatWebAccess") }
    }
    /// Ce que l'agent fait pendant l'attente (« Recherche sur le web… »).
    @Published private(set) var activity: String?
    /// Message passager (« Conversation gardée… »).
    @Published private(set) var notice: String?
    private var runningModel: String?
    private var runningWeb: Bool?
    /// Profondeur des prochaines réponses : Rapide (un agent), Vérifié (relu par l'autre), Débat.
    @Published var depth: AnswerDepth = .quick
    /// Pour signaler un débat en cours ou terminé dans l'encoche (île fermée).
    weak var store: ActivityStore?
    private var engine: DebateEngine?
    /// Réponse d'un débat à transmettre à l'agent au prochain message rapide (il n'y a pas assisté).
    private var pendingContext: String?

    private var conversationID = UUID()
    private var agent: AIAgent = .claudeCode
    private var model = ""
    private var sessionID: String?
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var idleTimer: Timer?
    private var turnStart = Date()
    private var firstTextAt: Double?
    private var pending = ""
    private var flush: DispatchWorkItem?
    private var codexRunner: CLIRunner?

    private var storeURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch/conversations.json")
    }

    init() {
        if let data = try? Data(contentsOf: storeURL), let list = try? JSONDecoder().decode([SavedConversation].self, from: data) {
            saved = list
        }
    }

    // MARK: Ouverture et fermeture

    /// Ouvre une nouvelle conversation avec l'agent et le modèle choisis (ou les plus rapides en mode automatique).
    func start(agent: AIAgent, model: String, auto: Bool = false) {
        if !messages.isEmpty { close() }
        self.auto = auto
        tier = nil
        forcedTier = nil
        depth = .quick            // chaque nouvelle conversation repart en mode Rapide
        self.agent = agent == .api ? .claudeCode : agent   // la conversation passe par les abonnements
        self.model = model
        conversationID = UUID()
        sessionID = nil
        kept = false
        messages = []
        state = .idle
        label = auto ? L("Auto · the model adapts to each message")
            : self.agent.title + " · " + (model.isEmpty ? L("default") : (self.agent.models.first { $0.id == model }?.title ?? model))
        open = true
    }

    /// Reprend une conversation gardée : l'agent retrouve sa session et son contexte.
    func resume(_ c: SavedConversation) {
        if !messages.isEmpty { close() }
        agent = AIAgent(rawValue: c.agent) ?? .claudeCode
        model = c.model
        conversationID = c.id
        sessionID = c.sessionID
        auto = false
        tier = nil
        messages = c.messages
        kept = true
        state = .idle
        label = agent.title + " · " + (model.isEmpty ? L("default") : model)
        open = true
    }

    /// Ferme la conversation. Non gardée : rien n'est conservé (trace de l'agent comprise).
    func close() {
        cancelDebate()
        pendingContext = nil
        stopProcess()
        codexRunner?.cancel()
        if kept { persist() } else if let id = sessionID { Self.deleteAgentTrace(sessionID: id, agent: agent) }
        messages = []
        sessionID = nil
        state = .idle
        open = false
    }

    func toggleKeep() {
        kept.toggle()
        if kept {
            persist()
            show(L("Conversation saved. Find it with the History button, or in the Notch menu > Saved conversations."))
        } else {
            saved.removeAll { $0.id == conversationID }
            writeSaved()
            show(L("Conversation removed from history: it will be deleted when closed."))
        }
    }

    /// Active ou coupe le web. Session en cours relancée au prochain message, contexte conservé (--resume).
    func toggleWeb() {
        webAccess.toggle()
        show(webAccess ? L("Web on: the agent can search and read pages (slower answers, ≈ 10 to 15 s).")
                       : L("Web off."))
    }

    private func show(_ text: String) {
        notice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in if self?.notice == text { self?.notice = nil } }
    }

    static var storeFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch")
    }

    func deleteSaved(_ id: UUID) {
        if let c = saved.first(where: { $0.id == id }), let s = c.sessionID {
            Self.deleteAgentTrace(sessionID: s, agent: AIAgent(rawValue: c.agent) ?? .claudeCode)
        }
        saved.removeAll { $0.id == id }
        writeSaved()
    }

    func copyLast() {
        guard let text = messages.last(where: { $0.role == .assistant })?.text else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Envoi

    func send(_ raw: String, attachClipboard: Bool) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, state != .waiting else { return }
        if attachClipboard, let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
            text += "\n\n<clipboard>\n" + clip + "\n</clipboard>"
        }
        messages.append(ChatMessage(role: .user, text: raw.trimmingCharacters(in: .whitespacesAndNewlines)
                                    + (attachClipboard ? "\n📋 " + L("clipboard attached") : "")))
        messages.append(ChatMessage(role: .assistant, text: ""))
        state = .waiting
        turnStart = Date()
        firstTextAt = nil
        if depth != .quick { return runDebate(question: text) }
        if let context = pendingContext {
            text = "Context: the previous answer, obtained by confronting two agents, was:\n" + context + "\n\n" + text
            pendingContext = nil
        }
        if auto, depth == .quick, forcedTier == nil, TaskRouter.classify(action: nil, text: text).0 == .demanding {
            show(L("Demanding question: Debate mode (⌘3) has Claude and Codex challenge each other for a safer answer."))
        }
        if auto {
            // Niveau de la tâche (jamais redescendu dans la conversation), puis le plus rapide des modèles adaptés.
            // Avec le web, chercher et synthétiser des sources demande au moins le niveau standard.
            let minimum = webAccess ? max(tier ?? .standard, .standard) : tier
            let d = TaskRouter.decide(action: nil, text: text, minimum: minimum, forced: forcedTier)
            tier = d.tier
            model = d.model
            agent = .claudeCode
            label = "Auto · \(d.tier.title) → \(TaskRouter.modelTitle(d.model)) · \(d.reason)"
        }
        if agent == .codex { sendCodex(text) } else { sendClaude(text) }
    }

    private static let basePrompt = "You are a chat assistant built into the Mac's notch. Always answer in the language of the user's last message (French or English). Be brief and directly useful. Use Markdown when it helps: headings, lists, tables, code blocks with a language tag."
    /// Consigne selon l'accès au web : sans web, aucun outil ; avec le web, recherche autorisée et sources citées.
    private var systemPrompt: String {
        Self.basePrompt + (webAccess
            ? " When the question is about recent or verifiable facts, search the web, then cite your sources as Markdown links."
            : " Do not use any tool.")
    }

    private func sendClaude(_ text: String) {
        // Modèle changé (niveau relevé) : la session repart avec le nouveau modèle, contexte conservé (--resume).
        if process?.isRunning == true, runningModel != model || runningWeb != webAccess { stopProcess(immediately: true) }
        if process == nil || process?.isRunning != true { startClaude() }
        let line: [String: Any] = ["type": "user", "message": ["role": "user", "content": [["type": "text", "text": text]]]]
        guard let data = try? JSONSerialization.data(withJSONObject: line) else { return }
        input?.write(data + Data("\n".utf8))
        resetIdleTimer()
    }

    private func startClaude() {
        guard let path = CLIRunner.executable("claude") else { return fail(L("Claude Code is not installed.")) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.currentDirectoryURL = CLIRunner.workspace
        p.environment = CLIRunner.environment
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--include-partial-messages",
                    "--verbose", "--settings", "{\"disableAllHooks\":true}",
                    "--system-prompt", systemPrompt]
        if webAccess {
            // ToolSearch : Claude Code s'en sert pour charger les outils web, différés par défaut.
            args += ["--allowedTools", "WebSearch WebFetch ToolSearch", "--disallowedTools", "Bash Edit Write Read Glob Grep NotebookEdit Task Agent"]
        } else {
            args += ["--disallowedTools", "Bash Edit Write Read Glob Grep WebFetch WebSearch NotebookEdit Task Agent"]
        }
        if !model.isEmpty { args += ["--model", model] }
        if let sessionID { args += ["--resume", sessionID] }   // reprise d'une conversation gardée
        p.arguments = args
        let out = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardInput = inp
        p.standardError = FileHandle.nullDevice
        buffer = Data()
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            DispatchQueue.main.async { self?.consume(chunk) }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                out.fileHandleForReading.readabilityHandler = nil
                self.process = nil
                self.input = nil
                if self.state == .waiting { self.fail(L("Claude Code stopped.")) }
            }
        }
        do { try p.run() } catch { return fail(String(format: L("Could not launch Claude Code: %@"), error.localizedDescription)) }
        process = p
        runningModel = model
        runningWeb = webAccess
        input = inp.fileHandleForWriting
    }

    private func consume(_ chunk: Data) {
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let event = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            switch event["type"] as? String {
            case "system":
                if let id = event["session_id"] as? String { sessionID = id }
            case "stream_event":
                if let e = event["event"] as? [String: Any], e["type"] as? String == "content_block_start",
                   let block = e["content_block"] as? [String: Any], block["type"] as? String == "tool_use" {
                    switch block["name"] as? String {
                    case "WebSearch": activity = L("Searching the web…")
                    case "WebFetch": activity = L("Reading a web page…")
                    default: break
                    }
                }
                if let e = event["event"] as? [String: Any], e["type"] as? String == "content_block_delta",
                   let d = e["delta"] as? [String: Any], d["type"] as? String == "text_delta", let t = d["text"] as? String {
                    appendText(t)
                }
            case "result":
                if event["is_error"] as? Bool == true { fail(event["result"] as? String ?? L("Claude Code error.")) }
                else { finishTurn() }
            default: break
            }
        }
    }

    private func sendCodex(_ text: String) {
        let runner = CLIRunner()
        codexRunner = runner
        runner.runCodexChat(text: systemPrompt + "\n\n" + text, model: model, resume: sessionID, web: webAccess,
                            onThread: { [weak self] id in DispatchQueue.main.async { self?.sessionID = id } },
                            onText: { [weak self] t in DispatchQueue.main.async { self?.appendText(t) } },
                            onFinish: { [weak self] error in DispatchQueue.main.async {
                                guard let self, self.state == .waiting else { return }
                                if let error { self.fail(error) } else { self.finishTurn() }
                            } })
    }

    // MARK: Vérifié, Débat, Second avis

    /// Question posée en mode Vérifié ou Débat (appels ponctuels ; les derniers échanges servent de contexte).
    private func runDebate(question: String) {
        let history = messages.dropLast(2).suffix(4).map { ($0.role == .user ? "User: " : "Assistant: ") + $0.text }
        let full = history.isEmpty ? question : "Previous exchanges:\n" + history.joined(separator: "\n") + "\n\nQuestion: " + question
        label = depth == .debate ? L("Debate · Claude and Codex") : L("Verified · Claude, reviewed by Codex")
        startEngine(depth, question: full)
    }

    /// Second avis sur la dernière réponse : l'autre agent la relit et la corrige si besoin.
    func secondOpinion() {
        guard state != .waiting, let last = messages.lastIndex(where: { $0.role == .assistant }),
              let question = messages[..<last].last(where: { $0.role == .user })?.text else { return }
        let answer = messages[last].text
        messages.append(ChatMessage(role: .assistant, text: ""))
        state = .waiting
        let reviewer: AIAgent = agent == .codex ? .claudeCode : .codex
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
        engine.run(depth, question: question, web: webAccess) { [weak self] result, error in
            self?.debateFinished(result, error)
        }
    }

    private func debateFinished(_ result: DebateResult?, _ error: String?) {
        engine = nil
        activity = nil
        guard let result else {
            store?.remove("notch-debate")
            return fail(error ?? L("The debate did not complete."))
        }
        if messages.last?.role == .assistant, messages.last?.text.isEmpty == true { messages.removeLast() }
        messages.append(ChatMessage(role: .assistant, text: result.answer, debate: result))
        pendingContext = result.finalAnswer.map { "ANSWER: " + $0 } ?? String(result.answer.prefix(1500))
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
        if engine != nil { cancelDebate(); store?.remove("notch-debate") }
        codexRunner?.cancel()
        if agent == .claudeCode, depth == .quick { stopProcess(immediately: true) }
        finishTurn()
        if messages.last?.role == .assistant, messages.last?.text.isEmpty == true { messages.removeLast() }
    }

    /// Asks the last question again (same depth, current model).
    func regenerate() {
        guard state != .waiting, let u = messages.lastIndex(where: { $0.role == .user }) else { return }
        let question = messages[u].text
        messages.removeSubrange(u...)
        send(question, attachClipboard: false)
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

    private func appendText(_ t: String) {
        activity = nil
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

    /// Label of the model behind the current quick answer, shown under the message.
    var modelLabel: String {
        if agent == .codex {
            let id = model.isEmpty ? (CodexConfig.defaultModel ?? "") : model
            let title = CodexConfig.availableModels().first { $0.id == id }?.title ?? (id.isEmpty ? "Codex" : id)
            return title + " · Codex CLI"
        }
        return "Claude " + (model.isEmpty ? L("default") : TaskRouter.modelTitle(model)) + " · Claude Code CLI"
    }

    private func finishTurn() {
        activity = nil
        flush?.cancel()
        flushPending()
        if let i = messages.indices.last, messages[i].role == .assistant {
            messages[i].model = modelLabel
            messages[i].seconds = Date().timeIntervalSince(turnStart)
        }
        state = .idle
        if kept { persist() }
        resetIdleTimer()
    }

    private func fail(_ message: String) {
        flush?.cancel()
        flushPending()
        if messages.last?.role == .assistant, messages.last?.text.isEmpty == true { messages.removeLast() }
        state = .failed(message)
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
    }

    // MARK: Historique

    private func persist() {
        let title = messages.first { $0.role == .user }.map { String($0.text.prefix(60)) } ?? "Conversation"
        let c = SavedConversation(id: conversationID, title: title, date: Date(), agent: agent.rawValue, model: model,
                                  sessionID: sessionID, messages: messages)
        saved.removeAll { $0.id == conversationID }
        saved.insert(c, at: 0)
        writeSaved()
    }

    private func writeSaved() {
        if let data = try? JSONEncoder().encode(Array(saved.prefix(50))) { try? data.write(to: storeURL, options: .atomic) }
    }

    /// Efface la trace qu'un agent garde d'une session (fichier de transcription nommé d'après son identifiant).
    nonisolated static func deleteAgentTrace(sessionID: String, agent: AIAgent) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        DispatchQueue.global(qos: .utility).async {
            // Claude Code : uniquement le dossier de l'espace de travail de Notch (jamais vos autres projets).
            var root = home.appendingPathComponent(".codex/sessions")
            if agent != .codex {
                let projects = home.appendingPathComponent(".claude/projects")
                guard let dir = (try? FileManager.default.contentsOfDirectory(atPath: projects.path))?
                        .first(where: { $0.contains("Notch-workspace") }) else { return }
                root = projects.appendingPathComponent(dir)
            }
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in files where url.lastPathComponent.contains(sessionID) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
