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
