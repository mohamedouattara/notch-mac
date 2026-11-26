import AppKit

/// An on-demand diagnostic. It reads only local hook declarations and events already received by the bus.
@MainActor
enum IntegrationGuide {
    static func show(store: ActivityStore) {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let claudeConfig = try? Data(contentsOf: home.appendingPathComponent(".claude/settings.json"))
        let claudeHooks = claudeConfig.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["hooks"]
        let hasClaudeHook = claudeHooks.flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            .flatMap { String(data: $0, encoding: .utf8) }?.replacingOccurrences(of: "\\/", with: "/")
            .contains("/hooks/claude-code") == true
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".codex")
        let codexConfig = try? String(contentsOf: codexHome.appendingPathComponent("config.toml"), encoding: .utf8)
        let hasCodexRelay = codexConfig?.range(of: #"(?m)^\s*notify\s*=\s*\[[^\]]*codex-relay"#, options: .regularExpression) != nil
        let relay = home.appendingPathComponent("Library/Application Support/Notch/bin/codex-relay")
        let sysmonInstalled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mohamedouattara.SysMon") != nil
        let dateFormatter = RelativeDateTimeFormatter()
        dateFormatter.locale = Locale(identifier: AppLanguage.resolved.rawValue)

        func state(_ source: String, fallback: String) -> String {
            guard let date = store.latestIntegrationEvent[source] else { return fallback }
            return String(format: L("Last activity %@"), dateFormatter.localizedString(for: date, relativeTo: Date()))
        }

        let claude = state("claude-code", fallback: hasClaudeHook ? L("Hook found · waiting for activity") : L("Notch hook not found in user settings"))
        let codex = state("codex", fallback: hasCodexRelay && files.isExecutableFile(atPath: relay.path)
                          ? L("Relay found · waiting for activity") : L("Notch relay not configured or missing"))
        let sysmon = state("sysmon", fallback: sysmonInstalled ? L("App installed · waiting for activity") : L("App not found"))
        let alert = NSAlert()
        alert.messageText = L("Check integrations…")
        alert.informativeText = "Claude Code — \(claude)\nCodex — \(codex)\nSysMon — \(sysmon)\n\n" + L("Activity timestamps refer to the current Notch session.")
        alert.addButton(withTitle: L("Done"))
        alert.addButton(withTitle: L("Open setup guide"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn,
           let guide = URL(string: "https://github.com/mohamedouattara/notch-mac#4-how-do-i-follow-claude-code-and-codex") {
            NSWorkspace.shared.open(guide)
        }
    }
}
