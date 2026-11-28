import Foundation

/// Versions behind Claude Code's model aliases ("opus" → claude-opus-5-5 → "Opus 5.5"), learned from the model id
/// each answer reports, so the picker and the labels show the real version and follow Claude Code's updates.
enum ClaudeModels {
    private static let key = "claudeModelIDs"
    /// Used before an alias has been seen once in this Mac's answers.
    private static let known = ["opus": "claude-opus-5-5", "sonnet": "claude-sonnet-5-5", "haiku": "claude-haiku-5-5"]

    /// A `message_start` stream event reports the model id: remembered for the alias that was asked for.
    static func observe(_ event: [String: Any], alias: String) {
        guard let e = event["event"] as? [String: Any], e["type"] as? String == "message_start",
              let id = (e["message"] as? [String: Any])?["model"] as? String, id.hasPrefix("claude-") else { return }
        let name = alias.isEmpty ? "default" : alias
        var ids = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        guard ids[name] != id else { return }
        ids[name] = id
        UserDefaults.standard.set(ids, forKey: key)
    }

    static func id(_ alias: String) -> String? {
        let name = alias.isEmpty ? "default" : alias
        return (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[name] ?? known[name]
    }

    /// "claude-opus-5-5" → "Opus 5.5"; "claude-sonnet-4-6-20260101" → "Sonnet 4.6".
    static func title(of id: String) -> String? {
        let parts = id.replacingOccurrences(of: "claude-", with: "").split(separator: "-").map(String.init)
        guard let family = parts.first else { return nil }
        let numbers = parts.dropFirst().prefix { $0.count <= 2 && Int($0) != nil }
        return family.capitalized + (numbers.isEmpty ? "" : " " + numbers.joined(separator: "."))
    }

    /// Title of an alias with its version: "Opus 5.5" (nil when unknown).
    static func title(_ alias: String) -> String? { id(alias).flatMap(title(of:)) }
}
