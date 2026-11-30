import Foundation

/// How the agents write their answers. "Teaching" follows Mathieu Nebra's method (OpenClassrooms), kept short:
/// the user wants to understand the terms without having to read long answers.
enum AnswerStyle: String, CaseIterable, Identifiable {
    case standard, teaching
    var id: String { rawValue }
    static let key = "answerStyle"
    static var current: AnswerStyle { AnswerStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .standard }

    var title: String {
        switch self { case .standard: L("Direct"); case .teaching: L("Teaching") }
    }

    var summary: String {
        switch self {
        case .standard: L("Short, direct answers.")
        case .teaching: L("Mathieu Nebra's method (OpenClassrooms): a concrete example first, one idea at a time, each technical term explained in plain words. Still short.")
        }
    }

    /// Part of the agents' instructions (a change starts a new session, as for the language).
    var instruction: String {
        switch self {
        case .standard: return ""
        case .teaching:
            return " Teach like Mathieu Nebra in his OpenClassrooms courses, and stay brief: start from a concrete situation or example from the user's context, then give the idea; one idea at a time, from simple to complex; the first time a technical term appears, put it in bold and explain it in a few plain words (an everyday analogy when it helps); say why it matters to the user. Short sentences and paragraphs, no filler, no repetition, no long introductions. Aim for about 150 words; go longer only when the user asks for depth or the task needs code or steps. When the answer has several parts, end with a one-line « En résumé » (or « In summary ») in the user's language."
        }
    }
}
