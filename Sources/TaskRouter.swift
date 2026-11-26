import Foundation

/// Niveau d'exigence d'une tâche : il fixe les modèles autorisés (jamais Haiku pour une tâche standard ou exigeante).
enum TaskTier: Int, Comparable, CaseIterable, Identifiable {
    case light, standard, demanding
    var id: Int { rawValue }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .light: "Léger"
        case .standard: "Standard"
        case .demanding: "Exigeant"
        }
    }

    /// Modèles Claude Code autorisés pour ce niveau ; le plus rapide d'entre eux est retenu.
    var allowedModels: [String] {
        switch self {
        case .light: ["haiku", "sonnet"]
        case .standard: ["sonnet", "opus"]
        case .demanding: ["opus"]
        }
    }
}

/// Classe une demande par niveau d'exigence avec des règles locales : instantané, sans appel à une IA ni quota.
/// Puis retient, parmi les modèles autorisés, le plus rapide d'après les mesures (LatencyBench).
@MainActor
enum TaskRouter {
    struct Decision {
        let tier: TaskTier
        let reason: String
        let model: String
    }

    /// Demandes d'analyse, de conception ou de décision : niveau exigeant.
    private static let demandingWords = [
        "architecture", "architectur", "stratégie", "strategy", "concevoir", "conception", "design", "plan d'action",
        "planifier", "roadmap", "feuille de route", "compare", "comparer", "comparaison", "avantages et inconvénients",
        "trade-off", "compromis", "décision", "décider", "recommande", "recommandation", "analyse approfondie",
        "approfondi", "démontre", "prouve", "raisonne", "étape par étape", "step by step", "refactor", "refonte",
        "migration", "audit", "sécurité", "security", "modélisation", "optimise", "optimiser", "diagnostic complet",
    ]
    /// Indices de code, de SQL ou de trace d'erreur : au moins le niveau standard.
    private static let technicalPatterns = [
        "```", "select ", " from ", "traceback", "exception", "error", "erreur", "stack", "def ", "func ", "class ",
        "import ", "=>", "->", "{", "};", ".py\"", ".sql", "dbt", "kubectl", "docker", "pipeline", "api",
    ]

    static func classify(action: AIAction?, text: String) -> (TaskTier, String) {
        let lower = text.lowercased()
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let demanding = demandingWords.first { lower.contains($0) }
        let technical = technicalPatterns.contains { lower.contains($0) }

        if words > 8000 { return (.demanding, "texte très long (\(words) mots)") }
        if let demanding { return (.demanding, "demande d'analyse (« \(demanding) »)") }

        switch action {
        case .rephrase?, .translate?:
            return words > 1500 ? (.standard, "texte long") : (.light, "reformulation ou traduction")
        case .summarize?:
            return words > 1500 ? (.standard, "résumé d'un texte long") : (.light, "résumé d'un texte court")
        case .explain?:
            return words > 3000 ? (.demanding, "erreur longue et complexe") : (.standard, "explication d'erreur")
        case nil:
            if technical { return (.standard, "code, SQL ou erreur détectés") }
            if words <= 25, !lower.contains("pourquoi"), !lower.contains("comment") {
                return (.light, "question courte")
            }
            return (.standard, "question générale")
        }
    }

    /// Décision complète : niveau (éventuellement imposé ou relevé), puis le plus rapide des modèles autorisés.
    static func decide(action: AIAction?, text: String, minimum: TaskTier? = nil, forced: TaskTier? = nil) -> Decision {
        var (tier, reason) = classify(action: action, text: text)
        if let forced { tier = forced; reason = "niveau imposé" }
        else if let minimum, minimum > tier { tier = minimum; reason = "niveau de la conversation" }
        let model = LatencyBench.shared.fastest(among: tier.allowedModels)
        return Decision(tier: tier, reason: reason, model: model)
    }

    static func modelTitle(_ model: String) -> String {
        AIAgent.claudeCode.models.first { $0.id == model }?.title ?? model
    }
}
