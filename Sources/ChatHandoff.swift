import Foundation

/// What an agent did with its tools while answering (web search, page read, command, file change), kept with the
/// answer so that the other agent receives it when the conversation moves on a usage limit.
struct ToolTrace: Codable, Equatable {
    var summary: String
    /// Result of the tool, shortened: enough to carry the facts without slowing the handoff down.
    var output: String? = nil

    static let maximumOutput = 1500
    static let maximumPerAnswer = 30

    static func clip(_ text: String, _ limit: Int = maximumOutput) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > limit ? String(t.prefix(limit)) + " […]" : t
    }

    /// Claude Code `tool_use` block.
    static func claude(name: String, input: [String: Any]) -> ToolTrace {
        func s(_ key: String) -> String { input[key] as? String ?? "" }
        switch name {
        case "WebSearch": return ToolTrace(summary: "Web search: " + s("query"))
        case "WebFetch": return ToolTrace(summary: "Read web page: " + s("url"))
        case "Bash": return ToolTrace(summary: "Command: " + clip(s("command"), 500))
        case "Edit", "Write", "MultiEdit": return ToolTrace(summary: "Changed file: " + s("file_path"))
        case "Read": return ToolTrace(summary: "Read file: " + s("file_path"))
        case "Glob", "Grep": return ToolTrace(summary: "Searched files: " + s("pattern"))
        case let browser where browser.hasPrefix("mcp__claude-in-chrome__"):
            let action = String(browser.dropFirst("mcp__claude-in-chrome__".count))
            let detail = [input["action"] as? String, input["url"] as? String, (input["text"] ?? input["value"]).map { "“\($0)”" }]
                .compactMap { $0 }.joined(separator: " ")
            return ToolTrace(summary: "Browser: " + action + (detail.isEmpty ? "" : " " + clip(detail, 300)))
        default: return ToolTrace(summary: "Tool: " + name)
        }
    }

    /// Text of a Claude Code `tool_result` (a string or text blocks).
    static func resultText(_ content: Any?) -> String? {
        if let text = content as? String { return text.isEmpty ? nil : clip(text) }
        guard let blocks = content as? [[String: Any]] else { return nil }
        let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
        return text.isEmpty ? nil : clip(text)
    }

    /// Codex `item.completed` event item; nil for messages and reasoning.
    static func codex(_ item: [String: Any]) -> ToolTrace? {
        switch item["type"] as? String {
        case "command_execution":
            let output = (item["aggregated_output"] as? String).flatMap { $0.isEmpty ? nil : clip($0) }
            return ToolTrace(summary: "Command: " + clip(item["command"] as? String ?? "", 500), output: output)
        case "web_search":
            return ToolTrace(summary: "Web search: " + (item["query"] as? String ?? ""))
        case "file_change":
            let paths = (item["changes"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
            return ToolTrace(summary: "Changed files: " + paths.joined(separator: ", "))
        case "mcp_tool_call":
            return ToolTrace(summary: "Tool: " + [item["server"], item["tool"]].compactMap { $0 as? String }.joined(separator: "."))
        default:
            return nil
        }
    }

    /// Block added to an answer in the handoff transcript.
    static func transcript(_ traces: [ToolTrace]) -> String {
        "[Tools used for this answer]\n" + traces.map { trace in
            "- " + trace.summary + (trace.output.map { "\n  Result: " + $0.replacingOccurrences(of: "\n", with: "\n  ") } ?? "")
        }.joined(separator: "\n")
    }
}
