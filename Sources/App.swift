import AppKit
import ServiceManagement
import Carbon

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)   // pas d'icône dans le Dock
        app.run()
    }

    let store = ActivityStore()
    private var bus: ActivityBus?
    private var island: IslandController?
    private var menu: AppMenu?
    private var hotKey: GlobalHotKey?
    private var activitiesHotKey: GlobalHotKey?
    private var captureHotKey: GlobalHotKey?
    /// Débats en cours lancés par le bus (gardés en vie jusqu'à leur réponse).
    private var retained: [DebateEngine] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let island = IslandController(store: store)
        let menu = AppMenu(island: island, store: store)
        island.contextMenu = { [weak menu] in menu?.makeMenu() ?? NSMenu() }
        self.island = island
        self.menu = menu
        SystemNotifications.shared.attach(store)
        LockScreen.shared.onChange = { [weak island] in
            island?.visibilityChanged()
            BrightnessHUD.shared.refresh()
        }
        LockScreen.shared.onOpenAgentRequest = { [weak island] id in island?.revealAgentRequest(id) }
        LockScreen.shared.start()
        VolumeHUD.shared.attach(store)
        BrightnessHUD.shared.attach(store)
        // ⌃⌥Espace : ouvrir (ou refermer) la conversation, depuis n'importe quelle application.
        hotKey = GlobalHotKey { [weak island] in
            guard let island else { return }
            // Assistant mode: hold to speak (released below), as with Siri.
            if AssistantMode.enabled { return island.startListening() }
            // Detached chat behind another window: ⌃⌥Space brings it to the front instead of closing it.
            if island.chat.open && (!island.chat.detached || island.chatWindowIsKey) { island.chat.close() } else { island.openChat() }
        }
        hotKey?.onRelease = { [weak island] in
            guard AssistantMode.enabled else { return }
            island?.stopListening()
        }
        activitiesHotKey = GlobalHotKey(keyCode: UInt32(kVK_ANSI_A)) { [weak island] in
            island?.openActivities(keyboard: true)
        }
        // ⌃⌥S: a screenshot straight into the chat, from any app.
        captureHotKey = GlobalHotKey(keyCode: UInt32(kVK_ANSI_S)) { [weak island] in
            island?.captureScreen()
        }
        let bus = ActivityBus { [weak self] request, respond in
            guard let self else { return respond(.init(status: 500, json: ["error": "unavailable"])) }
            // Demande d'autorisation de Claude Code : réponse différée (votre clic, ou le délai écoulé).
            // Débat (ou réponse vérifiée) : réponse différée, une fois le résultat prêt. Sert à l'évaluation.
            if request.method == "POST", request.path.hasPrefix("/debate") {
                let query = URLComponents(string: "http://notch" + request.path)?.queryItems ?? []
                let depth = AnswerDepth(rawValue: query.first { $0.name == "depth" }?.value ?? "") ?? .debate
                let web = query.first { $0.name == "web" }?.value == "1"
                let question = String(data: request.body, encoding: .utf8) ?? ""
                let engine = DebateEngine()
                self.retained.append(engine)
                engine.run(depth, question: question, web: web) { result, error in
                    self.retained.removeAll { $0 === engine }
                    guard let result, let data = try? JSONEncoder().encode(result),
                          let json = try? JSONSerialization.jsonObject(with: data) else {
                        return respond(.init(status: 500, json: ["error": error ?? "failed"]))
                    }
                    respond(.init(status: 200, json: json))
                }
                return
            }
            // Codex in the chat, Terminal on: the hook waits for the user's answer in the chat.
            if request.method == "POST", request.path.hasPrefix("/chat/approval") {
                let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
                guard let chat = self.island?.chat else {
                    return respond(.init(status: 200, json: ["hookSpecificOutput": ["hookEventName": "PreToolUse",
                                                                                    "permissionDecision": "deny",
                                                                                    "permissionDecisionReason": ApprovalOutcome.automatic("Notch's chat is not available.").agentMessage]]))
                }
                chat.handleCodexHook(json) { respond(.init(status: 200, json: $0)) }
                return
            }
            if request.method == "POST", request.path.hasPrefix("/hooks/claude-code/permission") {
                let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
                ClaudeCodeAdapter.handlePermission(json, headers: request.headers, store: self.store, respond: respond)
                return
            }
            respond(self.route(request))
        }
        do { try bus.start() } catch { NSLog("Notch : bus indisponible (\(error))") }
        self.bus = bus

        // Ouverture à la connexion, une seule fois (désactivable dans Réglages Système > Ouverture).
        if !UserDefaults.standard.bool(forKey: "loginItemConfigured") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginItemConfigured")
            island.showDemo(firstLaunch: true)
        }
    }

    /// Notch opened again from the Dock, Launchpad or Finder: the chat opens in its window, like a regular app.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let island else { return false }
        island.setHidden(false)
        island.chat.detached = true
        island.openChat()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NowPlayingService.shared.stop()
        CodexBrowser.stopAll()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { Actions.open(url, store: store) }
    }

    // MARK: Routage du bus

    private func route(_ r: ActivityBus.Request) -> ActivityBus.Response {
        let path = r.path.split(separator: "?").first.map(String.init) ?? r.path
        let parts = path.split(separator: "/").map(String.init)
        switch (r.method, parts.first, parts.count) {
        case ("GET", "health", _):
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
            return .init(status: 200, json: ["ok": true, "version": version, "activities": store.activities.count, "visible": store.visible.count])
        case ("GET", "activities", 1):
            return .init(status: 200, json: store.activities.map { ["id": $0.id, "source": $0.source, "title": $0.title,
                                                                    "subtitle": $0.subtitle ?? "", "status": $0.status.rawValue] })
        case ("PUT", "activities", 2), ("POST", "activities", 2):
            guard let input = try? JSONDecoder().decode(ActivityInput.self, from: r.body) else {
                return .init(status: 400, json: ["error": "JSON invalide : « title » est obligatoire"])
            }
            store.upsert(id: parts[1], input)
            return .init(status: 200, json: ["ok": true])
        case ("POST", "ai", 2):
            // Action IA sur le presse-papiers (scripts, raccourcis clavier) : résultat affiché dans l'île.
            guard let action = AIAction(rawValue: parts[1]), let island else { return .init(status: 404, json: ["error": "action inconnue"]) }
            island.ai.run(action)
            return .init(status: 200, json: ["ok": true, "agent": island.ai.agent.title, "model": island.ai.agent.modelLabel])
        case ("POST", "chat", 1):
            // Message dans la conversation (ouverte si besoin) : `notch ask "question"`.
            guard let island, let text = String(data: r.body, encoding: .utf8), !text.isEmpty else { return .init(status: 400, json: [:]) }
            let query = URLComponents(string: "http://notch" + r.path)?.queryItems ?? []
            // While an answer runs: `queue=1` waits for it to end, `steer=1` redirects it (as Return and ⌘Return).
            if island.chat.state == .waiting {
                if query.contains(where: { $0.name == "queue" && $0.value == "1" }) {
                    island.chat.enqueue(text); return .init(status: 202, json: ["queued": island.chat.queued.count])
                }
                if query.contains(where: { $0.name == "steer" && $0.value == "1" }) {
                    island.chat.steer(text); return .init(status: 200, json: ["ok": true])
                }
                return .init(status: 409, json: ["error": "Chat is busy"])
            }
            // `new=1`: a new conversation, even when the last one was closed less than 30 minutes ago.
            island.openChat(fresh: query.contains { $0.name == "new" && $0.value == "1" })
            let chat = island.chat
            func value(_ key: String) -> String? { query.first { $0.name == key }?.value }
            let requestedDepth = value("depth").flatMap(AnswerDepth.init(rawValue:))
            if let requestedDepth, requestedDepth != .quick, let reason = chat.multiAgentUnavailable {
                return .init(status: 409, json: ["error": reason])
            }
            if let raw = value("agent") {
                guard let agent = AIAgent(rawValue: raw), AIAgent.chatAgents.contains(agent), !chat.missingAgents.contains(agent),
                      let model = value("model") ?? chat.modelChoices[agent]?.first?.id,
                      chat.modelChoices[agent]?.contains(where: { $0.id == model }) == true else {
                    return .init(status: 400, json: ["error": "Unknown or unavailable agent or model"])
                }
                chat.selectModel(agent: agent, model: model)
            }
            if let raw = value("effort"), let effort = ChatEffort(rawValue: raw) { chat.selectEffort(effort) }
            if let requestedDepth { chat.depth = requestedDepth }
            if let web = value("web") { chat.webAccess = web == "1" }
            if let terminal = value("terminal") { chat.terminalAccess = terminal == "1" }
            // `project=Name` with `new=1`: the new conversation belongs to that project (and gets its instructions).
            if let project = value("project"), query.contains(where: { $0.name == "new" && $0.value == "1" }) {
                chat.newConversation(inProject: project)
            }
            // `ephemeral=1`: this conversation is not saved (tests, scripts).
            if value("ephemeral") == "1", chat.kept { chat.toggleEphemeral() }
            if let browser = value("browser") { chat.browserAccess = browser == "1" }
            // `action=summarize|rephrase|translate|explain|debug`: the quick action on the body, in the chat.
            if value("assistant") == "1" {
                // As if it had been spoken in assistant mode (scripts, tests).
                chat.sendAsAssistant(text)
            } else if let raw = value("action") {
                guard let action = AIAction(rawValue: raw) else { return .init(status: 400, json: ["error": "Unknown action"]) }
                chat.apply(action, to: text)
            } else {
                chat.send(text, attachClipboard: false)
            }
            return .init(status: 200, json: ["ok": true])
        case ("POST", "chat", 2) where parts[1] == "organize":
            // Groups the history into projects (interface only), as the "Organize" menu does.
            island?.chat.organizeAutomatically()
            return .init(status: 202, json: ["ok": true])
        case ("POST", "chat", 2) where parts[1] == "preferences":
            struct Preferences: Decodable {
                var web: Bool?
                var terminal: Bool?
                var browser: Bool?
            }
            guard let chat = island?.chat,
                  let preferences = try? JSONDecoder().decode(Preferences.self, from: r.body) else {
                return .init(status: 400, json: ["error": "Invalid chat preferences"])
            }
            guard chat.state != .waiting else { return .init(status: 409, json: ["error": "Chat is busy"]) }
            if let web = preferences.web, web != chat.webAccess { chat.webAccess = web }
            if let terminal = preferences.terminal, terminal != chat.terminalAccess { chat.terminalAccess = terminal }
            if let browser = preferences.browser, browser != chat.browserAccess { chat.browserAccess = browser }
            return .init(status: 200, json: ["ok": true])
        case ("GET", "usage", 1):
            // Usage windows per agent, as the gauges show them.
            var data: [String: Any] = [:]
            for agent in AIAgent.chatAgents {
                data[agent.rawValue] = Dictionary(uniqueKeysWithValues: ModelUsage.shared.windows(agent).map { l in
                    (l.window, ["fraction": l.fraction ?? -1, "resetsAt": l.resetsAt?.timeIntervalSince1970 ?? 0,
                                "observedAt": l.observedAt?.timeIntervalSince1970 ?? 0] as [String: Any])
                })
            }
            data["refreshing"] = ModelUsage.shared.refreshing
            return .init(status: 200, json: data)
        case ("POST", "usage", 2) where parts[1] == "refresh":
            ModelUsage.shared.refreshNow()
            return .init(status: 202, json: ["ok": true])
        case ("GET", "chat", 2) where parts[1] == "saved":
            let saved = island?.chat.saved ?? []
            return .init(status: 200, json: ["conversations": saved.prefix(50).map { c -> [String: Any] in
                ["id": c.id.uuidString, "title": c.title, "titled": c.titled == true, "project": c.project ?? "",
                 "handoff": c.handoff ?? "", "messages": c.messages.count]
            }])
        case ("DELETE", "chat", 3) where parts[1] == "project":
            // Deletes a project and its conversations (files outside Notch are kept).
            guard let chat = island?.chat, let name = parts[2].removingPercentEncoding,
                  chat.saved.contains(where: { $0.project == name }) else { return .init(status: 404, json: [:]) }
            let count = chat.saved.filter { $0.project == name }.count
            chat.deleteProject(name, footprints: [:], trash: [])
            return .init(status: 200, json: ["ok": true, "deleted": count])
        case ("POST", "chat", 4) where parts[1] == "saved" && parts[3] == "project":
            // Moves a saved chat into a project (body: the name; empty: out of any project).
            guard let chat = island?.chat, let id = UUID(uuidString: parts[2]) else { return .init(status: 404, json: [:]) }
            chat.setProject(id, to: String(data: r.body, encoding: .utf8))
            return .init(status: 200, json: ["ok": true])
        case ("POST", "chat", 2) where parts[1] == "side":
            // A side question (body: the text), answered aside: the conversation is not touched.
            guard let chat = island?.chat else { return .init(status: 404, json: [:]) }
            chat.askSide(String(data: r.body, encoding: .utf8) ?? "")
            return .init(status: 202, json: ["ok": true])
        case ("PUT", "chat", 3) where parts[1] == "message":
            // Rewrites one of your messages (body: the new text): the conversation restarts from it.
            guard let chat = island?.chat, let id = UUID(uuidString: parts[2]),
                  chat.messages.contains(where: { $0.id == id && $0.role == .user }) else { return .init(status: 404, json: [:]) }
            chat.editMessage(id, text: String(data: r.body, encoding: .utf8) ?? "")
            return .init(status: 202, json: ["ok": true])
        case ("DELETE", "chat", 3) where parts[1] == "message":
            guard let chat = island?.chat, let id = UUID(uuidString: parts[2]),
                  chat.messages.contains(where: { $0.id == id && $0.role == .user }) else { return .init(status: 404, json: [:]) }
            chat.deleteMessage(id)
            return .init(status: 200, json: ["ok": true])
        case ("DELETE", "chat", 3) where parts[1] == "saved":
            // Deletes a saved chat and what it left in Notch (images, agent trace); files outside Notch are kept.
            guard let chat = island?.chat, let id = UUID(uuidString: parts[2]), let c = chat.saved.first(where: { $0.id == id }) else {
                return .init(status: 404, json: [:])
            }
            let footprint = ConversationFootprint.scan(c)
            chat.deleteSaved(id, footprint: footprint)
            return .init(status: 200, json: ["ok": true, "removed": footprint.items.filter { !$0.outside }.flatMap(\.urls).map(\.path)])
        case ("PUT", "projects", 3) where parts[2] == "instructions", ("POST", "projects", 3) where parts[2] == "instructions":
            // Instructions of a project (body: the text; empty removes them).
            guard let chat = island?.chat, let name = parts[1].removingPercentEncoding else { return .init(status: 400, json: [:]) }
            chat.setInstructions(String(data: r.body, encoding: .utf8) ?? "", for: name)
            return .init(status: 200, json: ["ok": true])
        case ("POST", "clipboard", 2) where parts[1] == "simulate":
            // Tests: as if the body had just been copied (the real clipboard is not touched).
            guard let island, let text = String(data: r.body, encoding: .utf8) else { return .init(status: 400, json: [:]) }
            island.simulateCopy(text)
            return .init(status: 200, json: ["ok": true])
        case ("GET", "island", 1):
            return .init(status: 200, json: island?.islandState ?? [:])
        case ("POST", "usage", 2) where parts[1] == "claude":
            // Claude Code status line (`notch-statusline`): live 5-hour and weekly shares, from every terminal session.
            guard let json = (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] else { return .init(status: 400, json: [:]) }
            ModelUsage.shared.updateFromStatusLine(json)
            return .init(status: 200, json: ["ok": true])
        case ("DELETE", "chat", 1):
            island?.chat.close()
            return .init(status: 200, json: ["ok": true])
        case ("GET", "chat", 1):
            guard let chat = island?.chat else { return .init(status: 404, json: [:]) }
            var data: [String: Any] = ["label": chat.label, "state": chat.state == .waiting ? "waiting" : "idle",
                                       "queuedUntil": chat.queuedUntil?.timeIntervalSince1970 ?? 0,
                                       "queued": chat.queued.map(\.text),
                                       "agent": chat.agent.rawValue, "model": chat.model, "effort": chat.effort.rawValue,
                                       "depth": chat.depth.rawValue, "web": chat.webAccess, "terminal": chat.terminalAccess, "browser": chat.browserAccess,
                                       "approvals": chat.approvals.map { ["agent": $0.agent.rawValue, "tool": $0.tool, "detail": $0.detail] },
                                       "conversation": chat.currentConversationID.uuidString, "knowledgeUpdating": chat.knowledgeUpdating, "sideBusy": chat.sideBusy, "side": chat.side.map { ["role": $0.role.rawValue, "text": $0.text] },
                                       "handoff": chat.currentHandoff ?? "",
                                       "messages": chat.messages.map { m -> [String: Any] in
                                           ["id": m.id.uuidString, "role": m.role.rawValue, "text": m.text, "model": m.model ?? "", "provider": m.provider ?? "",
                                            "switchNotice": m.switchNotice ?? "", "tools": (m.tools ?? []).map(\.summary), "browserView": m.browserView?.page ?? "",
                                            "images": (m.images ?? []).count, "thinking": m.thinking ?? "",
                                            "thinkingSeconds": m.thinkingSeconds ?? 0,
                                            "tokens": m.tokens.map { ["input": $0.input, "cached": $0.cached, "output": $0.output] } ?? [:],
                                            "tokenAlert": m.tokenAlert ?? "",
                                            "debateLive": (m.debateLive ?? []).map { ["agent": $0.agent, "phase": $0.phase, "chars": $0.text.count] },
                                            "debateSteps": (m.debate?.steps ?? []).map { $0.agent + " · " + $0.phase }]
                                       }]
            if let reason = chat.multiAgentUnavailable { data["multiAgentUnavailable"] = reason }
            if case .failed(let message) = chat.state { data["error"] = message }
            data["activity"] = chat.activity ?? ""
            data["notice"] = chat.notice ?? ""
            if case let .failed(error) = chat.state { data["error"] = error }
            return .init(status: 200, json: data)
        case ("GET", "ai", 1):
            guard let ai = island?.ai else { return .init(status: 404, json: [:]) }
            let state: String
            switch ai.state {
            case .idle: state = "idle"
            case .running: state = "running"
            case .done: state = "done"
            case .failed(let message): state = "failed: " + message
            }
            return .init(status: 200, json: ["state": state, "label": ai.runLabel, "text": ai.text])
        case ("POST", "open", _):
            let seconds = URLComponents(string: "http://notch" + r.path)?.queryItems?.first { $0.name == "seconds" }?.value.flatMap(Double.init) ?? 6
            island?.present(for: min(max(seconds, 1), 120))
            return .init(status: 200, json: ["ok": true])
        case ("POST", "media", 2):
            let commands: [String: NowPlayingService.Command] = ["toggle": .toggle, "play": .play, "pause": .pause, "next": .next, "previous": .previous]
            if parts[1] == "spectrum-on" || parts[1] == "spectrum-off" {
                let enabled = parts[1] == "spectrum-on"
                if AudioSpectrum.shared.enabled != enabled { AudioSpectrum.shared.enabled = enabled }
                return .init(status: 200, json: ["ok": true])
            }
            if parts[1] == "hide" || parts[1] == "show" {      // demos: hide the player card temporarily
                NowPlayingService.shared.enabled = parts[1] == "show"
                return .init(status: 200, json: ["ok": true])
            }
            guard let c = commands[parts[1]] else { return .init(status: 404, json: ["error": "unknown command"]) }
            NowPlayingService.shared.send(c)
            return .init(status: 200, json: ["ok": true])
        case ("GET", "media", _):
            let spectrumEnabled = AudioSpectrum.shared.enabled
            guard let i = NowPlayingService.shared.info else {
                return .init(status: 200, json: ["playing": false, "spectrumEnabled": spectrumEnabled])
            }
            return .init(status: 200, json: ["title": i.title, "artist": i.artist, "app": i.app, "playing": i.playing,
                                             "duration": i.duration, "elapsed": i.elapsed(at: Date()),
                                             "spectrum": AudioSpectrum.shared.running, "live": AudioSpectrum.shared.live,
                                             "spectrumEnabled": spectrumEnabled])
        case ("POST", "quit", _):
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
            return .init(status: 200, json: ["ok": true])
        case ("POST", "hide", _):
            island?.setHidden(true)
            return .init(status: 200, json: ["ok": true])
        case ("POST", "show", _):
            island?.setHidden(false)
            return .init(status: 200, json: ["ok": true])
        case ("DELETE", "activities", 2):
            store.remove(parts[1])
            return .init(status: 200, json: ["ok": true])
        case ("POST", "hooks", 2) where parts[1] == "codex":
            if let json = try? JSONSerialization.jsonObject(with: r.body) as? [String: Any] {
                CodexAdapter.handle(json, headers: r.headers, store: store)
            }
            return .init(status: 200, json: [:])
        case ("POST", "hooks", 2) where parts[1] == "claude-code":
            if let json = try? JSONSerialization.jsonObject(with: r.body) as? [String: Any] {
                ClaudeCodeAdapter.handle(json, headers: r.headers, store: store)
            }
            return .init(status: 200, json: [:])   // réponse vide : n'influence jamais Claude Code
        default:
            return .init(status: 404, json: ["error": "route inconnue"])
        }
    }
}
