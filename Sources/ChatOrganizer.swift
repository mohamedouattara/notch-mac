import Foundation

/// Short titles and project groups for the history, written by a quick model (Claude Haiku, or Codex when Claude is
/// out of usage). Projects exist only in Notch's interface: no folder is created or moved on disk.
enum ChatOrganizer {
    /// What a model sees of a conversation: its first question and the start of the first answer.
    static func digest(_ c: SavedConversation) -> String {
        let question = c.messages.first { $0.role == .user }?.text ?? c.title
        let answer = c.messages.first { $0.role == .assistant }?.text ?? ""
        return "Q: " + String(question.prefix(240)).replacingOccurrences(of: "\n", with: " ")
            + (answer.isEmpty ? "" : "\nA: " + String(answer.prefix(160)).replacingOccurrences(of: "\n", with: " "))
    }

    static func titlePrompt(_ items: [SavedConversation]) -> String {
        """
        Give each conversation below a short title that summarizes its subject, like the titles in the ChatGPT or Claude \
        sidebar: 2 to 6 words, in the language of the conversation, no quotes, no final period, not the start of the \
        question copied. Answer with JSON only: {"<id>": "<title>", ...}

        """ + items.map { "id: \($0.id.uuidString)\n" + digest($0) }.joined(separator: "\n\n")
    }

    static func organizePrompt(_ items: [SavedConversation], existing: [String]) -> String {
        """
        Group these conversations into projects, as a user would in ChatGPT or Claude projects. Only group \
        conversations that clearly belong to the same project, goal or subject; a project needs at least 2 \
        conversations. Leave the others out. Reuse an existing project name when it fits: \(existing.isEmpty ? "(none yet)" : existing.joined(separator: ", ")). \
        Project names: 1 to 4 words, in the language of the conversations. \
        Answer with JSON only: {"projects": [{"name": "<name>", "ids": ["<id>", ...]}]}

        """ + items.map { "id: \($0.id.uuidString)\ntitle: \($0.title)\n" + digest($0) }.joined(separator: "\n\n")
    }

    /// Generate the title and, when enabled, choose a project from the same conversation digest.
    static func titlePrompt(_ c: SavedConversation, projects: [String: [String]]) -> String {
        let base = "Summarize the conversation subject in a short title of 2 to 6 words in its language. Use no quotes or final period."
        let format = projects.isEmpty ? "Answer with JSON only: {\"title\": \"<title>\"}."
            : "Choose an existing project only if the conversation clearly belongs there. Answer with JSON only: "
                + "{\"title\": \"<title>\", \"project\": \"<exact project name>\" or null}."
        let examples = projects.isEmpty ? "" : "\n\nExisting projects:\n"
            + projects.map { "- \($0.key): " + $0.value.prefix(6).joined(separator: " · ") }.sorted().joined(separator: "\n")
        return base + "\n" + format + examples + "\n\nConversation:\n" + digest(c)
    }

    /// First JSON object of a model answer (models sometimes wrap it in a code fence).
    static func json(_ text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8))) as? [String: Any]
    }

    static func cleanTitle(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"«»“”.")))
        return t.isEmpty || t.count > 70 ? nil : t
    }
}
