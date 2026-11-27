import Foundation

/// Selects models using the median time to first text from real requests over the last three days.
@MainActor
final class LatencyBench {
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

    private var samples: [String: [Sample]] = [:]
    private var file: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Notch/latency.json")
    }

    private var candidates: [Candidate] {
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

    /// Records a measurement from a user request.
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

}
