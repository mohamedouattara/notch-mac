import Foundation
import AppKit

/// Agent qui exécute les actions rapides. Codex et Claude Code utilisent vos abonnements (aucun crédit d'API) ;
/// la clé d'API Anthropic reste disponible en option (facturée à l'usage).
enum AIAgent: String, CaseIterable, Identifiable {
    case codex, claudeCode, api
    var id: String { rawValue }

    var title: String {
        switch self {
        case .codex: "Codex"
        case .claudeCode: "Claude Code"
        case .api: "API Anthropic"
        }
    }

    static let chatAgents: [AIAgent] = [.claudeCode, .codex]
    var cliName: String { self == .codex ? "codex" : "claude" }

    var detail: String {
        switch self {
        case .codex: L("ChatGPT subscription")
        case .claudeCode: L("Claude subscription")
        case .api: L("API key, billed per use")
        }
    }

    /// Application dont l'icône représente l'agent.
    var appBundle: String { self == .codex ? "com.openai.codex" : "com.anthropic.claudefordesktop" }

    static let defaultKey = "aiDefaultAgent"
    /// « auto » (par défaut) : l'agent et le modèle les plus réactifs d'après les mesures.
    static var defaultIsAuto: Bool { (UserDefaults.standard.string(forKey: defaultKey) ?? "auto") == "auto" }
    /// Agent par défaut : Claude Code, le plus réactif d'après la mesure du 26/11/2026
    /// (premier texte en 2,9 s contre 6,9 à 7,9 s pour Codex, sur un résumé de 200 mots).
    static var defaultAgent: AIAgent {
        get { AIAgent(rawValue: UserDefaults.standard.string(forKey: defaultKey) ?? "") ?? .claudeCode }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultKey) }
    }

    // MARK: Modèle choisi pour chaque agent ("" = modèle par défaut de l'outil)

    var modelKey: String { "aiModel." + rawValue }
    var model: String {
        get {
            if self == .api { return AIModel.current.rawValue }
            // Claude Code : Sonnet par défaut (meilleure latence mesurée : 2,9 s puis 5,5 s au total).
            return UserDefaults.standard.string(forKey: modelKey) ?? (self == .claudeCode ? "sonnet" : "")
        }
        nonmutating set {
            if self == .api { AIModel.current = AIModel(rawValue: newValue) ?? .opus }
            else { UserDefaults.standard.set(newValue, forKey: modelKey) }
        }
    }

    /// Modèles proposés : (identifiant, libellé). L'identifiant vide signifie « modèle par défaut de l'outil ».
    var models: [(id: String, title: String)] {
        switch self {
        case .codex:
            let configured = CodexConfig.defaultModel.map { " (\($0))" } ?? ""
            return [("", L("Default") + configured)] + CodexConfig.availableModels()
        case .claudeCode:
            return [("", L("Default (Claude Code setting)")), ("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku")]
        case .api:
            return AIModel.allCases.map { ($0.rawValue, $0.title) }
        }
    }

    /// Libellé court du modèle actuel (en-tête de la réponse).
    var modelLabel: String {
        let id = model
        if id.isEmpty { return self == .codex ? (CodexConfig.defaultModel ?? L("default")) : L("default") }
        return models.first { $0.id == id }?.title ?? id
    }
}

enum AgentUsageLimit {
    static func matches(_ error: String) -> Bool {
        let message = error.lowercased()
        return ["rate_limit", "rate limit", "ratelimit", "usage_limit", "usage limit", "insufficient_quota",
                "quota_exceeded", "quota exceeded", "monthly spend limit", "5-hour limit",
                "you've hit your limit", "you’ve hit your limit", "reached your limit", "too many requests"]
            .contains { message.contains($0) }
    }
}

/// Lecture légère de la configuration Codex (fichiers lus seulement à l'ouverture du menu ou au lancement d'une action).
enum CodexConfig {
    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex") }
    private static var configText: String { (try? String(contentsOf: home.appendingPathComponent("config.toml"), encoding: .utf8)) ?? "" }

    /// `model = "…"` de config.toml.
    static var defaultModel: String? {
        for line in configText.split(separator: "\n") where line.hasPrefix("model = ") {
            return line.dropFirst("model = ".count).trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        }
        return nil
    }

    /// Modèles visibles de votre compte, d'après le cache de Codex (models_cache.json).
    static func availableModels() -> [(id: String, title: String)] {
        guard let data = try? Data(contentsOf: home.appendingPathComponent("models_cache.json")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { return [] }
        return models
            .filter { ($0["visibility"] as? String) == "list" }
            .sorted { ($0["priority"] as? Int ?? 99) < ($1["priority"] as? Int ?? 99) }
            .compactMap { m in
                guard let slug = m["slug"] as? String else { return nil }
                return (slug, m["display_name"] as? String ?? slug)
            }
    }

    /// Serveurs MCP et plugins activés : désactivés le temps d'une action rapide (démarrage plus court, moins de contexte).
    static func lightweightOverrides() -> [String] {
        var args: [String] = []
        let text = configText
        func matches(_ pattern: String) -> [String] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
            return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
                Range($0.range(at: 1), in: text).map { String(text[$0]) }
            }
        }
        for server in Set(matches(#"^\[mcp_servers\.([A-Za-z0-9_-]+)\]"#)) {
            args += ["-c", "mcp_servers.\(server).enabled=false"]
        }
        for plugin in Set(matches(#"^\s*\[plugins\."([^"]+)"\]"#)) {
            args += ["-c", "plugins.\"\(plugin)\".enabled=false"]
        }
        return args
    }
}

/// Exécute une action avec Codex (`codex exec`) ou Claude Code (`claude -p`), via vos abonnements.
/// Lancé seulement au clic ; sortie lue au fil de l'eau (évènementiel) ; arrêt immédiat sur « Arrêter ».
final class CLIRunner {
    private var process: Process?

    /// Outils installés en ligne de commande (une app graphique ne reçoit pas le PATH du terminal).
    static func executable(_ name: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/\(name)", "/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Dossier de travail vide : l'agent n'a accès à aucun projet.
    static var workspace: URL {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Notch/workspace")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Environnement des outils : PATH complet (une app graphique ne reçoit pas celui du terminal).
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["NO_COLOR"] = "1"
        return env
    }

    /// Conversation avec Codex : un appel par message, en reprenant la session (`codex exec resume`).
    func runCodexChat(text: String, model: String, resume: String?, web: Bool = false, effort: String? = nil, onThread: @escaping (String) -> Void,
                      onText: @escaping (String) -> Void, onFinish: @escaping (String?) -> Void) {
        run(agent: .codex, model: model, instructions: "", input: text, web: web, effort: effort, codexResume: resume, onThread: onThread,
            onText: onText, onFinish: onFinish)
    }

    /// `web` enables the provider's web tools for this request.
    /// `effort` : niveau de raisonnement (Claude Code `--effort`, Codex `model_reasoning_effort`) ; nil = réglage rapide.
    func run(agent: AIAgent, model: String, instructions: String, input: String, web: Bool = false, effort: String? = nil,
             codexResume: String? = nil,
             onThread: ((String) -> Void)? = nil,
             onText: @escaping (String) -> Void, onFinish: @escaping (String?) -> Void) {
        let name = agent.cliName
        guard let path = Self.executable(name) else {
            onFinish(String(format: L("%@ is not installed (command “%@” not found)."), agent.title, name))
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.currentDirectoryURL = Self.workspace
        p.environment = Self.environment

        let stdinText: String
        switch agent {
        case .codex:
            // Lecture seule, sans trace de session, sans notification (ni Notch ni Computer Use), sans MCP ni plugins.
            // Conversation : session gardée (reprise au message suivant) ; action rapide : éphémère.
            let chat = onThread != nil
            var args = ["exec"]
            if let codexResume { args += ["resume", codexResume] }
            args += ["--json", "--skip-git-repo-check", "-c", "notify=[]", "-c", "model_reasoning_effort=\"\(effort ?? "low")\""]
            if !chat { args += ["--ephemeral"] }
            args += ["-c", web ? "web_search=\"live\"" : "web_search=\"disabled\""]
            if codexResume == nil { args += ["-s", "read-only", "-C", Self.workspace.path] }
            args += CodexConfig.lightweightOverrides()
            if !model.isEmpty { args += ["-m", model] }
            args.append("-")
            p.arguments = args
            stdinText = instructions.isEmpty ? input : instructions + "\n\n<texte>\n" + input + "\n</texte>"
        case .claudeCode, .api:
            // Mode non interactif, sans hooks (pas d'activité parasite dans l'encoche), sans outils, sans session gardée.
            var args = ["-p", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
                        "--no-session-persistence", "--settings", "{\"disableAllHooks\":true}",
                        "--system-prompt", instructions]
            args += web ? ["--allowedTools", "WebSearch WebFetch ToolSearch", "--disallowedTools", "Bash Edit Write Read Glob Grep NotebookEdit Task Agent"]
                        : ["--disallowedTools", "Bash Edit Write Read Glob Grep WebFetch WebSearch NotebookEdit Task Agent"]
            if !model.isEmpty { args += ["--model", model] }
            if let effort { args += ["--effort", effort] }
            p.arguments = args
            stdinText = input
        }

        let out = Pipe(), err = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = inp
        var buffer = Data()
        var errors = Data()
        var failure: String?
        var hasCodexMessage = false
        let outputLock = NSLock()
        let parse: (String) -> Void = { line in
            guard let event = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return }
            if agent == .codex {
                switch event["type"] as? String {
                case "thread.started":
                    if let id = event["thread_id"] as? String { onThread?(id) }
                case "item.completed":
                    if let item = event["item"] as? [String: Any], item["type"] as? String == "agent_message",
                       let text = item["text"] as? String, !text.isEmpty {
                        onText((hasCodexMessage ? "\n\n" : "") + text)
                        hasCodexMessage = true
                    }
                case "turn.failed", "error":
                    let detail = event["error"] as? [String: Any]
                    let message = (detail?["message"] ?? event["message"]) as? String
                    let code = (detail?["code"] ?? event["code"]) as? String
                    failure = [code, message].compactMap { $0 }.joined(separator: ": ")
                    if failure?.isEmpty == true { failure = L("Codex reported an error.") }
                default: break
                }
            } else {
                if event["type"] as? String == "stream_event", let e = event["event"] as? [String: Any],
                   e["type"] as? String == "content_block_delta", let delta = e["delta"] as? [String: Any],
                   delta["type"] as? String == "text_delta", let text = delta["text"] as? String {
                    onText(text)
                } else if event["type"] as? String == "result", event["is_error"] as? Bool == true {
                    failure = event["result"] as? String ?? L("Claude Code reported an error.")
                }
            }
        }
        out.fileHandleForReading.readabilityHandler = { handle in
            outputLock.withLock {
                let chunk = handle.availableData
                guard !chunk.isEmpty else { return }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex...newline)
                    parse(line)
                }
            }
        }
        err.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            outputLock.withLock { errors = Data((errors + chunk).suffix(4096)) }
        }
        p.terminationHandler = { proc in
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            // Fin de la sortie qui n'aurait pas encore été lue.
            let error = outputLock.withLock { () -> String? in
                buffer.append(out.fileHandleForReading.readDataToEndOfFile())
                for line in String(decoding: buffer, as: UTF8.self).split(separator: "\n") { parse(String(line)) }
                if proc.terminationReason == .uncaughtSignal { return nil }
                if proc.terminationStatus != 0, failure == nil {
                    let tail = String(decoding: errors.suffix(400), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    return String(format: L("%@ stopped (code %d)"), agent.title, Int(proc.terminationStatus)) + (tail.isEmpty ? "." : " : " + tail)
                }
                return failure
            }
            onFinish(error)
        }
        do {
            try p.run()
        } catch {
            onFinish(String(format: L("Could not launch %@: %@"), agent.title, error.localizedDescription))
            return
        }
        process = p
        inp.fileHandleForWriting.write(Data(stdinText.utf8))
        try? inp.fileHandleForWriting.close()
    }

    func cancel() {
        if process?.isRunning == true { process?.terminate() }
        process = nil
    }
}
