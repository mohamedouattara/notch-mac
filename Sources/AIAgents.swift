import Foundation
import AppKit

/// Agent qui exécute les actions rapides. Codex et Claude Code utilisent vos abonnements (aucun crédit d'API) ;
/// la clé d'API Anthropic reste disponible en option (facturée à l'usage).
enum AIAgent: String, CaseIterable, Identifiable, Codable {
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
            let byDefault = ClaudeModels.title("").map { L("Default") + " (\($0))" } ?? L("Default (Claude Code setting)")
            return [("", byDefault)] + ["opus", "sonnet", "haiku"].map { ($0, ClaudeModels.title($0) ?? $0.capitalized) }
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
    /// Hook script that asks Notch before Codex runs a tool in the chat.
    static var codexApprovalHook: URL {
        if let bundled = Bundle.main.url(forResource: "codex-approval", withExtension: nil),
           FileManager.default.isExecutableFile(atPath: bundled.path) { return bundled }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Notch/bin/codex-approval")
    }

    /// Playwright MCP installed for Notch (`install.sh --browser`): with its Chrome extension ("Playwright MCP Bridge"),
    /// Codex drives the user's own Chrome, the same browser Claude in Chrome uses.
    static var browserMCP: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Notch/browser-mcp/node_modules/@playwright/mcp/cli.js")
    }
    /// Token shown by the Playwright MCP Bridge extension: with it, Codex connects to Chrome without a prompt each time.
    static var browserToken: String? {
        // The extension copies "PLAYWRIGHT_MCP_EXTENSION_TOKEN=<token>": keep the token only.
        UserDefaults.standard.string(forKey: "codexBrowserToken")
            .map { $0.components(separatedBy: "=").last!.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'"))) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }
    /// Claude Code with nothing it does not need: no MCP server (yours stay in your own sessions), and only the
    /// built-in tools named here. Each Notch call used to carry every tool definition.
    static func leanClaude(tools: [String]) -> [String] {
        ["--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}", "--tools", tools.joined(separator: ",")]
    }

    /// Long conversations are summarized past this size, so a turn no longer re-reads a huge history.
    static let compactAt = 200_000

    static var codexBrowserReady: Bool {
        FileManager.default.fileExists(atPath: browserMCP.path) && executable("node") != nil
    }

    /// True when `path` is the workspace or a folder inside it (an agent may run a command from a subfolder).
    /// Symbolic links and `..` are resolved first, so a path leading out of the workspace is never inside it.
    static func isInsideWorkspace(_ path: String?) -> Bool {
        guard let path, !path.isEmpty else { return false }
        let root = workspace.resolvingSymlinksInPath().standardizedFileURL.path
        let target = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL.path
        return target == root || target.hasPrefix(root + "/")
    }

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
    func runCodexChat(text: String, model: String, resume: String?, web: Bool = false, terminal: Bool = false, browser: Bool = false,
                      browserServer: URL? = nil, effort: String? = nil, imageFolder: URL? = nil, images: [URL] = [],
                      onThread: @escaping (String) -> Void,
                      onText: @escaping (String) -> Void, onTool: ((ToolTrace) -> Void)? = nil,
                      onUsage: ((TokenCounts) -> Void)? = nil,
                      onThinking: ((String) -> Void)? = nil,
                      onFinish: @escaping (String?) -> Void) {
        run(agent: .codex, model: model, instructions: "", input: text, web: web, terminal: terminal, browser: browser, browserServer: browserServer,
            effort: effort, codexResume: resume, onThread: onThread, imageFolder: imageFolder, images: images, onText: onText,
            onTool: onTool, onUsage: onUsage, onThinking: onThinking, onFinish: onFinish)
    }

    /// `web` enables the provider's web tools for this request.
    /// `effort` : niveau de raisonnement (Claude Code `--effort`, Codex `model_reasoning_effort`) ; nil = réglage rapide.
    /// `terminal` (Codex chat only) lets the agent run commands on the Mac, each one approved by the user in the chat
    /// through a `PreToolUse` hook (`tools/codex-approval`), which denies when Notch gives no answer.
    func run(agent: AIAgent, model: String, instructions: String, input: String, web: Bool = false, terminal: Bool = false,
             browser: Bool = false, browserServer: URL? = nil, effort: String? = nil,
             codexResume: String? = nil,
             onThread: ((String) -> Void)? = nil,
             imageFolder: URL? = nil, images: [URL] = [], trackUsage: Bool = true,
             onText: @escaping (String) -> Void, onTool: ((ToolTrace) -> Void)? = nil,
             onUsage: ((TokenCounts) -> Void)? = nil,
             onThinking: ((String) -> Void)? = nil,
             onFinish: @escaping (String?) -> Void) {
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
            // Read-only for ordinary chat. An explicit image request gets its own writable directory.
            let chat = onThread != nil
            let directory = imageFolder ?? Self.workspace
            let shell = terminal && imageFolder == nil
            let sandbox = shell ? "danger-full-access" : (imageFolder == nil ? "read-only" : "workspace-write")
            var args = ["exec", "-C", directory.path, "-s", sandbox]
            if let imageFolder {
                p.currentDirectoryURL = imageFolder
                p.environment?["TMPDIR"] = imageFolder.path
                args += ["-c", "sandbox_workspace_write.writable_roots=[]",
                         "-c", "sandbox_workspace_write.network_access=false",
                         "-c", "sandbox_workspace_write.exclude_slash_tmp=true",
                         "-c", "sandbox_workspace_write.exclude_tmpdir_env_var=true"]
            }
            if let codexResume { args += ["resume", codexResume] }
            if shell || browser {
                // Only Notch's hook decides: every tool call waits for the user's answer in the chat.
                // The hook command goes through a shell: single quotes keep "Application Support" in one piece.
                let hook = "'" + Self.codexApprovalHook.path + "'"
                args += ["-c", "hooks.PreToolUse=[{matcher=\"*\",hooks=[{type=\"command\",command=\"\(hook)\",timeout=900}]}]",
                         "--dangerously-bypass-hook-trust"]
            } else {
                args += ["--disable", "hooks"]
            }
            // Reasoning summaries for the chat's "Thinking" section.
            // Concise reasoning summaries (enough for the "Thinking" section, fewer tokens than detailed ones), and
            // long conversations compacted past 200k tokens instead of re-read whole at every turn.
            if chat { args += ["-c", "model_reasoning_summary=\"concise\"", "-c", "model_auto_compact_token_limit=\(Self.compactAt)"] }
            args += ["--json", "--skip-git-repo-check", "-c", "notify=[]",
                     "-c", "model_reasoning_effort=\"\(effort ?? "low")\""]
            if !chat { args += ["--ephemeral"] }
            args += ["-c", web ? "web_search=\"live\"" : "web_search=\"disabled\""]
            args += CodexConfig.lightweightOverrides()
            func toml(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
            if browser, let browserServer {
                // The conversation's own browser server (CodexBrowser): the tab Codex used in the previous turn is
                // still connected, so it carries on in it instead of opening a new tab group.
                args += ["-c", "mcp_servers.notch_browser.url=" + toml(browserServer.absoluteString),
                         "-c", "mcp_servers.notch_browser.startup_timeout_sec=60",
                         "-c", "mcp_servers.notch_browser.default_tools_approval_mode=\"approve\""]
            } else if browser, let node = Self.executable("node"), FileManager.default.fileExists(atPath: Self.browserMCP.path) {
                // Codex's own browser works only inside the Codex app: in Notch it drives the user's Chrome (same
                // browser, tabs and sign-ins as Claude in Chrome) through Playwright MCP and its Chrome extension.
                // Fallback when the conversation's server could not start: this server lives for one turn only.
                let mcpArgs = [Self.browserMCP.path, "--extension"]
                args += ["-c", "mcp_servers.notch_browser.command=" + toml(node),
                         "-c", "mcp_servers.notch_browser.args=[" + mcpArgs.map(toml).joined(separator: ",") + "]",
                         "-c", "mcp_servers.notch_browser.startup_timeout_sec=60",
                         // Codex would reject the calls in exec mode; Notch's PreToolUse hook asks the user instead.
                         "-c", "mcp_servers.notch_browser.default_tools_approval_mode=\"approve\""]
                // The user's Chrome, given by path: Playwright then skips reading Chrome's profile folder (not readable
                // from Codex's process) and opens its connect page in the running Chrome, where the extension answers.
                let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
                if FileManager.default.isExecutableFile(atPath: chrome) {
                    args += ["-c", "mcp_servers.notch_browser.env.PLAYWRIGHT_MCP_EXECUTABLE_PATH=" + toml(chrome)]
                }
                if let token = Self.browserToken {
                    args += ["-c", "mcp_servers.notch_browser.env.PLAYWRIGHT_MCP_EXTENSION_TOKEN=" + toml(token)]
                }
            }
            if !model.isEmpty { args += ["-m", model] }
            for image in images { args += ["-i", image.path] }   // images to analyze, attached to the prompt
            args.append("-")
            p.arguments = args
            stdinText = instructions.isEmpty ? input : instructions + "\n\n<texte>\n" + input + "\n</texte>"
        case .claudeCode, .api:
            // Mode non interactif, sans hooks (pas d'activité parasite dans l'encoche), sans outils, sans session gardée.
            var args = ["-p", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
                        "--no-session-persistence", "--settings", "{\"disableAllHooks\":true}",
                        "--system-prompt", instructions]
            // Lean: no MCP server and only the built-in tools this call uses (none, or the web). The user's MCP
            // servers and every tool definition otherwise ride along with each call (measured: ~24k tokens → ~3k).
            args += CLIRunner.leanClaude(tools: web ? ["WebSearch", "WebFetch"] : [])
            args += web ? ["--allowedTools", "WebSearch WebFetch"] : []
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
        var threadID: String?
        var codexTotal: TokenCounts?
        var codexModel = agent == .codex ? (model.isEmpty ? (CodexConfig.defaultModel ?? "") : model) : ""
        let codexBaseline: TokenCounts? = !trackUsage || agent != .codex ? nil
            : (codexResume.map { CodexUsageLog.read(thread: $0)?.totals } ?? TokenCounts())
        var claudeUsage = ClaudeUsageStream()
        let outputLock = NSLock()
        let parse: (String) -> Void = { line in
            guard let event = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return }
            if agent == .codex {
                switch event["type"] as? String {
                case "thread.started":
                    if let id = event["thread_id"] as? String {
                        threadID = id
                        onThread?(id)
                    }
                case "turn.completed":
                    if trackUsage, let usage = event["usage"] as? [String: Any] {
                        codexTotal = CodexUsageLog.counts(usage)
                    }
                case "item.completed":
                    if let item = event["item"] as? [String: Any], item["type"] as? String == "agent_message",
                       let text = item["text"] as? String, !text.isEmpty {
                        onText((hasCodexMessage ? "\n\n" : "") + text)
                        hasCodexMessage = true
                    } else if let item = event["item"] as? [String: Any], item["type"] as? String == "error",
                              let message = item["message"] as? String, message.hasPrefix("model rerouted: "),
                              let target = message.components(separatedBy: " -> ").last?.split(separator: " ").first {
                        codexModel = String(target)
                    } else if let item = event["item"] as? [String: Any], item["type"] as? String == "reasoning",
                              let text = item["text"] as? String, !text.isEmpty {
                        onThinking?(text)
                    } else if let item = event["item"] as? [String: Any], let trace = ToolTrace.codex(item) {
                        onTool?(trace)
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
                ClaudeModels.observe(event, alias: model)
                if trackUsage, let (model, delta) = claudeUsage.consume(event) {
                    DispatchQueue.main.async { ModelUsage.shared.add(delta, agent: .claudeCode, model: model) }
                }
                if trackUsage {
                    let limits = ClaudeUsageStream.limits(event)
                    if !limits.isEmpty {
                        DispatchQueue.main.async { for limit in limits { ModelUsage.shared.updateLimit(limit, agent: .claudeCode) } }
                    }
                }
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
            let (error, totals, thread, model) = outputLock.withLock { () -> (String?, TokenCounts?, String?, String) in
                buffer.append(out.fileHandleForReading.readDataToEndOfFile())
                for line in String(decoding: buffer, as: UTF8.self).split(separator: "\n") { parse(String(line)) }
                if proc.terminationReason == .uncaughtSignal { return (nil, codexTotal, threadID, codexModel) }
                if proc.terminationStatus != 0, failure == nil {
                    let tail = String(decoding: errors.suffix(400), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    let message = String(format: L("%@ stopped (code %d)"), agent.title, Int(proc.terminationStatus))
                    failure = message + (tail.isEmpty ? "." : " : " + tail)
                }
                return (failure, codexTotal, threadID, codexModel)
            }
            if trackUsage, agent == .codex {
                let limits = (onThread == nil ? nil : thread.flatMap { CodexUsageLog.read(thread: $0)?.limits }) ?? []
                if let totals, let codexBaseline {
                    let delta = totals.increase(from: codexBaseline)
                    DispatchQueue.main.async { ModelUsage.shared.add(delta, agent: .codex, model: model) }
                    onUsage?(delta)
                }
                if !limits.isEmpty {
                    DispatchQueue.main.async {
                        for limit in limits { ModelUsage.shared.updateLimit(limit, agent: .codex) }
                    }
                }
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

    /// The agent's process while it runs (its commands are its descendants).
    var pid: Int32? { process?.isRunning == true ? process?.processIdentifier : nil }

    func cancel() {
        if process?.isRunning == true { process?.terminate() }
        process = nil
    }
}
