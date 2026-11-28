import Foundation
import NaturalLanguage

/// Language of the answers (setting): the language of each question by default, or always the same one.
enum AnswerLanguage: String, CaseIterable, Identifiable {
    case auto, fr, en, es, de, pt, it, ar
    var id: String { rawValue }
    static let key = "answerLanguage"
    static var current: AnswerLanguage { AnswerLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto }

    var title: String {
        switch self {
        case .auto: L("Same as my question")
        case .fr: "Français"
        case .en: "English"
        case .es: "Español"
        case .de: "Deutsch"
        case .pt: "Português"
        case .it: "Italiano"
        case .ar: "العربية"
        }
    }

    var englishName: String {
        switch self {
        case .auto: ""
        case .fr: "French"
        case .en: "English"
        case .es: "Spanish"
        case .de: "German"
        case .pt: "Portuguese"
        case .it: "Italian"
        case .ar: "Arabic"
        }
    }

    /// Language of quick actions (Explain, Debug) when answers follow the question: the Mac's own language, since
    /// the copied text (an English error, a term) does not say which language the user reads.
    static var actionLanguage: String {
        if current != .auto { return current.englishName }
        // The language the user writes in (last messages), else the Mac's first language.
        if let written = UserDefaults.standard.string(forKey: writtenKey), let lang = AnswerLanguage(rawValue: written) {
            return lang.englishName
        }
        let code = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        return AnswerLanguage(rawValue: code)?.englishName ?? "English"
    }

    private static let writtenKey = "userWritingLanguage"

    /// Remembers the language of a message the user wrote (long enough to be recognized).
    static func noteWritten(_ text: String) {
        guard text.split(separator: " ").count >= 4 else { return }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let code = recognizer.dominantLanguage?.rawValue, AnswerLanguage(rawValue: code) != nil else { return }
        UserDefaults.standard.set(code, forKey: writtenKey)
    }

    /// Repeated in each message when a language is chosen: global instructions of the CLIs (CLAUDE.md, AGENTS.md)
    /// can ask for another language and would otherwise win.
    static var turnReminder: String? {
        current == .auto ? nil : "(Answer in \(current.englishName).)"
    }

    /// The instruction given to every agent.
    static var instruction: String {
        let lang = current
        return lang == .auto ? "Always answer in the language of the user's last message."
                             : "Always answer in \(lang.englishName), whatever the language of the question."
    }
}
