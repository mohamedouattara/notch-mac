import Foundation

/// Traduit les évènements des hooks Claude Code en activités.
/// Le hook transmet le JSON reçu sur son entrée standard, plus deux en-têtes : le terminal (`X-Term`, $TERM_PROGRAM)
/// et le tty du processus Claude (`X-TTY`), qui permettent de ramener le bon onglet au premier plan.
@MainActor
enum ClaudeCodeAdapter {
    private static var terminals: [String: (term: String, tty: String)] = [:]

    static func handle(_ payload: [String: Any], headers: [String: String], store: ActivityStore) {
        guard let session = payload["session_id"] as? String, !session.isEmpty else { return }
        let id = "claude-" + session
        let event = payload["hook_event_name"] as? String ?? ""
        let cwd = payload["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "Claude Code" : URL(fileURLWithPath: cwd).lastPathComponent

        let term = headers["x-term"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let tty = headers["x-tty"]?.trimmingCharacters(in: .whitespaces) ?? ""
        if !term.isEmpty || (!tty.isEmpty && tty != "??") { terminals[session] = (term, tty) }
        let current = store.activity(id)
        // Evaluated lazily, once per event. Some hooks (PostToolUse…) send no terminal headers: use the one remembered
        // for the session. In front of the user, Notch shows nothing for this session: it only speaks when you are elsewhere.
        var focused: Bool {
            let known = terminals[session]
            return Actions.terminalIsFocused(term: term.isEmpty ? known?.term ?? "" : term,
                                             tty: tty.isEmpty ? known?.tty ?? "" : tty)
        }

        func publish(_ status: ActivityStatus, _ kind: String, _ subtitle: String, priority: ActivityPriority = .normal,
                     peek: Bool = false, ttl: Double? = nil) {
            if focused { store.remove(id); return }
            var input = ActivityInput(title: project)
            input.source = "claude-code"
            input.kind = kind
            input.subtitle = subtitle
            input.status = status
            input.priority = priority
            input.peek = peek
            input.ttl = ttl
            input.actions = [ActivityAction(label: "Terminal", url: focusURL(session: session, cwd: cwd))]
            store.upsert(id: id, input)
        }

        switch event {
        case "UserPromptSubmit":
            let prompt = (payload["prompt"] as? String ?? "").replacingOccurrences(of: "\n", with: " ")
            publish(.working, "agent.working", prompt.isEmpty ? L("Claude is working") : L("Claude is working") + " · " + String(prompt.prefix(70)))
        case "Notification" where pending[session] != nil:
            break   // la demande d'autorisation est déjà affichée avec ses boutons
        case "Notification":
            let message = payload["message"] as? String ?? ""
            let kind = message.lowercased().contains("permission") ? "agent.permission" : "agent.question"
            publish(.waiting, kind, translate(message), priority: .high, peek: true)
        case "PostToolUse" where pending[session] != nil, "PostToolUseFailure" where pending[session] != nil:
            // L'outil a tourné : l'autorisation a été accordée dans le terminal.
            release(session, decision: nil)
            publish(.working, "agent.working", L("Claude is working"))
        case "PostToolUse", "PostToolUseFailure":
            // Une autorisation vient d'être accordée : l'agent reprend.
            if current?.status == .waiting { publish(.working, "agent.working", L("Claude is working")) }
        case "Stop":
            release(session, decision: nil)
            let elapsed = current.map { Date().timeIntervalSince($0.since) } ?? 0
            publish(.done, "agent.done", L("Answer ready") + (elapsed >= 60 ? " · " + duration(elapsed) : ""), peek: true, ttl: 1800)
        case "SessionEnd":
            release(session, decision: nil)
            store.remove(id)
            terminals[session] = nil
        default:
            break   // SessionStart, PreToolUse… : seul le terminal est mémorisé
        }
    }

    // MARK: Autorisations répondues depuis l'encoche

    /// Demandes d'autorisation en attente, par session : la connexion du hook reste ouverte jusqu'à la décision.
    private static var pending: [String: (respond: ActivityBus.Respond, timeout: DispatchWorkItem)] = [:]
    static let windowKey = "permissionWindow"
    /// Délai pendant lequel l'encoche propose Autoriser / Refuser (30 s par défaut ; 0 = fonction désactivée).
    static var window: TimeInterval {
        UserDefaults.standard.object(forKey: windowKey) as? Double ?? 30
    }

    /// Hook PermissionRequest : affiche la demande avec ses boutons et garde la réponse en suspens.
    /// Sans réponse dans le délai, Notch rend la main sans décider : la fenêtre du terminal prend le relais.
    static func handlePermission(_ payload: [String: Any], headers: [String: String], store: ActivityStore,
                                 respond: @escaping ActivityBus.Respond) {
        guard window > 0, let session = payload["session_id"] as? String, !session.isEmpty else {
            return respond(.init(status: 200, json: [:]))
        }
        release(session, decision: nil)   // une nouvelle demande remplace la précédente
        let cwd = payload["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "Claude Code" : URL(fileURLWithPath: cwd).lastPathComponent
        let term = headers["x-term"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let tty = headers["x-tty"]?.trimmingCharacters(in: .whitespaces) ?? ""
        if !term.isEmpty || (!tty.isEmpty && tty != "??") { terminals[session] = (term, tty) }
        // The terminal asking is the window in front of the user: its own prompt is enough, Notch stays silent.
        if Actions.terminalIsFocused(term: term, tty: tty) {
            store.remove("claude-" + session)
            return respond(.init(status: 200, json: [:]))
        }

        let tool = payload["tool_name"] as? String ?? L("a tool")
        let input = payload["tool_input"] as? [String: Any] ?? [:]
        let detail = (input["command"] ?? input["file_path"] ?? input["url"] ?? input["pattern"]) as? String
        let subtitle = tool + (detail.map { " · " + $0.replacingOccurrences(of: "\n", with: " ").prefix(80) } ?? "")

        // The user must see exactly what they allow: the whole command (capped for display), not the 80-character summary.
        let full = detail.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000)) }
        let timeout = DispatchWorkItem {
            release(session, decision: nil)
            var input = ActivityInput(title: project)
            input.source = "claude-code"; input.kind = "agent.permission"; input.status = .waiting; input.priority = .high
            input.subtitle = L("Answer in the terminal") + " · " + subtitle
            input.detail = full
            input.actions = [ActivityAction(label: "Terminal", url: focusURL(session: session, cwd: cwd))]
            store.upsert(id: "claude-" + session, input)
        }
        pending[session] = (respond, timeout)
        DispatchQueue.main.asyncAfter(deadline: .now() + window, execute: timeout)

        var activity = ActivityInput(title: project)
        activity.source = "claude-code"
        activity.kind = "agent.permission"
        activity.status = .waiting
        activity.priority = .urgent
        activity.peek = true
        activity.subtitle = subtitle
        activity.detail = full
        activity.actions = [
            ActivityAction(label: L("Allow"), url: "notch://permission?session=\(session)&decision=allow", style: "primary"),
            ActivityAction(label: L("Deny"), url: "notch://permission?session=\(session)&decision=deny", style: "destructive"),
            ActivityAction(label: "Terminal", url: focusURL(session: session, cwd: cwd)),
        ]
        store.upsert(id: "claude-" + session, activity)
    }

    /// Clic sur Autoriser / Refuser dans l'encoche.
    static func decide(session: String, allow: Bool, store: ActivityStore) {
        guard pending[session] != nil else { return }
        release(session, decision: allow)
        guard let a = store.activity("claude-" + session) else { return }
        var input = ActivityInput(title: a.title)
        input.source = a.source
        input.kind = allow ? "agent.working" : "agent.error"
        input.status = allow ? .working : .info
        input.subtitle = allow ? L("Allowed · Claude resumes") : L("Denied from the notch")
        input.actions = a.actions.filter { $0.label == "Terminal" }
        store.upsert(id: a.id, input)
    }

    /// Répond au hook en attente : décision (autoriser / refuser) ou aucune (le terminal décide).
    private static func release(_ session: String, decision: Bool?) {
        guard let entry = pending.removeValue(forKey: session) else { return }
        entry.timeout.cancel()
        guard let allow = decision else { return entry.respond(.init(status: 200, json: [:])) }
        var decisionBody: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if !allow { decisionBody["message"] = "Denied by the user from the Notch island." }
        entry.respond(.init(status: 200, json: ["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                                                        "decision": decisionBody]]))
    }

    /// Messages de Claude Code rendus en français court.
    private static func translate(_ message: String) -> String {
        let lower = message.lowercased()
        if lower.contains("permission") {
            if let range = message.range(of: "to use ") {
                return L("Permission requested") + " · " + message[range.upperBound...].trimmingCharacters(in: .punctuationCharacters)
            }
            return L("Permission requested")
        }
        if lower.contains("waiting for your input") { return L("Waiting for your answer") }
        return message.isEmpty ? L("Waiting for your answer") : message
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        return minutes >= 60 ? String(format: "%d h %02d", minutes / 60, minutes % 60) : "\(minutes) min"
    }

    private static func focusURL(session: String, cwd: String) -> String {
        var c = URLComponents()
        c.scheme = "notch"
        c.host = "focus"
        let t = terminals[session]
        c.queryItems = [URLQueryItem(name: "term", value: t?.term ?? ""),
                        URLQueryItem(name: "tty", value: t?.tty ?? ""),
                        URLQueryItem(name: "cwd", value: cwd)]
        return c.url?.absoluteString ?? "notch://focus"
    }
}
