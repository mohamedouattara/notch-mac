import Foundation

/// "Always allow" rules: a command approved once can be allowed for good by its beginning ("git status",
/// "npm test"), or a tool by its name. They apply in the chat and to Claude Code in your terminals; listed and
/// removable in the settings. Never for commands that delete, write to the system or use sudo.
@MainActor
final class ApprovalRules: ObservableObject {
    static let shared = ApprovalRules()
    private static let key = "approvalRules"
    @Published private(set) var rules: [String] = UserDefaults.standard.stringArray(forKey: key) ?? []

    /// "Bash: git status", "mcp__claude-in-chrome__computer: left_click".
    nonisolated static func rule(tool: String, input: [String: Any]) -> String? {
        if let command = input["command"] as? String {
            let words = command.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").prefix(2).map(String.init)
            guard let first = words.first, !risky(command) else { return nil }
            // One word is enough for short commands ("ls"); two otherwise ("git status", "npm test").
            let prefix = words.count > 1 && !words[1].hasPrefix("-") && !words[1].contains("/") ? words.joined(separator: " ") : first
            return "Bash: " + prefix
        }
        if let action = input["action"] as? String { return tool + ": " + action }
        return tool
    }

    /// Commands never allowed for good: deletion, privileges, system changes, piping into a shell.
    nonisolated static func risky(_ command: String) -> Bool {
        let lower = command.lowercased()
        return ["rm ", "sudo", "mkfs", "dd ", "chmod", "chown", "> /", "| sh", "| bash", "curl ", "wget ", "kill", "shutdown",
                "reboot", "launchctl", "defaults write", "git push", "git reset --hard"].contains { lower.contains($0) }
    }

    func matches(tool: String, input: [String: Any]) -> Bool {
        guard let rule = Self.rule(tool: tool, input: input) else { return false }
        let rules = UserDefaults.standard.stringArray(forKey: Self.key) ?? []   // fresh: changed elsewhere too
        if rules.contains(rule) { return true }
        // A command rule covers the same command with more arguments ("git status -s").
        if rule.hasPrefix("Bash: "), let command = input["command"] as? String, !Self.risky(command) {
            let text = command.trimmingCharacters(in: .whitespacesAndNewlines)
            return rules.contains { $0.hasPrefix("Bash: ") && (text == String($0.dropFirst(6)) || text.hasPrefix(String($0.dropFirst(6)) + " ")) }
        }
        return false
    }

    func add(_ rule: String) {
        guard !rules.contains(rule) else { return }
        rules.append(rule)
        UserDefaults.standard.set(rules, forKey: Self.key)
    }

    func remove(_ rule: String) {
        rules.removeAll { $0 == rule }
        UserDefaults.standard.set(rules, forKey: Self.key)
    }
}
