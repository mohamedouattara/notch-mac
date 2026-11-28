import Foundation
import AppKit
import Security

/// Actions IA rapides sur le presse-papiers (API Claude, appel direct en HTTP : pas de SDK officiel pour Swift).
/// Sobriété : rien ne tourne en arrière-plan ; la clé n'est lue qu'au moment de l'action ; l'affichage du texte
/// reçu est regroupé (10 fois par seconde au plus) au lieu d'être redessiné à chaque fragment.
enum AIAction: String, CaseIterable, Identifiable, Codable {
    case summarize, rephrase, translate, explain, debug
    var id: String { rawValue }

    var title: String {
        switch self {
        case .summarize: L("Summarize")
        case .rephrase: L("Rephrase")
        case .translate: L("Translate")
        case .explain: L("Explain")
        case .debug: L("Debug")
        }
    }

    var symbol: String {
        switch self {
        case .summarize: "text.alignleft"
        case .rephrase: "wand.and.stars"
        case .translate: "character.book.closed"
        case .explain: "lightbulb"
        case .debug: "ladybug"
        }
    }

    var instructions: String {
        switch self {
        case .summarize:
            "Summarize the provided text in 3 to 5 short, factual bullet points, in the language of the text. Return only the summary."
        case .rephrase:
            "Rephrase the provided text in a professional, clear and plain tone, in the same language as the original, without changing its meaning. Return only the rephrased text."
        case .translate:
            "If the provided text is in French, translate it into English; otherwise, translate it into French. Keep the formatting. Return only the translation."
        case .explain:
            // Any concept, in plain words, placed in the user's context; a question back when the context is unclear.
            "Explain the concept in the provided text in plain, easy " + AnswerLanguage.actionLanguage + ", for someone who is not a specialist: what it is, why it matters, one concrete everyday example, and the 2 or 3 words to remember. Take the context into account (the text around it, the user's field). If the term can mean different things depending on the context and the text does not say which, start with one short question asking for the context, then give the most likely explanation."
        case .debug:
            "The provided text is an error message (stack trace, SQL, dbt, Python, Azure…). Explain briefly, in " + AnswerLanguage.actionLanguage + ": the likely cause, then the concrete fix, with the command or code to change."
        }
    }
}

/// Modèles proposés : Claude Opus 5.5 par défaut, Claude Haiku 5.5 en option (plus rapide, moins coûteux).
enum AIModel: String, CaseIterable {
    case opus = "claude-opus-5-5"
    case haiku = "claude-haiku-5-5"
    static let key = "aiModel"
    static var current: AIModel {
        get { AIModel(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .opus }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
    var title: String { self == .opus ? "Claude Opus 5.5" : L("Claude Haiku 5.5 (fast, economical)") }
}

/// Clé d'API Anthropic, rangée dans le trousseau macOS.
enum APIKeyStore {
    private static let service = "com.mohamedouattara.Notch", account = "anthropic-api-key"

    static func read() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !key.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    /// Page de la console Claude où l'on crée une clé d'API.
    static let consoleURL = URL(string: "https://platform.claude.com/settings/keys")!

    /// Fenêtre de saisie (champ masqué). « Créer une clé… » ouvre la console, puis la fenêtre revient pour coller la clé.
    @MainActor
    static func prompt() {
        while true {
            let alert = NSAlert()
            alert.messageText = L("Anthropic API key")
            alert.informativeText = "Créez une clé sur platform.claude.com (Settings > API keys), puis collez-la ici. Elle est rangée dans le trousseau macOS et n'est utilisée que lorsque vous lancez une action IA."
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
            field.placeholderString = "sk-ant-…"
            alert.accessoryView = field
            alert.addButton(withTitle: L("Save"))
            alert.addButton(withTitle: L("Cancel"))
            alert.addButton(withTitle: L("Create a key…"))
            NSApp.activate(ignoringOtherApps: true)
            alert.window.initialFirstResponder = field
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                save(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
                return
            case .alertThirdButtonReturn:
                NSWorkspace.shared.open(consoleURL)   // la fenêtre revient pour coller la clé
            default:
                return
            }
        }
    }
}

/// Une action en cours : texte reçu au fil de l'eau, état, annulation.
@MainActor
final class AISession: ObservableObject {
    enum State: Equatable { case idle, running, done, failed(String) }

    @Published private(set) var state: State = .idle
    @Published private(set) var action: AIAction?
    @Published private(set) var text = ""
    /// Agent utilisé pour les prochaines actions (l'agent par défaut au lancement ; modifiable depuis l'île).
    @Published var agent = AIAgent.defaultAgent
    /// Mode automatique : agent et modèle les plus réactifs d'après les mesures récentes.
    @Published var auto = AIAgent.defaultIsAuto

    /// Agent et modèle effectivement utilisés.
    var resolved: (agent: AIAgent, model: String) {
        if auto { let f = LatencyBench.shared.fastest; return (f.agent, f.model) }
        return (agent, agent.model)
    }

    /// Libellé du bouton d'agent : « Auto » (modèle choisi à chaque demande selon la tâche), « Claude Code », « Codex ».
    var chipLabel: String { auto ? "Auto" : agent.title }

    /// Bascule : Automatique → Claude Code → Codex → Automatique.
    func cycleAgent() {
        if auto { auto = false; agent = .claudeCode }
        else if agent == .claudeCode { agent = .codex }
        else { auto = true }
    }
    /// Agent et modèle de l'action affichée.
    @Published private(set) var runLabel = ""
    private var task: Task<Void, Never>?
    private let runner = CLIRunner()
    private var pending = ""
    private var flush: DispatchWorkItem?

    /// Taille maximale acceptée : au-delà, on prévient plutôt que de tronquer en silence.
    static let maxCharacters = 200_000

    var isShowing: Bool { state != .idle }

    func run(_ action: AIAction) {
        cancel()
        self.action = action
        text = ""
        guard let input = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !input.isEmpty else { state = .failed(L("The clipboard contains no text.")); return }
        guard input.count <= Self.maxCharacters else {
            state = .failed(String(format: L("Text too long (%d characters, %d at most)."), input.count, Self.maxCharacters))
            return
        }
        // Automatique : niveau de la tâche d'abord, puis le plus rapide des modèles adaptés (Claude Code).
        var (agent, model) = resolved
        if auto {
            let d = TaskRouter.decide(action: action, text: input)
            agent = .claudeCode
            model = d.model
            runLabel = "Auto · \(d.tier.title) → \(TaskRouter.modelTitle(d.model)) · \(d.reason)"
        } else {
            runLabel = agent.title + " · " + (model.isEmpty ? L("default") : (agent.models.first { $0.id == model }?.title ?? model))
        }
        state = .running
        let started = Date()
        var measured = false
        let instructions = "You are an assistant built into the Mac's notch. Answer concisely, in a directly usable form, without using any tool. " + action.instructions
        if agent != .api {
            // Codex ou Claude Code : votre abonnement, aucun crédit d'API.
            runner.run(agent: agent, model: model, instructions: instructions, input: input,
                       onText: { chunk in DispatchQueue.main.async { [weak self] in
                           if !measured {   // chaque vraie réponse affine le choix automatique
                               measured = true
                               LatencyBench.shared.record(agent: agent, model: model, seconds: Date().timeIntervalSince(started))
                           }
                           self?.append(chunk)
                       } },
                       onFinish: { error in DispatchQueue.main.async { [weak self] in
                           guard let self, self.state == .running else { return }
                           self.finish(error)
                       } })
            return
        }
        guard let key = APIKeyStore.read(), !key.isEmpty else {
            state = .failed(L("Add your Anthropic API key in the Notch menu, or choose Codex or Claude Code."))
            return
        }
        task = Task { [weak self] in
            do {
                try await Self.stream(action: action, input: input, key: key) { chunk in
                    await MainActor.run { self?.append(chunk) }
                }
                await MainActor.run { self?.finish(nil) }
            } catch is CancellationError {
            } catch {
                await MainActor.run { self?.finish(error.localizedDescription) }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        runner.cancel()
        flush?.cancel()
        pending = ""
        state = .idle
        action = nil
        text = ""
    }

    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Regroupe les fragments : l'interface est redessinée 10 fois par seconde au plus.
    private func append(_ chunk: String) {
        pending += chunk
        guard flush == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.text += self.pending
            self.pending = ""
            self.flush = nil
        }
        flush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func finish(_ error: String?) {
        flush?.perform()
        flush?.cancel()
        flush = nil
        if !pending.isEmpty { text += pending; pending = "" }
        if let error { state = .failed(error) } else { state = .done }
    }

    // MARK: Appel de l'API (flux SSE)

    private struct APIError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static func stream(action: AIAction, input: String, key: String,
                               onText: @escaping (String) async -> Void) async throws {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let model = AIModel.current
        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": 4096,
            "stream": true,
            "output_config": ["effort": "low"],   // réponses courtes et rapides
            "system": "You are an assistant built into the Mac's notch. Answer concisely, in a directly usable form. " + action.instructions,
            "messages": [["role": "user", "content": input]],
        ]
        if model == .opus {
            // Repli automatique côté serveur si le modèle décline la requête.
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            body["fallbacks"] = "default"
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            var raw = ""
            for try await line in bytes.lines { raw += line }
            let message = ((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            throw APIError(message: String(format: L("Error %d"), http.statusCode) + (message.map { " : \($0)" } ?? ""))
        }
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8)
            guard let event = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] else { continue }
            switch event["type"] as? String {
            case "content_block_delta":
                if let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                   let text = delta["text"] as? String { await onText(text) }
            case "message_delta":
                if let delta = event["delta"] as? [String: Any], delta["stop_reason"] as? String == "refusal" {
                    throw APIError(message: L("The model declined this request."))
                }
            case "error":
                let message = (event["error"] as? [String: Any])?["message"] as? String ?? L("unknown error")
                throw APIError(message: message)
            default:
                break
            }
        }
    }
}
