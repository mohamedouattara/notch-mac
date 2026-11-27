import AppKit

/// Liens des boutons d'activité. `notch://` est traité ici, le reste est ouvert par macOS (`sysmon://…`, `https://…`).
@MainActor
enum Actions {
    static func open(_ url: URL, store: ActivityStore) {
        guard url.scheme == "notch" else { NSWorkspace.shared.open(url); return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        switch url.host {
        case "focus": focusTerminal(term: value("term"), tty: value("tty"), cwd: value("cwd"))
        case "dismiss": store.remove(value("id"))
        case "open-app": activate(value("bundle"))
        case "chat": NotificationCenter.default.post(name: .notchOpenChat, object: nil)
        case "permission": ClaudeCodeAdapter.decide(session: value("session"), allow: value("decision") == "allow", store: store)
        default: break
        }
    }

    /// Ramène au premier plan le terminal d'une session (l'onglet exact pour Terminal et iTerm2).
    static func focusTerminal(term: String, tty: String, cwd: String) {
        let device = tty.isEmpty || tty == "??" ? "" : (tty.hasPrefix("/dev/") ? tty : "/dev/" + tty)
        switch term {
        case "Apple_Terminal", "":
            if device.isEmpty { activate("com.apple.Terminal"); return }
            runScript("""
            tell application "Terminal"
                activate
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(device)" then
                            set selected of t to true
                            set index of w to 1
                            return
                        end if
                    end repeat
                end repeat
            end tell
            """)
        case "iTerm.app":
            if device.isEmpty { activate("com.googlecode.iterm2"); return }
            runScript("""
            tell application "iTerm2"
                activate
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is "\(device)" then
                                select w
                                select t
                                return
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            """)
        case "vscode":
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode"), !cwd.isEmpty {
                NSWorkspace.shared.open([URL(fileURLWithPath: cwd)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
            } else { activate("com.microsoft.VSCode") }
        case "ghostty": activate("com.mitchellh.ghostty")
        case "WarpTerminal": activate("dev.warp.Warp-Stable")
        default: activate("com.apple.Terminal")
        }
    }

    static let quietWhenFocusedKey = "quietWhenTerminalFocused"
    /// Notch stays silent about a session whose terminal is the window you are already looking at (default: on).
    static var quietWhenFocused: Bool { UserDefaults.standard.object(forKey: quietWhenFocusedKey) as? Bool ?? true }

    /// True when the terminal of a session is the frontmost window: the request is already in front of the user.
    /// Checked once per event (no polling). Terminal and iTerm2 are matched down to the tab; other terminals by app only.
    /// An unknown terminal counts as not focused, so the alert is never lost.
    static func terminalIsFocused(_ terminal: TerminalSession, needsExactTab: Bool = false) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        return terminal.isFocused(enabled: quietWhenFocused, locked: LockScreen.shared.locked,
                                  foregroundBundle: front.bundleIdentifier, needsExactTab: needsExactTab,
                                  visibleWindow: { ownsFrontWindow(front.processIdentifier) }) { name in
            let script = name == "Apple_Terminal"
                ? "tell application \"Terminal\" to return tty of selected tab of front window"
                : "tell application \"iTerm2\" to return tty of current session of current window"
            var error: NSDictionary?
            let selected = NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue
            return error == nil ? selected : nil
        }
    }

    /// True when the frontmost on-screen window of the normal level belongs to `pid`.
    /// Minimized windows, hidden apps and other Spaces are not on screen. Owner and level need no Screen Recording permission.
    static func ownsFrontWindow(_ pid: pid_t) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let front = windows.first {
            ($0[kCGWindowLayer as String] as? Int) == 0 && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
        }
        return (front?[kCGWindowOwnerPID as String] as? pid_t) == pid
    }

    private static func activate(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    private static func runScript(_ source: String) {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { NSLog("Notch : AppleScript \(error)") }
    }
}

extension Notification.Name {
    /// Ouvrir la conversation (lien `notch://chat`, par exemple depuis l'activité « Débat terminé »).
    static let notchOpenChat = Notification.Name("NotchOpenChat")
}
