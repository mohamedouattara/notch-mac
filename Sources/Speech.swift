import AVFoundation
import NaturalLanguage
import AppKit

/// Reads an answer aloud with a macOS voice in the answer's language (code blocks and Markdown left out).
/// Local and free; nothing runs when nothing is read.
@MainActor
final class Speech: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speech()
    @Published private(set) var speakingID: UUID?
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(_ id: UUID, text: String) {
        if speakingID == id { stop(); return }
        stop()
        let plain = Self.plain(text)
        guard !plain.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: plain)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(plain)
        utterance.voice = Self.voice(for: recognizer.dominantLanguage?.rawValue ?? "en")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.98
        utterance.pitchMultiplier = 1.0
        speakingID = id
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        speakingID = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingID = nil }
    }

    static let voiceKey = "speechVoice"

    /// Novelty voices of macOS, never chosen automatically.
    private static let novelty: Set<String> = ["Albert", "Bad News", "Bahh", "Bells", "Boing", "Bubbles", "Cellos", "Good News",
        "Jester", "Organ", "Superstar", "Trinoids", "Whisper", "Wobble", "Zarvox", "Grandma", "Grandpa", "Rocko", "Junior",
        "Ralph", "Fred", "Kathy", "Eddy", "Flo", "Reed", "Sandy", "Shelley"]

    /// The voice chosen in the settings when it speaks this language, otherwise the best installed one:
    /// premium, then enhanced, the Mac's region first ("fr-FR" before "fr-CA").
    static func voice(for language: String) -> AVSpeechSynthesisVoice? {
        let lang = String(language.prefix(2))
        if let id = UserDefaults.standard.string(forKey: voiceKey), let chosen = AVSpeechSynthesisVoice(identifier: id),
           chosen.language.hasPrefix(lang) { return chosen }
        let region = Locale.current.region?.identifier ?? ""
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(lang) && !novelty.contains($0.name) }
            .max { a, b in
                (a.quality.rawValue, a.language.hasSuffix(region) || a.language == lang + "-" + lang.uppercased() ? 1 : 0)
                    < (b.quality.rawValue, b.language.hasSuffix(region) || b.language == lang + "-" + lang.uppercased() ? 1 : 0)
            } ?? AVSpeechSynthesisVoice(language: language)
    }

    /// Voices worth offering in the settings: enhanced or premium, in French and English first.
    static var goodVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.quality != .default && !novelty.contains($0.name) }
            .sorted { ($0.language, -$0.quality.rawValue, $0.name) < ($1.language, -$1.quality.rawValue, $1.name) }
    }

    /// The words only: no code blocks, links reduced to their text, no Markdown symbols.
    static func plain(_ markdown: String) -> String {
        var t = markdown.replacingOccurrences(of: #"```[\s\S]*?```"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"[*_`#>|]+"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
