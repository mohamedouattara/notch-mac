import Foundation

/// Profondeur d'une réponse : un agent, un agent relu par l'autre, ou un débat entre les deux.
enum AnswerDepth: String, CaseIterable, Identifiable {
    case quick, verified, debate
    var id: String { rawValue }
    var title: String {
        switch self {
        case .quick: "Rapide"
        case .verified: "Vérifié"
        case .debate: "Débat"
        }
    }
    var detail: String {
        switch self {
        case .quick: "Un agent, le plus rapide adapté à la tâche"
        case .verified: "Une réponse, relue et corrigée par l'autre agent"
        case .debate: "Les deux agents répondent, se critiquent, puis une synthèse"
        }
    }
}

/// Une étape visible du débat (« Voir le débat »).
struct DebateStep: Identifiable, Codable, Equatable {
    var id = UUID()
    let agent: String        // « Claude », « Codex », « Synthèse »
    let phase: String        // « Réponse », « Critique », « Synthèse », « Relecture »
    let text: String
}

/// Résultat d'une réponse à plusieurs agents.
struct DebateResult: Codable, Equatable {
    var answer: String
    var finalAnswer: String?          // valeur après « RÉPONSE : » si la question en demande une
    var agreement: Bool               // les deux agents s'accordent sur la réponse finale
    var disagreements: String?        // divergences restantes (débat sans accord)
    var steps: [DebateStep]
    var calls: Int
    var seconds: Double
}

/// Orchestration « Vérifié » et « Débat ». Chaque étape est un appel ponctuel (pas de session) aux agents
/// installés, via vos abonnements ; les deux premières réponses sont produites en parallèle et sans s'influencer.
/// Arrêt anticipé : si les deux agents donnent la même réponse finale, il n'y a ni critique ni synthèse.
@MainActor
final class DebateEngine {
    /// Phase en cours, pour l'affichage (« Claude et Codex réfléchissent… »).
    var onPhase: ((String) -> Void)?
    private var runners: [CLIRunner] = []
    private var cancelled = false

    static let answerRule = "Termine ta réponse par une ligne « RÉPONSE : <valeur seule, sans unité ni phrase> »."

    func cancel() {
        cancelled = true
        runners.forEach { $0.cancel() }
    }

    /// Modèle Claude pour la question : le plus rapide parmi les modèles adaptés au niveau de la tâche.
    private func claudeModel(_ question: String, minimum: TaskTier? = nil) -> String {
        TaskRouter.decide(action: nil, text: question, minimum: minimum).model
    }

    func run(_ depth: AnswerDepth, question: String, web: Bool = false, completion: @escaping (DebateResult?, String?) -> Void) {
        cancelled = false
        let start = Date()
        let claude = claudeModel(question, minimum: web ? .standard : nil)
        let rule = Self.answerRule
        switch depth {
        case .quick:
            onPhase?("Claude réfléchit…")
            ask(.claudeCode, claude, prompt: question + "\n\n" + rule, web: web) { a, e in
                guard let a else { return completion(nil, e) }
                completion(DebateResult(answer: a, finalAnswer: Self.final(a), agreement: true, disagreements: nil,
                                        steps: [DebateStep(agent: "Claude", phase: "Réponse", text: a)],
                                        calls: 1, seconds: Date().timeIntervalSince(start)), nil)
            }
        case .verified:
            onPhase?("Claude répond…")
            ask(.claudeCode, claude, prompt: question + "\n\n" + rule, web: web) { [weak self] a, e in
                guard let self, let a else { return completion(nil, e) }
                self.onPhase?("Codex relit et vérifie…")
                let review = """
                Question posée :
                \(question)

                Réponse d'un autre assistant :
                \(a)

                Vérifie cette réponse de façon indépendante et rigoureuse : refais le raisonnement ou les calculs, cherche les erreurs et les oublis. Si elle est juste, confirme-la brièvement. Sinon, corrige-la. \(rule)
                """
                self.ask(.codex, "", prompt: review, web: web) { b, e in
                    guard let b else { return completion(nil, e) }
                    let agree = Self.same(Self.final(a), Self.final(b))
                    completion(DebateResult(answer: b, finalAnswer: Self.final(b), agreement: agree,
                                            disagreements: agree ? nil : "La relecture a modifié la réponse initiale.",
                                            steps: [DebateStep(agent: "Claude", phase: "Réponse", text: a),
                                                    DebateStep(agent: "Codex", phase: "Relecture", text: b)],
                                            calls: 2, seconds: Date().timeIntervalSince(start)), nil)
                }
            }
        case .debate:
            debate(question: question, claude: claude, web: web, start: start, completion: completion)
        }
    }

    private func debate(question: String, claude: String, web: Bool, start: Date,
                        completion: @escaping (DebateResult?, String?) -> Void) {
        let rule = Self.answerRule
        onPhase?("Claude et Codex réfléchissent…")
        both(.init(agent: .claudeCode, model: claude, prompt: question + "\n\n" + rule),
             .init(agent: .codex, model: "", prompt: question + "\n\n" + rule), web: web) { [weak self] a, b in
            guard let self else { return }
            guard let a, let b else { return completion(nil, "Un des agents n'a pas répondu.") }
            var steps = [DebateStep(agent: "Claude", phase: "Réponse", text: a), DebateStep(agent: "Codex", phase: "Réponse", text: b)]
            if Self.same(Self.final(a), Self.final(b)) {
                // Accord dès le premier tour : pas de critique ni de synthèse.
                return completion(DebateResult(answer: a, finalAnswer: Self.final(a), agreement: true, disagreements: nil,
                                               steps: steps, calls: 2, seconds: Date().timeIntervalSince(start)), nil)
            }
            self.onPhase?("Désaccord : critique croisée…")
            func critique(_ own: String, _ other: String) -> String {
                """
                Question :
                \(question)

                Ta réponse :
                \(own)

                Réponse d'un autre assistant :
                \(other)

                Vos réponses finales diffèrent. Examine la réponse de l'autre assistant de façon critique : relève précisément ses erreurs, puis vérifie aussi ta propre réponse. Ne cède pas à un argument s'il est faux ; change d'avis seulement si tu constates une erreur. Donne ensuite ta réponse finale révisée. \(rule)
                """
            }
            self.both(.init(agent: .claudeCode, model: claude, prompt: critique(a, b)),
                      .init(agent: .codex, model: "", prompt: critique(b, a)), web: web) { a2, b2 in
                guard let a2, let b2 else { return completion(nil, "Un des agents n'a pas répondu à la critique.") }
                steps += [DebateStep(agent: "Claude", phase: "Critique", text: a2), DebateStep(agent: "Codex", phase: "Critique", text: b2)]
                if Self.same(Self.final(a2), Self.final(b2)) {
                    return completion(DebateResult(answer: a2, finalAnswer: Self.final(a2), agreement: true, disagreements: nil,
                                                   steps: steps, calls: 4, seconds: Date().timeIntervalSince(start)), nil)
                }
                self.onPhase?("Synthèse…")
                let synthesis = """
                Question :
                \(question)

                Position finale de l'assistant A :
                \(a2)

                Position finale de l'assistant B :
                \(b2)

                Tranche entre ces deux positions de façon impartiale : refais le raisonnement toi-même, sans favoriser l'une ou l'autre. Rédige la meilleure réponse, puis une section « Désaccords restants » qui liste les objections que tu ne retiens pas et pourquoi. \(rule)
                """
                // Synthèse par le modèle Claude le plus capable (niveau exigeant).
                self.ask(.claudeCode, TaskTier.demanding.allowedModels[0], prompt: synthesis, web: web) { s, e in
                    guard let s else { return completion(nil, e) }
                    steps.append(DebateStep(agent: "Synthèse", phase: "Synthèse", text: s))
                    let disagreements = s.components(separatedBy: "Désaccords restants").dropFirst().first?
                        .trimmingCharacters(in: CharacterSet(charactersIn: " :\n*#"))
                    completion(DebateResult(answer: s, finalAnswer: Self.final(s), agreement: false, disagreements: disagreements,
                                            steps: steps, calls: 5, seconds: Date().timeIntervalSince(start)), nil)
                }
            }
        }
    }

    /// Second avis sur une réponse déjà donnée : l'autre agent la vérifie et la corrige si besoin.
    func review(question: String, answer: String, reviewer: AIAgent, web: Bool, completion: @escaping (DebateResult?, String?) -> Void) {
        cancelled = false
        let start = Date()
        let prompt = """
        Question posée :
        \(question)

        Réponse d'un autre assistant :
        \(answer)

        Vérifie cette réponse de façon indépendante et rigoureuse : refais le raisonnement, cherche les erreurs et les oublis. Si elle est juste, confirme-la brièvement. Sinon, corrige-la. \(Self.answerRule)
        """
        let model = reviewer == .claudeCode ? claudeModel(question, minimum: .standard) : ""
        ask(reviewer, model, prompt: prompt, web: web) { b, e in
            guard let b else { return completion(nil, e) }
            let agree = Self.same(Self.final(answer), Self.final(b))
            let name = reviewer == .codex ? "Codex" : "Claude"
            completion(DebateResult(answer: b, finalAnswer: Self.final(b), agreement: agree,
                                    disagreements: agree ? nil : "\(name) a corrigé la réponse initiale.",
                                    steps: [DebateStep(agent: name == "Codex" ? "Claude" : "Codex", phase: "Réponse", text: answer),
                                            DebateStep(agent: name, phase: "Relecture", text: b)],
                                    calls: 1, seconds: Date().timeIntervalSince(start)), nil)
        }
    }

    // MARK: Appels

    private struct Call { let agent: AIAgent; let model: String; let prompt: String }

    /// Deux appels en parallèle ; la suite attend les deux réponses.
    private func both(_ x: Call, _ y: Call, web: Bool, completion: @escaping (String?, String?) -> Void) {
        var rx: String??, ry: String??
        let done = { if let rx, let ry { completion(rx, ry) } }
        ask(x.agent, x.model, prompt: x.prompt, web: web) { r, _ in rx = .some(r); done() }
        ask(y.agent, y.model, prompt: y.prompt, web: web) { r, _ in ry = .some(r); done() }
    }

    private func ask(_ agent: AIAgent, _ model: String, prompt: String, web: Bool, completion: @escaping (String?, String?) -> Void) {
        guard !cancelled else { return completion(nil, "Annulé.") }
        let runner = CLIRunner()
        runners.append(runner)
        var text = ""
        let started = Date()
        var measured = false
        runner.run(agent: agent, model: model,
                   instructions: "Tu es un assistant rigoureux. Réponds en français, de façon concise." + (web ? " Tu peux chercher sur le web et citer tes sources." : ""),
                   input: prompt, web: web,
                   onText: { chunk in
                       DispatchQueue.main.async {
                           if !measured { measured = true; LatencyBench.shared.record(agent: agent, model: model, seconds: Date().timeIntervalSince(started)) }
                           text += chunk
                       }
                   },
                   onFinish: { error in
                       DispatchQueue.main.async { completion(error == nil && !text.isEmpty ? text : nil, error ?? (text.isEmpty ? "Réponse vide." : nil)) }
                   })
    }

    // MARK: Réponse finale

    /// Valeur après la dernière ligne « RÉPONSE : ».
    nonisolated static func final(_ text: String) -> String? {
        let lines = text.components(separatedBy: "\n").reversed()
        for line in lines {
            let clean = line.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
            if let range = clean.range(of: "RÉPONSE", options: [.caseInsensitive, .diacriticInsensitive]) {
                let rest = clean[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " :：-—"))
                if !rest.isEmpty { return rest }
            }
        }
        return nil
    }

    /// Comparaison tolérante : nombres comparés numériquement (espaces, unités et virgule décimale ignorés),
    /// sinon texte sans casse, accents ni ponctuation, l'un pouvant contenir l'autre (« Nord » / « région Nord »).
    nonisolated static func same(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        if let x = number(a), let y = number(b) { return abs(x - y) < 0.005 }
        func norm(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).filter { $0.isLetter || $0.isNumber }
        }
        let na = norm(a), nb = norm(b)
        guard !na.isEmpty, !nb.isEmpty else { return false }
        return na == nb || na.contains(nb) || nb.contains(na)
    }

    /// Premier nombre d'un texte (« 1 085 lots » → 1085 ; « -12,5 € » → -12.5).
    nonisolated static func number(_ s: String) -> Double? {
        let compact = s.filter { !$0.isWhitespace }
        guard let regex = try? NSRegularExpression(pattern: #"-?\d+(?:[.,]\d+)?"#),
              let m = regex.firstMatch(in: compact, range: NSRange(compact.startIndex..., in: compact)),
              let r = Range(m.range, in: compact) else { return nil }
        return Double(compact[r].replacingOccurrences(of: ",", with: "."))
    }
}
