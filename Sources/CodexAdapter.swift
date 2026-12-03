import Foundation

/// Notifications de Codex (CLI et app ChatGPT/Codex), reçues par le relais `codex-relay`
/// branché sur `notify`, et demandes d'autorisation reçues par les hooks de Codex.
@MainActor
enum CodexAdapter {
    static func handle(_ payload: [String: Any], headers: [String: String], store: ActivityStore) {
        // The Notch chat's own Codex session (Terminal on runs with hooks): its requests are shown in the chat.
        if CLIRunner.isInsideWorkspace(payload["cwd"] as? String) { return }
        if let event = payload["hook_event_name"] as? String {
            handleHook(event, payload: payload, headers: headers, store: store)
            return
        }
        guard (payload["type"] as? String) == "agent-turn-complete" else { return }
        store.noteIntegrationEvent("codex", name: "agent-turn-complete")
        let cwd = payload["cwd"] as? String ?? ""
        let thread = (payload["thread-id"] ?? payload["turn-id"]) as? String ?? cwd
        // The Codex terminal in front of the user already shows the end of the turn: stay silent.
        if Actions.terminalIsFocused(TerminalSession(headers: headers)) { store.remove("codex-" + thread); return }
        let project = cwd.isEmpty ? "Codex" : URL(fileURLWithPath: cwd).lastPathComponent
        let message = (payload["last-assistant-message"] as? String ?? "")
            .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)

        var input = ActivityInput(title: project)
        input.source = "codex"
        input.kind = "agent.done"
        input.status = .done
        input.subtitle = message.isEmpty ? L("Turn finished") : L("Turn finished") + " · " + String(message.prefix(80))
        input.peek = true
        input.ttl = 1800
        input.actions = [focusAction(cwd: cwd, headers: headers)]
        store.upsert(id: "codex-" + thread, input)
    }

    private static func handleHook(_ event: String, payload: [String: Any], headers: [String: String], store: ActivityStore) {
        guard let thread = payload["session_id"] as? String, !thread.isEmpty else { return }
        let id = "codex-" + thread
        switch event {
        case "PermissionRequest":
            store.noteIntegrationEvent("codex-permission", name: event)
            // Codex's own prompt is already in front of the user: stay silent.
            if Actions.terminalIsFocused(TerminalSession(headers: headers), needsExactTab: true) {
                if store.activity(id)?.isAgentRequest == true { store.remove(id) }
                return
            }
            let cwd = payload["cwd"] as? String ?? ""
            let project = cwd.isEmpty ? "Codex" : URL(fileURLWithPath: cwd).lastPathComponent
            let tool = payload["tool_name"] as? String
            var input = ActivityInput(title: project)
            input.source = "codex"
            input.kind = "agent.permission"
            input.status = .waiting
            input.priority = .urgent
            input.subtitle = L("Permission requested") + (tool.map { " · " + $0 } ?? "")
            input.peek = true
            input.actions = [focusAction(cwd: cwd, headers: headers)]
            store.upsert(id: id, input)
        case "PostToolUse", "PostToolUseFailure", "Stop", "UserPromptSubmit", "SessionEnd", "Interrupt":
            if store.activity(id)?.isAgentRequest == true { store.remove(id) }
        default:
            break
        }
    }

    private static func focusAction(cwd: String, headers: [String: String]) -> ActivityAction {
        // Return to the terminal when it is known, otherwise open the Codex app.
        let term = headers["x-term"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let tty = headers["x-tty"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let fromTerminal = !tty.isEmpty && tty != "??"
        var focus = URLComponents()
        focus.scheme = "notch"; focus.host = "focus"
        focus.queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "tty", value: tty),
                            URLQueryItem(name: "cwd", value: cwd)]

        return fromTerminal
            ? ActivityAction(label: "Terminal", url: focus.url?.absoluteString ?? "notch://focus")
            : ActivityAction(label: L("Open"), url: "notch://open-app?bundle=com.openai.codex")
    }
}
