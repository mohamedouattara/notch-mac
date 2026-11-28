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
        if let code = recognizer.dominantLanguage?.rawValue { utterance.voice = AVSpeechSynthesisVoice(language: code) }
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

    /// The words only: no code blocks, links reduced to their text, no Markdown symbols.
    static func plain(_ markdown: String) -> String {
        var t = markdown.replacingOccurrences(of: #"```[\s\S]*?```"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"[*_`#>|]+"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
