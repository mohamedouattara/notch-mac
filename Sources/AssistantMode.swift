import AVFoundation
import Speech
import SwiftUI

/// Assistant mode, like Siri: hold ⌃⌥Space, speak, release. Notch hears you (macOS speech recognition, on the Mac
/// when possible), acts with the terminal, your Chrome and the web, and answers aloud. Off by default; turned on
/// and off in the settings. What it may do without asking depends on the chosen autonomy.
enum AssistantMode {
    static let enabledKey = "assistantMode"
    static let autonomyKey = "assistantAutonomy"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var autonomy: AssistantAutonomy { AssistantAutonomy(rawValue: UserDefaults.standard.string(forKey: autonomyKey) ?? "") ?? .ask }

    /// Tools the user kept out of the assistant's reach (the others turn on with the mode).
    static let excludedKey = "assistantExcludedTools"
    static var excluded: Set<AssistantTool> {
        Set((UserDefaults.standard.string(forKey: excludedKey) ?? "").split(separator: ",").compactMap { AssistantTool(rawValue: String($0)) })
    }
    static func uses(_ tool: AssistantTool) -> Bool { !excluded.contains(tool) }
    static func setUses(_ tool: AssistantTool, _ on: Bool) {
        var set = excluded
        if on { set.remove(tool) } else { set.insert(tool) }
        UserDefaults.standard.set(set.map(\.rawValue).sorted().joined(separator: ","), forKey: excludedKey)
    }
    /// "web, terminal and browser", or "no tool".
    static var activeToolsTitle: String {
        let names = AssistantTool.allCases.filter(uses).map(\.title)
        guard let last = names.last else { return L("no tool") }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + L(" and ") + last
    }

    static let instructions = " You are the user's voice assistant on their Mac, like Siri. Keep answers short and easy to listen to: plain sentences, no tables, no code unless asked. Do what the user asks with your tools (terminal, browser, web), one step at a time, then say in one sentence what you did or found."
}

/// The tools assistant mode turns on; each can be kept out of its reach.
enum AssistantTool: String, CaseIterable, Identifiable {
    case web, terminal, browser
    var id: String { rawValue }
    var title: String {
        switch self {
        case .web: L("web")
        case .terminal: L("terminal")
        case .browser: L("browser")
        }
    }
    var symbol: String {
        switch self {
        case .web: "globe"
        case .terminal: "terminal"
        case .browser: "macwindow.and.cursorarrow"
        }
    }
}

extension UserDefaults {
    /// Observed by the chat: turning assistant mode on turns its tools on.
    @objc dynamic var assistantMode: Bool { bool(forKey: AssistantMode.enabledKey) }
}

/// How much the assistant may do on the Mac without a click.
enum AssistantAutonomy: String, CaseIterable, Identifiable {
    /// Every action on the Mac waits for approval (default).
    case ask
    /// Reading, opening, searching and ordinary commands run; deleting, sending, buying, installing or changing
    /// settings waits for a click.
    case safe
    /// Everything runs, except obviously destructive commands (sudo, rm -rf, formatting).
    case full
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ask: L("Always ask")
        case .safe: L("Safe by default")
        case .full: L("Full access")
        }
    }
    var detail: String {
        switch self {
        case .ask: L("Every action on your Mac waits for your approval.")
        case .safe: L("Reads, opens, searches and runs ordinary commands; asks before deleting, sending, buying, installing or changing settings.")
        case .full: L("Does everything without asking, except obviously destructive commands (sudo, rm -rf, formatting). A misunderstanding can have consequences.")
        }
    }

    /// Allowed without a card at this level (`ask` allows nothing extra).
    func allows(tool: String, input: [String: Any]) -> Bool {
        switch self {
        case .ask: return false
        case .full: return !Self.catastrophic(tool: tool, input: input)
        case .safe:
            if let command = input["command"] as? String { return !ApprovalRules.risky(command) && !Self.sends(command) }
            // Browser: navigation, reading and clicks; typing into forms and scripts still ask.
            let name = tool.split(separator: "_").last.map(String.init) ?? tool
            let action = input["action"] as? String ?? ""
            return !["form_input", "javascript_tool", "file_upload", "upload_image", "fill", "type", "evaluate", "select"]
                .contains { tool.contains($0) || name.contains($0) || action.contains($0) }
        }
    }

    private static func catastrophic(tool: String, input: [String: Any]) -> Bool {
        guard let command = (input["command"] as? String)?.lowercased() else { return false }
        return ["sudo", "rm -rf /", "rm -rf ~", "mkfs", "dd if=", "diskutil erase", ":(){"].contains { command.contains($0) }
    }

    /// Commands that send or publish something (mail, messages, pushes).
    private static func sends(_ command: String) -> Bool {
        let lower = command.lowercased()
        return ["mail ", "sendmail", "osascript", "gh pr", "gh issue", "git push", "npm publish", "brew install", "pip install"]
            .contains { lower.contains($0) }
    }
}

/// Push-to-talk: listens while the shortcut is held, then gives the text.
@MainActor
final class VoiceInput: ObservableObject {
    static let shared = VoiceInput()
    @Published private(set) var listening = false
    @Published private(set) var transcript = ""
    @Published private(set) var problem: String?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start() {
        guard !listening else { return }
        transcript = ""
        problem = nil
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.problem = L("Allow Speech Recognition for Notch in System Settings › Privacy & Security.")
                    return
                }
                self.begin()
            }
        }
    }

    private func begin() {
        let code = AnswerLanguage.current == .auto ? (UserDefaults.standard.string(forKey: "userWritingLanguage") ?? "fr") : AnswerLanguage.current.rawValue
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: code)) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            problem = L("Speech recognition is not available right now.")
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch {
            problem = L("The microphone could not start. Allow it for Notch in System Settings › Privacy & Security.")
            return
        }
        listening = true
        task = recognizer.recognitionTask(with: request) { result, _ in
            guard let result else { return }
            Task { @MainActor in self.transcript = result.bestTranscription.formattedString }
        }
    }

    /// Stops listening; the text heard comes a moment later (the last words are still being recognized).
    func stop(_ completion: @escaping (String) -> Void) {
        guard listening else { return completion("") }
        listening = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            self.task?.finish()
            self.task = nil
            self.request = nil
            completion(self.transcript.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

/// Shown at the top of the chat while the shortcut is held.
struct ListeningBanner: View {
    @ObservedObject var voice = VoiceInput.shared

    var body: some View {
        if voice.listening || voice.problem != nil {
            HStack(spacing: 10) {
                Image(systemName: voice.problem == nil ? "waveform" : "exclamationmark.triangle.fill")
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: voice.listening && !Motion.reduced)
                    .foregroundStyle(voice.problem == nil ? Color.notchAccent : Color.notchWarning)
                    .font(.system(size: 16, weight: .semibold))
                Text(voice.problem ?? (voice.transcript.isEmpty ? L("Listening… release to send") : voice.transcript))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.ink.opacity(0.85)).lineLimit(2)
                Spacer()
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.notchAccent.opacity(0.10)))
            .padding(.horizontal, 12)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
