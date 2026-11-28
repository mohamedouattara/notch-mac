import Foundation

/// Profondeur d'une réponse : un agent, un agent relu par l'autre, ou un débat entre les deux.
enum AnswerDepth: String, CaseIterable, Identifiable {
    case quick, verified, debate
    var id: String { rawValue }
    var title: String {
        switch self {
        case .quick: L("Quick")
        case .verified: L("Verified")
        case .debate: L("Debate")
        }
    }
    var detail: String {
        switch self {
        case .quick: L("One agent, the fastest suitable for the task")
        case .verified: L("One answer, reviewed and corrected by the other agent")
        case .debate: L("Both agents answer, critique each other, then a synthesis")
        }
    }
}

/// Une étape visible du débat (« Voir le débat »).
struct DebateStep: Identifiable, Codable, Equatable {
    var id = UUID()
    let agent: String        // « Claude », « Codex », « Synthesis »
    let phase: String        // « Answer », « Critique », « Synthesis », « Review »
    let text: String
    var model: String? = nil // modèle et effort utilisés (« Sonnet · high »)
}

/// Résultat d'une réponse à plusieurs agents.
struct DebateResult: Codable, Equatable {
    var answer: String
    var finalAnswer: String?          // valeur après « ANSWER: » si la question en demande une
    var agreement: Bool               // les deux agents s'accordent sur la réponse finale
    var disagreements: String?        // divergences restantes (débat sans accord)
    var steps: [DebateStep]
    var calls: Int
    var seconds: Double
    /// Modèles qui ont participé (« Claude Sonnet · high », « Codex GPT-6.2-Sol · high »).
    var models: [String] = []
}

/// Orchestration « Vérifié » et « Débat » avec les agents en ligne de commande installés sur le Mac
/// (Claude Code et Codex CLI, via vos abonnements : aucune clé d'API). Chaque étape est un appel ponctuel ;
/// les deux premières réponses sont produites en parallèle, sans que les agents se voient.
/// Arrêt anticipé : si les deux réponses finales concordent, il n'y a ni critique ni synthèse.
@MainActor
final class DebateEngine {
    /// Phase en cours, pour l'affichage.
    var onPhase: ((String) -> Void)?
    /// Each model's contribution as it is written (same id while it grows), to follow the exchange live.
    var onStep: ((DebateStep) -> Void)?
    private var runners: [CLIRunner] = []
    private var cancelled = false
    private(set) var limitedAgents: Set<AIAgent> = []
    private(set) var partialAnswer: (agent: AIAgent, text: String, model: String)?
    private var usageLimitError: String?

    /// Les agents répondent dans la langue de la question et terminent par une ligne normalisée.
    static var answerRule: String {
        (AnswerLanguage.current == .auto ? "Answer in the same language as the question." : AnswerLanguage.instruction)
            + " End your reply with a final line « ANSWER: <the value alone, no unit, no sentence> »."
    }
    static let base = "You are a rigorous assistant. Be concise."

    // MARK: Modèles : capacité d'abord

    /// Au minimum Claude Sonnet et Codex GPT-6.2-Sol en effort élevé ; pour une question exigeante,
    /// Claude Opus et un effort supérieur (xhigh). La synthèse utilise toujours Opus en xhigh.
    @MainActor struct Setup {
        let claude: String, claudeEffort: String, codex: String, codexEffort: String
        var claudeLabel: String { "Claude \(TaskRouter.modelTitle(claude)) · \(claudeEffort)" }
        var codexLabel: String { "Codex \(CodexConfig.availableModels().first { $0.id == codex }?.title ?? codex) · \(codexEffort)" }
    }
    static let codexModel = "gpt-6.2-sol"

    static func setup(for question: String) -> Setup {
        let demanding = TaskRouter.classify(action: nil, text: question).0 == .demanding
        return demanding ? Setup(claude: "opus", claudeEffort: "xhigh", codex: codexModel, codexEffort: "xhigh")
                         : Setup(claude: "sonnet", claudeEffort: "high", codex: codexModel, codexEffort: "high")
    }

    func cancel() {
        cancelled = true
        runners.forEach { $0.cancel() }
    }

    // MARK: Vérifié et Débat

    func run(_ depth: AnswerDepth, question: String, web: Bool = false, completion: @escaping (DebateResult?, String?) -> Void) {
        cancelled = false
        let start = Date()
        let s = Self.setup(for: question)
        let rule = Self.answerRule
        switch depth {
        case .quick:
            onPhase?(L("Claude is thinking…"))
            ask(.claudeCode, s.claude, s.claudeEffort, prompt: question + "\n\n" + rule, web: web) { a, e in
                guard let a else { return completion(nil, e) }
                completion(DebateResult(answer: a, finalAnswer: Self.final(a), agreement: true, disagreements: nil,
                                        steps: [DebateStep(agent: "Claude", phase: "Answer", text: a, model: s.claudeLabel)],
                                        calls: 1, seconds: Date().timeIntervalSince(start), models: [s.claudeLabel]), nil)
            }
        case .verified:
            onPhase?(L("Claude answers…"))
            ask(.claudeCode, s.claude, s.claudeEffort, prompt: question + "\n\n" + rule, web: web, step: ("Answer", s.claudeLabel)) { [weak self] a, e in
                guard let self, let a else { return completion(nil, e) }
                self.partialAnswer = (.claudeCode, a, s.claude)
                self.onPhase?(L("Codex reviews and checks…"))
                self.ask(.codex, s.codex, s.codexEffort, prompt: Self.reviewPrompt(question: question, answer: a), web: web,
                         step: ("Review", s.codexLabel)) { b, e in
                    guard let b else { return completion(nil, e) }
                    let agree = Self.same(Self.final(a), Self.final(b))
                    completion(DebateResult(answer: b, finalAnswer: Self.final(b), agreement: agree,
                                            disagreements: agree ? nil : L("The review changed the initial answer."),
                                            steps: [DebateStep(agent: "Claude", phase: "Answer", text: a, model: s.claudeLabel),
                                                    DebateStep(agent: "Codex", phase: "Review", text: b, model: s.codexLabel)],
                                            calls: 2, seconds: Date().timeIntervalSince(start), models: [s.claudeLabel, s.codexLabel]), nil)
                }
            }
        case .debate:
            debate(question: question, setup: s, web: web, start: start, completion: completion)
        }
    }

    static func reviewPrompt(question: String, answer: String) -> String {
        """
        Question:
        \(question)

        Answer from another assistant:
        \(answer)

        Check this answer independently and rigorously: redo the reasoning or the calculations, look for errors and omissions. If it is correct, confirm it briefly. Otherwise, correct it. \(answerRule)
        """
    }

    private func debate(question: String, setup s: Setup, web: Bool, start: Date,
                        completion: @escaping (DebateResult?, String?) -> Void) {
        let rule = Self.answerRule
        let models = [s.claudeLabel, s.codexLabel]
        onPhase?(L("Claude and Codex are thinking…"))
        both(.init(agent: .claudeCode, model: s.claude, effort: s.claudeEffort, prompt: question + "\n\n" + rule, label: s.claudeLabel),
             .init(agent: .codex, model: s.codex, effort: s.codexEffort, prompt: question + "\n\n" + rule, label: s.codexLabel), web: web) { [weak self] a, b in
            guard let self else { return }
            if let a { self.partialAnswer = (.claudeCode, a, s.claude) }
            else if let b { self.partialAnswer = (.codex, b, s.codex) }
            guard let a, let b else { return completion(nil, self.usageLimitError ?? L("One of the agents did not answer.")) }
            var steps = [DebateStep(agent: "Claude", phase: "Answer", text: a, model: s.claudeLabel),
                         DebateStep(agent: "Codex", phase: "Answer", text: b, model: s.codexLabel)]
            if Self.same(Self.final(a), Self.final(b)) {
                return completion(DebateResult(answer: a, finalAnswer: Self.final(a), agreement: true, disagreements: nil,
                                               steps: steps, calls: 2, seconds: Date().timeIntervalSince(start), models: models), nil)
            }
            self.onPhase?(L("Disagreement: cross-critique…"))
            func critique(_ own: String, _ other: String) -> String {
                """
                Question:
                \(question)

                Your answer:
                \(own)

                Answer from another assistant:
                \(other)

                Your final answers differ. Examine the other assistant's answer critically: point out its errors precisely, then check your own answer too. Do not yield to an argument if it is wrong; change your mind only if you find an error. Then give your revised final answer. \(rule)
                """
            }
            self.both(.init(agent: .claudeCode, model: s.claude, effort: s.claudeEffort, prompt: critique(a, b), phase: "Critique", label: s.claudeLabel),
                      .init(agent: .codex, model: s.codex, effort: s.codexEffort, prompt: critique(b, a), phase: "Critique", label: s.codexLabel), web: web) { a2, b2 in
                guard let a2, let b2 else { return completion(nil, self.usageLimitError ?? L("One of the agents did not answer the critique.")) }
                steps += [DebateStep(agent: "Claude", phase: "Critique", text: a2, model: s.claudeLabel),
                          DebateStep(agent: "Codex", phase: "Critique", text: b2, model: s.codexLabel)]
                if Self.same(Self.final(a2), Self.final(b2)) {
                    return completion(DebateResult(answer: a2, finalAnswer: Self.final(a2), agreement: true, disagreements: nil,
                                                   steps: steps, calls: 4, seconds: Date().timeIntervalSince(start), models: models), nil)
                }
                self.onPhase?(L("Synthesis…"))
                let synthesis = """
                Question:
                \(question)

                Final position of assistant A:
                \(a2)

                Final position of assistant B:
                \(b2)

                Decide between these two positions impartially: redo the reasoning yourself, without favoring either. Write the best answer, then a section titled « Remaining disagreements » listing the objections you reject and why. \(rule)
                """
                let synthLabel = "Claude Opus · xhigh"
                self.ask(.claudeCode, "opus", "xhigh", prompt: synthesis, web: web, step: ("Synthesis", synthLabel)) { r, e in
                    guard let r else { return completion(nil, e) }
                    steps.append(DebateStep(agent: "Synthesis", phase: "Synthesis", text: r, model: synthLabel))
                    let disagreements = r.range(of: "Remaining disagreements", options: .caseInsensitive)
                        .map { String(r[$0.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " :\n*#")) }
                    completion(DebateResult(answer: r, finalAnswer: Self.final(r), agreement: false, disagreements: disagreements,
                                            steps: steps, calls: 5, seconds: Date().timeIntervalSince(start),
                                            models: models + [synthLabel]), nil)
                }
            }
        }
    }

    /// Second avis sur une réponse déjà donnée : l'autre agent la vérifie et la corrige si besoin.
    func review(question: String, answer: String, reviewer: AIAgent, web: Bool, completion: @escaping (DebateResult?, String?) -> Void) {
        cancelled = false
        let start = Date()
        let s = Self.setup(for: question)
        let (model, effort, label) = reviewer == .claudeCode ? (s.claude, s.claudeEffort, s.claudeLabel) : (s.codex, s.codexEffort, s.codexLabel)
        ask(reviewer, model, effort, prompt: Self.reviewPrompt(question: question, answer: answer), web: web) { b, e in
            guard let b else { return completion(nil, e) }
            let agree = Self.same(Self.final(answer), Self.final(b))
            let name = reviewer == .codex ? "Codex" : "Claude"
            completion(DebateResult(answer: b, finalAnswer: Self.final(b), agreement: agree,
                                    disagreements: agree ? nil : String(format: L("%@ corrected the initial answer."), name),
                                    steps: [DebateStep(agent: name == "Codex" ? "Claude" : "Codex", phase: "Answer", text: answer),
                                            DebateStep(agent: name, phase: "Review", text: b, model: label)],
                                    calls: 1, seconds: Date().timeIntervalSince(start), models: [label]), nil)
        }
    }

    // MARK: Appels

    private struct Call {
        let agent: AIAgent; let model: String; let effort: String; let prompt: String
        var phase = "Answer"; var label = ""
    }

    /// Deux appels en parallèle ; la suite attend les deux réponses.
    private func both(_ x: Call, _ y: Call, web: Bool, completion: @escaping (String?, String?) -> Void) {
        var rx: String??, ry: String??
        let done = { if let rx, let ry { completion(rx, ry) } }
        ask(x.agent, x.model, x.effort, prompt: x.prompt, web: web, step: (x.phase, x.label)) { r, _ in rx = .some(r); done() }
        ask(y.agent, y.model, y.effort, prompt: y.prompt, web: web, step: (y.phase, y.label)) { r, _ in ry = .some(r); done() }
    }

    private func ask(_ agent: AIAgent, _ model: String, _ effort: String, prompt: String, web: Bool,
                     step: (phase: String, label: String)? = nil,
                     completion: @escaping (String?, String?) -> Void) {
        guard !cancelled else { return completion(nil, L("Cancelled.")) }
        let runner = CLIRunner()
        runners.append(runner)
        var text = ""
        let stepID = UUID()
        let speaker = step?.phase == "Synthesis" ? "Synthesis" : (agent == .codex ? "Codex" : "Claude")
        runner.run(agent: agent, model: model,
                   instructions: Self.base + (web ? " You may search the web; cite your sources (URLs)." : ""),
                   input: prompt, web: web, effort: effort,
                   onText: { [weak self] chunk in DispatchQueue.main.async {
                       text += chunk
                       if let step, let self, !self.cancelled {
                           self.onStep?(DebateStep(id: stepID, agent: speaker, phase: step.phase, text: text, model: step.label))
                       }
                   } },
                   onFinish: { [weak self] error in
                       DispatchQueue.main.async {
                           guard let self, !self.cancelled else { return }
                           if let error, AgentUsageLimit.matches(error) {
                               self.limitedAgents.insert(agent)
                               self.usageLimitError = error
                           }
                           completion(error == nil && !text.isEmpty ? text : nil, error ?? (text.isEmpty ? L("Empty answer.") : nil))
                       }
                   })
    }

    // MARK: Réponse finale

    /// Valeur après la dernière ligne « ANSWER: » (ou « RÉPONSE : »).
    nonisolated static func final(_ text: String) -> String? {
        for line in text.components(separatedBy: "\n").reversed() {
            let clean = line.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
            for marker in ["ANSWER", "RÉPONSE", "REPONSE"] {
                if let range = clean.range(of: marker, options: [.caseInsensitive, .diacriticInsensitive]) {
                    let rest = clean[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " :：-—"))
                    if !rest.isEmpty { return rest }
                }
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
