import Combine
import Foundation

@main
struct RuntimeChecks {
    @MainActor
    static func main() async throws {
        try checkUsageCache(in: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
        checkQuotaRouting()
        checkTerminalFocus()
        checkBrightnessKeys()
        try await checkActivityUpdates()
        print("Runtime checks passed, without calling any model.")
    }

    static func checkUsageCache(in folder: URL) throws {
        let resumed = folder.appendingPathComponent("resumed.jsonl")
        let recent = folder.appendingPathComponent("recent.jsonl")
        func event(_ minute: Int, _ share: Int) -> Data {
            Data("""
            {"timestamp":"2026-11-27T12:\(minute):00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"window_minutes":300,"used_percent":\(share)}}}}

            """.utf8)
        }
        try event(40, 42).write(to: resumed)
        try event(30, 20).write(to: recent)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: resumed.path)
        var catalog = CodexUsageLog.Catalog()
        var reads = 0
        func latestShare() -> Double? {
            catalog.latest(in: folder) { file in
                reads += 1
                return CodexUsageLog.read(file: file)
            }?.limits.first?.fraction
        }
        precondition(latestShare() == 0.42 && reads == 2, "select by event time")
        precondition(latestShare() == 0.42 && reads == 2, "reuse both unchanged tails")
        let handle = try FileHandle(forWritingTo: recent)
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: event(50, 65))
        try handle.close()
        precondition(latestShare() == 0.65 && reads == 3, "read only the changed log")
        try FileManager.default.removeItem(at: recent)
        precondition(latestShare() == 0.42 && reads == 3, "ignore removed logs")
    }

    static func checkQuotaRouting() {
        let now = Date(timeIntervalSince1970: 1000)
        let shortReset = now.addingTimeInterval(40)
        let weeklyReset = now.addingTimeInterval(120)
        let limits = [
            ModelUsage.Limit(window: "300", fraction: 1, resetsAt: shortReset, reached: true),
            ModelUsage.Limit(window: "10080", fraction: 0.96, resetsAt: weeklyReset, reached: false),
        ]
        let before = UsagePressure.live(windows: limits, now: now)
        precondition(before.reached && before.nearLimit && before.resetsAt == weeklyReset)
        precondition(before.nextRetry(previous: now.addingTimeInterval(1800), now: now) == weeklyReset,
                     "a known reset replaces an estimated wait")
        precondition(!UsagePressure.available(before, blockedUntil: nil, now: now, needsHeadroom: false))
        let intermediate = UsagePressure.live(windows: limits, now: shortReset)
        precondition(!intermediate.reached && intermediate.nearLimit)
        precondition(!UsagePressure.available(intermediate, blockedUntil: nil, now: shortReset, needsHeadroom: true))
        let after = UsagePressure.live(windows: limits, now: weeklyReset)
        precondition(after.nextRetry(previous: nil, now: weeklyReset) == weeklyReset.addingTimeInterval(1800))
        precondition(UsagePressure.available(after, blockedUntil: weeklyReset, now: weeklyReset, needsHeadroom: true))
        precondition(!UsagePressure.available(after, blockedUntil: weeklyReset, now: now, needsHeadroom: true))
    }

    static func checkTerminalFocus() {
        let initial = TerminalSession(term: "Apple_Terminal", tty: "ttys001")
        let partial = TerminalSession(term: "Apple_Terminal", tty: "??").fillingMissingValues(from: initial)
        func quiet(_ terminal: TerminalSession, locked: Bool = false, visible: Bool = true,
                   current: String? = "/dev/ttys001", bundle: String = "com.apple.Terminal", exact: Bool = true) -> Bool {
            terminal.isFocused(enabled: true, locked: locked, foregroundBundle: bundle, needsExactTab: exact,
                               visibleWindow: { visible }, selectedTTY: { _ in current })
        }
        precondition(quiet(partial), "same terminal tab, even with partial headers")
        precondition(!quiet(initial, current: "/dev/ttys002"), "other terminal tab")
        precondition(!quiet(initial, visible: false), "minimized terminal")
        precondition(!quiet(initial, locked: true), "locked screen")
        precondition(!quiet(initial, current: nil), "automation unavailable")
        precondition(!quiet(TerminalSession(term: "Apple_Terminal", tty: "")), "unknown terminal tab")
        let editor = TerminalSession(term: "vscode", tty: "")
        precondition(!quiet(editor, bundle: "com.microsoft.VSCode"), "unknown editor tab for an approval")
        precondition(quiet(editor, bundle: "com.microsoft.VSCode", exact: false), "routine editor activity")
    }

    static func checkBrightnessKeys() {
        let brightnessUp = (2 << 16) | (10 << 8)
        let brightnessDownRepeat = (3 << 16) | (10 << 8) | 1
        let brightnessUpReleased = (2 << 16) | (11 << 8)
        let volumeUp = 10 << 8
        precondition(BrightnessHUD.isBrightnessKeyDown(subtype: 8, data: brightnessUp))
        precondition(BrightnessHUD.isBrightnessKeyDown(subtype: 8, data: brightnessDownRepeat))
        precondition(!BrightnessHUD.isBrightnessKeyDown(subtype: 8, data: brightnessUpReleased))
        precondition(!BrightnessHUD.isBrightnessKeyDown(subtype: 8, data: volumeUp))
        precondition(!BrightnessHUD.isBrightnessKeyDown(subtype: 0, data: brightnessUp))
    }

    @MainActor
    static func checkActivityUpdates() async throws {
        UserDefaults.standard.register(defaults: ["notificationDuration": 0.25, "keepActionRequests": true])
        let store = ActivityStore()
        var updates = 0
        let observer = store.objectWillChange.sink { updates += 1 }
        defer { observer.cancel() }
        store.upsert(id: "regular", ActivityInput(title: "Working"))
        precondition(updates == 1, "publish activity and visibility together")
        store.refreshVisibility()
        precondition(updates == 1, "no publication when nothing changed")
        store.upsert(id: "request", ActivityInput(title: "Approval", status: .waiting, kind: "agent.permission", ttl: 1.5))
        precondition(store.visible.map(\.id) == ["request", "regular"])
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(4))
        while !store.visible.isEmpty && clock.now < deadline {
            precondition(store.visible.contains(where: { $0.id == "request" }), "waiting requests do not fade")
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(store.visible.isEmpty && store.activities.map(\.id) == ["regular"], "quiet activity and request expiration")
    }
}
