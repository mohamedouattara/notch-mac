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

    struct Limit: Equatable, Codable {
        let window: String
        let fraction: Double?
        let resetsAt: Date?
        let reached: Bool
        /// When Notch read it (shown as "updated … ago").
        var observedAt: Date? = nil

        static func == (a: Self, b: Self) -> Bool {
            a.window == b.window && a.fraction == b.fraction && a.resetsAt == b.resetsAt && a.reached == b.reached
        }

        /// 5-hour or weekly window, as the subscriptions count them (there is no daily window).
        var isWeekly: Bool { window == "10080" || window.hasPrefix("seven_day") }
        var isShort: Bool { window == "300" || window == "five_hour" }
    }

    @Published private(set) var counts: [Model: TokenCounts] = [:]
    @Published private(set) var limits: [AIAgent: [String: Limit]] = [:]
    /// Codex subscription and credit balance, from its session logs.
    @Published private(set) var codexPlan: (plan: String?, credits: String?)?
    /// Claude: an unused limit reset is available on the account (Claude Code's own cache; nil when unknown).
    @Published private(set) var claudeUnusedReset: Bool?
    @Published private(set) var refreshing = false

    private static let storeKey = "usageLimits"
    private let diskReader = UsageDiskReader()
    private var readingDisk = false

    /// The last known windows survive a relaunch; Codex's are read again from its own session logs, which also count
    /// what you used outside Notch. Nothing is polled: this runs at launch and when the chat opens.
    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storeKey),
           let saved = try? JSONDecoder().decode([String: [String: Limit]].self, from: data) {
            for (key, value) in saved { if let agent = AIAgent(rawValue: key) { limits[agent] = value } }
        }
        // Codex readings saved before snapshots carried their own time were stamped with the read time: drop them once.
        if !UserDefaults.standard.bool(forKey: "usageCodexTimestamps") {
            UserDefaults.standard.set(true, forKey: "usageCodexTimestamps")
            limits[.codex] = nil
        }
        refreshFromDisk()
    }

    func refreshFromDisk() {
        startWatchingCodex()
        guard !readingDisk else { return }
        readingDisk = true
        Task(priority: .utility) {
            let (unusedReset, latest) = await diskReader.refresh()
            readingDisk = false
            if claudeUnusedReset != unusedReset { claudeUnusedReset = unusedReset }
            guard let latest else { return }
            for limit in latest.limits { updateLimit(limit, agent: .codex) }
            if (latest.plan != nil || latest.credits != nil),
               codexPlan?.plan != latest.plan || codexPlan?.credits != latest.credits {
                codexPlan = (latest.plan, latest.credits)
            }
        }
    }

    /// "Refresh": Codex is read again from its logs; Claude answers one tiny Haiku request, whose reply carries the
    /// current windows (a negligible share of the 5-hour window). At most once every 15 s.
    private var lastProbe: Date?
    private var probe: CLIRunner?
    func refreshNow() {
        refreshFromDisk()
        guard probe == nil, lastProbe.map({ Date().timeIntervalSince($0) > 15 }) ?? true,
              CLIRunner.executable("claude") != nil else { return }
        lastProbe = Date()
        refreshing = true
        let runner = CLIRunner()
        probe = runner
        runner.run(agent: .claudeCode, model: "haiku", instructions: "", input: "Reply with: ok",
                   onText: { _ in }, onFinish: { _ in DispatchQueue.main.async {
                       ModelUsage.shared.probe = nil
                       ModelUsage.shared.refreshing = false
                   } })
    }

    /// `unusedLimitResetStatusCache` of ~/.claude.json, written by Claude Code when it checks the account.
    nonisolated static func claudeUnusedResetFromCache() -> Bool? {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: url),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let cache = root["unusedLimitResetStatusCache"] as? [String: Any],
              let holds = cache["holdsUnusedReset"] as? Bool else { return nil }
        if let until = cache["validUntil"] as? Double, Date(timeIntervalSince1970: until / 1000) < Date() { return nil }
        return holds
    }

    /// Claude Code status line (`notch-statusline`): `rate_limits.five_hour` / `seven_day`, shares in percent.
    func updateFromStatusLine(_ json: [String: Any]) {
        guard let rates = json["rate_limits"] as? [String: Any] else { return }
        for (name, value) in rates where name == "five_hour" || name == "seven_day" {
            guard let w = value as? [String: Any], let used = w["used_percentage"] as? Double, (0...100).contains(used) else { continue }
            let reset = (w["resets_at"] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
            updateLimit(.init(window: name, fraction: used / 100, resetsAt: reset, reached: used >= 100), agent: .claudeCode)
        }
    }

    // MARK: Codex: live, from its session logs (any client), on file system events only

    private var codexStream: FSEventStreamRef?

    private func startWatchingCodex() {
        guard codexStream == nil else { return }
        let sessions = CodexUsageLog.sessionsDirectory.path
        guard FileManager.default.fileExists(atPath: sessions) else { return }
        var context = FSEventStreamContext()
        let callback: FSEventStreamCallback = { _, _, count, paths, _, _ in
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            guard let file = list.prefix(count).last(where: { $0.hasSuffix(".jsonl") }) else { return }
            DispatchQueue.global(qos: .utility).async {
                guard let log = CodexUsageLog.read(file: URL(fileURLWithPath: file)), !log.limits.isEmpty else { return }
                DispatchQueue.main.async { for limit in log.limits { ModelUsage.shared.updateLimit(limit, agent: .codex) } }
            }
        }
        // 3 s latency: a busy Codex session writes often; one read per burst is enough.
        guard let stream = FSEventStreamCreate(nil, callback, &context, [sessions] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 10,
                                               UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes))
        else { return }
        FSEventStreamSetDispatchQueue(stream, DispatchQueue.global(qos: .utility))
        FSEventStreamStart(stream)
        codexStream = stream
    }

    /// Windows of an agent, short window first. A window whose reset time has passed is shown at 0 %: it restarted,
    /// and the next request will say when it ends.
    func windows(_ agent: AIAgent) -> [Limit] {
        let now = Date()
        return (limits[agent] ?? [:]).values.map { l in
            guard let reset = l.resetsAt, reset <= now else { return l }
            return Limit(window: l.window, fraction: 0, resetsAt: nil, reached: false, observedAt: reset)
        }
            .sorted { ($0.isShort ? 0 : $0.isWeekly ? 2 : 1, $0.window) < ($1.isShort ? 0 : $1.isWeekly ? 2 : 1, $1.window) }
    }

    private func save() {
        let plain = Dictionary(uniqueKeysWithValues: limits.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(plain) { UserDefaults.standard.set(data, forKey: Self.storeKey) }
    }

    func add(_ delta: TokenCounts, agent: AIAgent, model: String) {
        guard !delta.isEmpty else { return }
        let key = Model(agent: agent, name: model)
        counts[key] = counts[key, default: TokenCounts()] + delta
    }

    func updateLimit(_ limit: Limit, agent: AIAgent) {
        var stamped = limit
        let now = Date()
        let observedAt = limit.observedAt ?? now
        stamped.observedAt = observedAt
        // Never replace a window with an older reading of it (a log file read out of order).
        if let old = limits[agent]?[limit.window], let seen = old.observedAt {
            if observedAt < seen { return }
            if old == limit, observedAt == seen || seen > now.addingTimeInterval(-60) { return }
        }
        // A partial event (no share) keeps the last known share of that window.
        if stamped.fraction == nil, let old = limits[agent]?[limit.window], old.resetsAt == limit.resetsAt || limit.resetsAt == nil {
            stamped = Limit(window: limit.window, fraction: old.fraction, resetsAt: limit.resetsAt ?? old.resetsAt,
                            reached: limit.reached, observedAt: stamped.observedAt)
        }
        limits[agent, default: [:]][limit.window] = stamped
        save()
    }
}

private actor UsageDiskReader {
    private var catalog = CodexUsageLog.Catalog()

    func refresh() -> (Bool?, CodexUsageLog?) {
        (ModelUsage.claudeUnusedResetFromCache(), catalog.latest(in: CodexUsageLog.sessionsDirectory))
    }
}

/// Codex exec publishes thread totals, including earlier turns on resume. Read the
/// existing rollout before resuming and read its most recent quota snapshot on exit.
struct CodexUsageLog {
    var totals: TokenCounts?
    var limits: [ModelUsage.Limit] = []
    /// Subscription and credit balance reported with the limits ("plus", credits "0").
    var plan: String?
    var credits: String?
    /// Time of the quota snapshot (the event's own timestamp, not the file's).
    var observedAt: Date?

    static var sessionsDirectory: URL {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        return home.appendingPathComponent("sessions")
    }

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
        for offset in [0, -1, 1] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            guard let year = parts.year, let month = parts.month, let day = parts.day else { continue }
            let folder = sessionsDirectory.appendingPathComponent(String(format: "%04d/%02d/%02d", year, month, day))
            let suffix = "-" + id.uuidString.lowercased() + ".jsonl"
            guard let file = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
                .first(where: { $0.lastPathComponent.hasSuffix(suffix) }) else { continue }
            return read(file: file)
        }
        return nil
    }

    /// Keep parsed tails for the same bounded set of recent files used to select a quota snapshot.
    struct Catalog {
        private struct Entry {
            let modified: Date
            let size: Int
            let log: CodexUsageLog
        }

        private var entries: [URL: Entry] = [:]

        mutating func latest(in sessions: URL, read: (URL) -> CodexUsageLog? = CodexUsageLog.read(file:)) -> CodexUsageLog? {
            // A resumed session keeps writing in the folder of the day it started: sort by modification date.
            let recent = Date().addingTimeInterval(-8 * 86_400)
            let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
            let properties = Set(keys)
            var files: [(url: URL, modified: Date, size: Int?)] = []
            if let enumerator = FileManager.default.enumerator(at: sessions, includingPropertiesForKeys: keys) {
                for case let url as URL in enumerator where url.pathExtension == "jsonl" {
                    guard let metadata = try? url.resourceValues(forKeys: properties),
                          let modified = metadata.contentModificationDate, modified > recent else { continue }
                    files.append((url, modified, metadata.fileSize))
                }
            }

            var refreshed: [URL: Entry] = [:]
            var latest: CodexUsageLog?
            for file in files.sorted(by: { $0.modified > $1.modified }).prefix(60) {
                let cached = entries[file.url]
                // A failed read can be transient. Leave it uncached so the next refresh can retry.
                let log: CodexUsageLog? = if let cached, cached.modified == file.modified, cached.size == file.size {
                    cached.log
                } else {
                    read(file.url)
                }
                guard let log else { continue }
                if let size = file.size { refreshed[file.url] = Entry(modified: file.modified, size: size, log: log) }
                // File dates only select candidates. Use the event's own time to pick the newest quota snapshot.
                if !log.limits.isEmpty, latest == nil || (log.observedAt ?? .distantPast) >= (latest?.observedAt ?? .distantPast) {
                    latest = log
                }
            }
            entries = refreshed
            return latest
        }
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
                if let stamp = root["timestamp"] as? String {
                    let iso = ISO8601DateFormatter()
                    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                    snapshot.observedAt = iso.date(from: stamp)
                }
                snapshot.plan = rates["plan_type"] as? String
                if let credits = rates["credits"] as? [String: Any] {
                    snapshot.credits = credits["unlimited"] as? Bool == true ? "∞" : credits["balance"] as? String
                }
                snapshot.limits = ["primary", "secondary"].compactMap { key in
                    guard let window = rates[key] as? [String: Any], let minutes = window["window_minutes"] as? Int,
                          let used = window["used_percent"] as? Double, (0...100).contains(used) else { return nil }
                    let reset = (window["resets_at"] as? Double).flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
                    return .init(window: String(minutes), fraction: used / 100, resetsAt: reset, reached: used == 100,
                                 observedAt: snapshot.observedAt)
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

    /// Every window Claude reports: `unifiedWindows` carries the 5-hour and weekly shares, the top level only the
    /// window that applies right now.
    static func limits(_ event: [String: Any]) -> [ModelUsage.Limit] {
        guard event["type"] as? String == "rate_limit_event",
              let data = event["rate_limit_info"] as? [String: Any] else { return [] }
        let windows = (data["unifiedWindows"] as? [String: Any] ?? [:]).compactMap { name, value -> ModelUsage.Limit? in
            guard let w = value as? [String: Any] else { return nil }
            let fraction = (w["utilization"] as? Double).flatMap { (0...1).contains($0) ? $0 : nil }
            let reset = (w["resetsAt"] as? Double).flatMap { $0.isFinite && $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
            return .init(window: name, fraction: fraction, resetsAt: reset, reached: w["status"] as? String == "rejected")
        }
        if !windows.isEmpty { return windows }
        return limit(event).map { [$0] } ?? []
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
