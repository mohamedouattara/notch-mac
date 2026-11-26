import Foundation
import Combine

struct TokenCounts {
    var input = 0
    var cached = 0
    var output = 0

    static func + (lhs: Self, rhs: Self) -> Self {
        .init(input: lhs.input + rhs.input, cached: lhs.cached + rhs.cached, output: lhs.output + rhs.output)
    }

    func increase(from old: Self) -> Self {
        .init(input: max(0, input - old.input), cached: max(0, cached - old.cached),
              output: max(0, output - old.output))
    }

    var isEmpty: Bool { input == 0 && cached == 0 && output == 0 }

    static func tokens(_ json: [String: Any], _ key: String) -> Int {
        // Bound untrusted numeric fields before adding them to aggregates.
        min(max(0, json[key] as? Int ?? 0), 1_000_000_000_000)
    }
}

@MainActor
final class ModelUsage: ObservableObject {
    static let shared = ModelUsage()

    struct Model: Hashable, Identifiable {
        let agent: AIAgent
        let name: String
        var id: Self { self }
    }

    struct Limit: Equatable {
        let window: String
        let fraction: Double?
        let resetsAt: Date?
        let reached: Bool
    }

    @Published private(set) var counts: [Model: TokenCounts] = [:]
    @Published private(set) var limits: [AIAgent: [String: Limit]] = [:]

    func add(_ delta: TokenCounts, agent: AIAgent, model: String) {
        guard !delta.isEmpty else { return }
        let key = Model(agent: agent, name: model)
        counts[key] = counts[key, default: TokenCounts()] + delta
    }

    func updateLimit(_ limit: Limit, agent: AIAgent) {
        guard limits[agent]?[limit.window] != limit else { return }
        limits[agent, default: [:]][limit.window] = limit
    }
}

/// Codex exec publishes thread totals, including earlier turns on resume. Read the
/// existing rollout before resuming and read its most recent quota snapshot on exit.
struct CodexUsageLog {
    var totals: TokenCounts?
    var limits: [ModelUsage.Limit] = []

    static func counts(_ usage: [String: Any]) -> TokenCounts {
        .init(input: TokenCounts.tokens(usage, "input_tokens"),
              cached: TokenCounts.tokens(usage, "cached_input_tokens"),
              output: TokenCounts.tokens(usage, "output_tokens"))
    }

    static func read(thread: String) -> Self? {
        guard let id = UUID(uuidString: thread) else { return nil }
        let hex = id.uuidString.replacingOccurrences(of: "-", with: "")
        guard hex.dropFirst(12).first == "7", let millis = UInt64(hex.prefix(12), radix: 16) else { return nil }
        let date = Date(timeIntervalSince1970: Double(millis) / 1000)
        let calendar = Calendar(identifier: .gregorian)
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        for offset in [0, -1, 1] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            guard let year = parts.year, let month = parts.month, let day = parts.day else { continue }
            let folder = home.appendingPathComponent(String(format: "sessions/%04d/%02d/%02d", year, month, day))
            let suffix = "-" + id.uuidString.lowercased() + ".jsonl"
            guard let file = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                .first(where: { $0.lastPathComponent.hasSuffix(suffix) }) else { continue }
            return read(file: file)
        }
        return nil
    }

    static func read(file: URL) -> Self? {
        guard let handle = try? FileHandle(forReadingFrom: file), let end = try? handle.seekToEnd() else { return nil }
        defer { try? handle.close() }
        let length = Int(min(end, 512 * 1024))
        guard (try? handle.seek(toOffset: end - UInt64(length))) != nil,
              let tail = try? handle.read(upToCount: length) else { return nil }
        var snapshot = Self()
        let lines = tail.split(separator: 0x0A)[...].reversed()
        let marker = Data(#""type":"token_count""#.utf8)
        for line in lines where line.range(of: marker) != nil {
            guard let root = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let payload = root["payload"] as? [String: Any] else { continue }
            if snapshot.totals == nil, let info = payload["info"] as? [String: Any],
               let usage = info["total_token_usage"] as? [String: Any] {
                snapshot.totals = counts(usage)
            }
            if snapshot.limits.isEmpty, let rates = payload["rate_limits"] as? [String: Any] {
                snapshot.limits = ["primary", "secondary"].compactMap { key in
                    guard let window = rates[key] as? [String: Any], let minutes = window["window_minutes"] as? Int,
                          let used = window["used_percent"] as? Double, (0...100).contains(used) else { return nil }
                    let reset = (window["resets_at"] as? Double).flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
                    return .init(window: String(minutes), fraction: used / 100, resetsAt: reset, reached: used == 100)
                }
            }
            if snapshot.totals != nil, !snapshot.limits.isEmpty { break }
        }
        // An empty or unrecognized excerpt cannot establish a resume baseline.
        return snapshot.totals != nil || !snapshot.limits.isEmpty ? snapshot : nil
    }
}

/// Streaming Claude usage is cumulative within one API message. A tool step can repeat
/// that message in multiple events, so only its increases are reported.
struct ClaudeUsageStream {
    private var current: String?
    private var messages: [String: (model: String, counts: TokenCounts)] = [:]

    mutating func consume(_ event: [String: Any]) -> (String, TokenCounts)? {
        switch event["type"] as? String {
        case "stream_event":
            guard let entry = event["event"] as? [String: Any] else { return nil }
            switch entry["type"] as? String {
            case "message_start":
                current = nil
                guard let message = entry["message"] as? [String: Any] else { return nil }
                current = message["id"] as? String
                return update(message)
            case "message_delta":
                guard let current, let usage = entry["usage"] as? [String: Any],
                      let step = messages[current] else { return nil }
                return update(id: current, model: step.model, usage: usage)
            default: return nil
            }
        case "assistant":
            guard let message = event["message"] as? [String: Any] else { return nil }
            return update(message)
        case "result":
            current = nil
            messages.removeAll(keepingCapacity: true)
            return nil
        default: return nil
        }
    }

    private mutating func update(_ message: [String: Any]) -> (String, TokenCounts)? {
        guard let id = message["id"] as? String, let model = message["model"] as? String,
              model.hasPrefix("claude-") else { return nil }
        return update(id: id, model: model, usage: message["usage"] as? [String: Any] ?? [:])
    }

    private mutating func update(id: String, model: String, usage: [String: Any]) -> (String, TokenCounts)? {
        let before = messages[id]?.counts ?? TokenCounts()
        let read = TokenCounts.tokens(usage, "cache_read_input_tokens")
        let write = TokenCounts.tokens(usage, "cache_creation_input_tokens")
        let input = TokenCounts.tokens(usage, "input_tokens") + read + write
        let after = TokenCounts(input: max(before.input, input), cached: max(before.cached, read),
                                output: max(before.output, TokenCounts.tokens(usage, "output_tokens")))
        messages[id] = (model, after)
        let delta = after.increase(from: before)
        return delta.isEmpty ? nil : (model, delta)
    }

    static func limit(_ event: [String: Any]) -> ModelUsage.Limit? {
        guard event["type"] as? String == "rate_limit_event",
              let data = event["rate_limit_info"] as? [String: Any] else { return nil }
        let utilization = data["utilization"] as? Double
        let fraction = utilization.flatMap { (0...1).contains($0) ? $0 : nil }
        let reset = (data["resetsAt"] as? Double).flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
        let reached = data["status"] as? String == "rejected"
        guard fraction != nil || reset != nil || reached else { return nil }
        return .init(window: data["rateLimitType"] as? String ?? "", fraction: fraction, resetsAt: reset, reached: reached)
    }
}
