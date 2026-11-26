import Foundation

/// Notifications de Codex (CLI et app ChatGPT/Codex), reçues par le relais `codex-relay`
/// branché sur le paramètre `notify` de `~/.codex/config.toml`. Codex ne notifie que la fin d'un tour.
@MainActor
enum CodexAdapter {
    static func handle(_ payload: [String: Any], headers: [String: String], store: ActivityStore) {
        guard (payload["type"] as? String) == "agent-turn-complete" else { return }
        let cwd = payload["cwd"] as? String ?? ""
        let thread = (payload["thread-id"] ?? payload["turn-id"]) as? String ?? cwd
        let project = cwd.isEmpty ? "Codex" : URL(fileURLWithPath: cwd).lastPathComponent
        let message = (payload["last-assistant-message"] as? String ?? "")
            .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)

        // Lancé depuis un terminal : on y revient ; sinon (app), on ouvre l'app Codex.
        let term = headers["x-term"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let tty = headers["x-tty"]?.trimmingCharacters(in: .whitespaces) ?? ""
        let fromTerminal = !tty.isEmpty && tty != "??"
        var focus = URLComponents()
        focus.scheme = "notch"; focus.host = "focus"
        focus.queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "tty", value: tty),
                            URLQueryItem(name: "cwd", value: cwd)]

        var input = ActivityInput(title: project)
        input.source = "codex"
        input.kind = "agent.done"
        input.status = .done
        input.subtitle = message.isEmpty ? L("Turn finished") : L("Turn finished") + " · " + String(message.prefix(80))
        input.peek = true
        input.ttl = 1800
        input.actions = [fromTerminal
            ? ActivityAction(label: "Terminal", url: focus.url?.absoluteString ?? "notch://focus")
            : ActivityAction(label: L("Open"), url: "notch://open-app?bundle=com.openai.codex")]
        store.upsert(id: "codex-" + thread, input)
    }
}
