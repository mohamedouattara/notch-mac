import Foundation
import IOKit.ps

/// Choix automatique de l'agent et du modèle les plus réactifs.
///
/// - Chaque vraie réponse est chronométrée (délai avant le premier texte) : aucune dépense supplémentaire.
/// - Un essai minimal (« Réponds : OK ») est relancé sur les candidats au plus toutes les 6 h, déclenché à
///   l'ouverture d'une conversation, seulement sur secteur et hors mode économie d'énergie.
/// - Le choix utilise la médiane des mesures des 3 derniers jours : instantané, sans attendre de nouvel essai.
@MainActor
final class LatencyBench: ObservableObject {
    static let shared = LatencyBench()

    struct Candidate: Hashable, Codable {
        let agent: String     // AIAgent.rawValue
        let model: String     // "" = modèle par défaut de l'outil
        var key: String { agent + ":" + model }
    }
    struct Sample: Codable {
        let date: Date
        let seconds: Double   // délai avant le premier texte (démarrage compris)
    }

    @Published private(set) var samples: [String: [Sample]] = [:]
    @Published private(set) var probing = false
    private var lastProbe: Date {
        get { UserDefaults.standard.object(forKey: "latencyLastProbe") as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: "latencyLastProbe") }
    }
    private var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch/latency.json")
    }

    /// Candidats évalués : les modèles de Claude Code, et le plus rapide connu de Codex (Codex est nettement plus lent :
    /// inutile de tous les essayer à chaque fois).
    var candidates: [Candidate] {
        var list = ["sonnet", "haiku", "opus"].map { Candidate(agent: AIAgent.claudeCode.rawValue, model: $0) }
        list.append(Candidate(agent: AIAgent.codex.rawValue, model: fastestCodexModel ?? ""))
        return list
    }

    private var fastestCodexModel: String? {
        samples.filter { $0.key.hasPrefix(AIAgent.codex.rawValue + ":") }
            .min { median($0.value) < median($1.value) }
            .map { String($0.key.dropFirst(AIAgent.codex.rawValue.count + 1)) }
    }

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([String: [Sample]].self, from: data) {
            samples = saved
        }
    }

    /// Enregistre une mesure (vraie réponse ou essai).
    func record(agent: AIAgent, model: String, seconds: Double) {
        let key = Candidate(agent: agent.rawValue, model: model).key
        samples[key, default: []].append(Sample(date: Date(), seconds: seconds))
        samples[key] = Array(samples[key]!.suffix(12))
        if let data = try? JSONEncoder().encode(samples) { try? data.write(to: file, options: .atomic) }
    }

    private func median(_ list: [Sample]) -> Double {
        let recent = list.filter { Date().timeIntervalSince($0.date) < 3 * 86400 }.map(\.seconds).sorted()
        guard !recent.isEmpty else { return .infinity }
        return recent[recent.count / 2]
    }

    /// Combinaison la plus rapide d'après les mesures récentes (Claude Code · Sonnet en l'absence de mesure).
    var fastest: (agent: AIAgent, model: String, seconds: Double?) {
        let best = candidates.map { ($0, median(samples[$0.key] ?? [])) }.min { $0.1 < $1.1 }
        guard let (c, s) = best, s.isFinite, let agent = AIAgent(rawValue: c.agent) else { return (.claudeCode, "sonnet", nil) }
        return (agent, c.model, s)
    }

    /// Le plus rapide parmi des modèles Claude Code autorisés (ordre de la liste en l'absence de mesure).
    func fastest(among models: [String]) -> String {
        models.min { a, b in
            median(samples[Candidate(agent: AIAgent.claudeCode.rawValue, model: a).key] ?? [])
                < median(samples[Candidate(agent: AIAgent.claudeCode.rawValue, model: b).key] ?? [])
        } ?? models.first ?? "sonnet"
    }

    /// Relance les essais si les mesures ont plus de 6 h, sur secteur et hors mode économie d'énergie.
    func refreshIfNeeded() {
        guard !probing, Date().timeIntervalSince(lastProbe) > 6 * 3600,
              !ProcessInfo.processInfo.isLowPowerModeEnabled, Self.onPowerAdapter else { return }
        probing = true
        lastProbe = Date()
        probe(candidates)
    }

    /// Essais les uns après les autres (jamais en parallèle : pas de pic de charge).
    private func probe(_ remaining: [Candidate]) {
        guard let next = remaining.first, let agent = AIAgent(rawValue: next.agent) else { probing = false; return }
        let start = Date()
        var first: Double?
        let runner = CLIRunner()
        runner.run(agent: agent, model: next.model, instructions: "Reply only: OK", input: "OK", trackUsage: false,
                   onText: { _ in if first == nil { first = Date().timeIntervalSince(start) } },
                   onFinish: { [weak self] error in
                       DispatchQueue.main.async {
                           guard let self else { return }
                           if error == nil, let first { self.record(agent: agent, model: next.model, seconds: first) }
                           self.probe(Array(remaining.dropFirst()))
                       }
                   })
    }

    static var onPowerAdapter: Bool {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return true }
        return (IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?) == kIOPSACPowerValue
    }
}
