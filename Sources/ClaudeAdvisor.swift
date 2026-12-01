import Foundation

/// Claude's advisor: a stronger Claude model that the model answering consults at key moments (planning, a hard
/// step), through Claude Code's server-side advisor tool (`--advisor`). Better answers on complex work; each
/// consultation reads the conversation with the advisor model, so it uses more of the Claude usage window.
///
/// One setting for every Claude model in Notch: the advisor applies to each model weaker than it, and Notch leaves
/// it out where it would add nothing (an advisor must be more capable than the model it advises). Codex has no
/// advisor tool.
enum ClaudeAdvisor: String, CaseIterable, Identifiable {
    case off, sonnet, opus
    var id: String { rawValue }
    static let key = "claudeAdvisor"
    static var current: ClaudeAdvisor { ClaudeAdvisor(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .off }

    var title: String {
        switch self { case .off: L("Off"); case .sonnet: "Sonnet"; case .opus: "Opus" }
    }

    /// Capability order of the Claude families (Fable is not offered: as an advisor it needs a separate consent and
    /// usage credits, which a non-interactive Claude Code cannot ask for).
    static func rank(_ model: String) -> Int? {
        let m = model.lowercased()
        if m.contains("haiku") { return 1 }
        if m.contains("sonnet") { return 2 }
        if m.contains("opus") { return 3 }
        if m.contains("fable") || m.contains("mythos") { return 4 }
        return nil
    }

    /// The advisor to pass for this model, or nil when it would not help (the model is as capable, or unknown).
    func argument(for model: String) -> String? {
        guard self != .off, let mine = Self.rank(rawValue), let theirs = Self.rank(model), mine > theirs else { return nil }
        return rawValue
    }

    /// The Claude models of the picker this advisor applies to, for the settings ("Applies to Haiku and Sonnet").
    var appliesTo: [String] {
        guard let mine = Self.rank(rawValue) else { return [] }
        return [("Haiku", 1), ("Sonnet", 2), ("Opus", 3)].filter { $0.1 < mine }.map(\.0)
    }
}
