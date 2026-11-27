import AppKit

/// An on-demand diagnostic. It reads only local hook declarations and events already received by the bus.
@MainActor
enum IntegrationGuide {
    static func show(store: ActivityStore) {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let claudeHooks = hooks(in: home.appendingPathComponent(".claude/settings.json"))
        let hasClaudeHook = hasCommand(in: claudeHooks, event: "Stop", containing: "/hooks/claude-code")
        let hasClaudeApproval = hasCommand(in: claudeHooks, event: "PermissionRequest", containing: "/hooks/claude-code/permission")
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".codex")
        let codexConfig = try? String(contentsOf: codexHome.appendingPathComponent("config.toml"), encoding: .utf8)
        let hasCodexRelay = codexConfig?.range(of: #"(?m)^\s*notify\s*=\s*\[[^\]]*codex-relay"#, options: .regularExpression) != nil
        let helperDirectory = ActivityBus.directory.appendingPathComponent("bin")
        let relay = helperDirectory.appendingPathComponent("codex-relay")
        let observer = helperDirectory.appendingPathComponent("codex-attention")
        let hasCodexApproval = hasCommand(in: hooks(in: codexHome.appendingPathComponent("hooks.json")),
                                          event: "PermissionRequest", containing: "codex-attention")
            && files.isExecutableFile(atPath: observer.path)
        let sysmonInstalled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mohamedouattara.SysMon") != nil
        let dateFormatter = RelativeDateTimeFormatter()
        dateFormatter.locale = Locale(identifier: AppLanguage.resolved.rawValue)

        let now = Date()
        func state(_ source: String, status: String) -> String {
            guard let event = store.latestIntegrationEvent[source] else { return status }
            let last = String(format: L("Last received %@ · %@"), event.name,
                              dateFormatter.localizedString(for: event.date, relativeTo: now))
            return status + " · " + last
        }

        let claude = state("claude-code", status: hasClaudeHook ? L("Stop hook found") : L("Check the Stop hook in Claude Code settings"))
        let claudeApprovalStatus = if ClaudeCodeAdapter.window <= 0 { L("Check the permission window in Notch’s Intelligence menu") }
            else if hasClaudeApproval { L("Permission hook found") }
            else { L("Check PermissionRequest in Claude Code settings") }
        let claudeApproval = state("claude-permission", status: claudeApprovalStatus)
        let codex = state("codex", status: hasCodexRelay && files.isExecutableFile(atPath: relay.path)
                          ? L("Turn completion relay found") : L("Check notify in Codex config.toml and the Notch relay"))
        let codexApproval = state("codex-permission", status: hasCodexApproval
                                  ? L("Permission hook found. Check /hooks in Codex if requests are missing.")
                                  : L("Check PermissionRequest in Codex hooks.json and the Notch observer"))
        let sysmon = state("sysmon", status: sysmonInstalled ? L("App installed") : L("App not found"))
        let alert = NSAlert()
        alert.messageText = L("Check integrations…")
        alert.informativeText = """
        Claude Code — \(claude)
        \(L("Approvals")) — \(claudeApproval)

        Codex — \(codex)
        \(L("Approvals")) — \(codexApproval)

        SysMon — \(sysmon)

        \(L("Activity timestamps refer to the current Notch session."))
        """
        alert.addButton(withTitle: L("Done"))
        alert.addButton(withTitle: L("Open setup guide"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn,
           let guide = URL(string: "https://github.com/mohamedouattara/notch-mac#4-how-do-i-follow-claude-code-and-codex") {
            NSWorkspace.shared.open(guide)
        }
    }

    private static func hooks(in file: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: file),
              let config = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return config["hooks"] as? [String: Any] ?? [:]
    }

    private static func hasCommand(in hooks: [String: Any], event: String, containing marker: String) -> Bool {
        let groups = hooks[event] as? [[String: Any]] ?? []
        return groups.contains { group in
            let entries = group["hooks"] as? [[String: Any]] ?? []
            return entries.contains { ($0["command"] as? String)?.contains(marker) == true }
        }
    }
}
