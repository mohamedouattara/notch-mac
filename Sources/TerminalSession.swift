import Foundation

struct TerminalSession {
    var term: String
    var tty: String

    init(term: String, tty: String) {
        self.term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let device = tty.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tty = device == "??" ? "" : device
    }

    init(headers: [String: String]) {
        self.init(term: headers["x-term"] ?? "", tty: headers["x-tty"] ?? "")
    }

    func fillingMissingValues(from previous: Self?) -> Self {
        guard let previous, term.isEmpty || previous.term.isEmpty || term == previous.term else { return self }
        return Self(term: term.isEmpty ? previous.term : term, tty: tty.isEmpty ? previous.tty : tty)
    }

    /// Exact-tab matching is required to silence a request that is holding up an agent.
    func isFocused(enabled: Bool, locked: Bool, foregroundBundle: String?, needsExactTab: Bool,
                   visibleWindow: () -> Bool, selectedTTY: (String) -> String?) -> Bool {
        guard enabled, !locked else { return false }
        let device = tty.isEmpty || tty.hasPrefix("/dev/") ? tty : "/dev/" + tty
        let terminal = term.isEmpty && !device.isEmpty ? "Apple_Terminal" : term
        let bundles = ["Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2",
                       "vscode": "com.microsoft.VSCode", "ghostty": "com.mitchellh.ghostty",
                       "WarpTerminal": "dev.warp.Warp-Stable"]
        guard let bundle = bundles[terminal], foregroundBundle == bundle, visibleWindow() else { return false }
        if terminal == "Apple_Terminal" || terminal == "iTerm.app" {
            guard !device.isEmpty else { return !needsExactTab }
            return selectedTTY(terminal) == device
        }
        return !needsExactTab
    }
}
