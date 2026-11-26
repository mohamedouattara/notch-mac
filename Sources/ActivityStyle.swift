import SwiftUI
import AppKit

/// Vocabulaire visuel : une icône (SF Symbol) et une couleur système par type d'évènement,
/// pour savoir d'un coup d'œil ce qui se passe. Priorité : icône / couleur imposées par le producteur,
/// puis le type (`kind`), puis la source et l'état.
@MainActor
struct ActivityStyle {
    let symbol: String
    let color: Color
    /// Icône native de l'application concernée (Claude, ChatGPT…), affichée avec un badge d'état.
    let appIcon: NSImage?

    /// Application associée par défaut à une source.
    static let sourceApps: [String: String] = [
        "claude-code": "com.anthropic.claudefordesktop",
        "claude": "com.anthropic.claudefordesktop",
        "codex": "com.openai.codex",
        "chatgpt": "com.openai.codex",
    ]

    /// Types d'évènements connus. Un producteur peut aussi imposer `icon` et `color` dans son JSON.
    static let kinds: [String: (symbol: String, color: NSColor, label: String)] = [
        // Agents de code (Claude Code, Codex…)
        "agent.working":    ("sparkles", .systemPurple, L("Agent working")),
        "agent.permission": ("hand.raised.fill", .systemOrange, L("Permission requested")),
        "agent.question":   ("questionmark.bubble.fill", .systemYellow, L("Waiting for your answer")),
        "agent.done":       ("checkmark.circle.fill", .systemGreen, L("Answer ready")),
        "agent.error":      ("exclamationmark.triangle.fill", .systemRed, L("Error")),
        // Énergie (SysMon)
        "power.battery":    ("battery.75percent", .systemBlue, L("On battery")),
        "power.plugged":    ("powerplug.fill", .systemGreen, L("Plugged in")),
        "power.below":      ("gauge.with.needle.fill", .systemYellow, L("Battery life below estimate")),
        "power.usb":        ("cable.connector", .systemPink, L("Device powered on battery")),
        "power.awake":      ("moon.zzz.fill", .systemIndigo, L("An agent keeps the Mac awake")),
        // Génériques (scripts)
        "build.running":    ("hammer.fill", .systemTeal, L("Build, processing")),
        "build.failed":     ("xmark.octagon.fill", .systemRed, L("Failed")),
        "build.succeeded":  ("checkmark.seal.fill", .systemGreen, L("Succeeded")),
        // Notifications of your apps, mirrored from Notification Center
        "app.notification": ("bell.fill", .systemRed, L("Notification")),
    ]

    /// Couleurs nommées acceptées dans le JSON (`"color": "teal"`).
    static let namedColors: [String: NSColor] = [
        "red": .systemRed, "orange": .systemOrange, "yellow": .systemYellow, "green": .systemGreen,
        "mint": .systemMint, "teal": .systemTeal, "cyan": .systemCyan, "blue": .systemBlue,
        "indigo": .systemIndigo, "purple": .systemPurple, "pink": .systemPink, "brown": .systemBrown, "gray": .systemGray,
    ]

    static func of(_ a: Activity) -> ActivityStyle {
        let kind = a.kind.flatMap { kinds[$0] }
        let symbol = a.icon ?? kind?.symbol ?? a.fallbackSymbol
        let color = a.color.flatMap { namedColors[$0.lowercased()] }.map { Color(nsColor: $0) }
            ?? kind.map { Color(nsColor: $0.color) }
            ?? a.status.color
        let bundle = a.app ?? sourceApps[a.source]
        return ActivityStyle(symbol: symbol, color: color, appIcon: bundle.flatMap(AppIcons.icon))
    }
}

/// Icônes d'applications lues une fois sur le disque, puis gardées en mémoire.
@MainActor
enum AppIcons {
    private static var cache: [String: NSImage?] = [:]

    static func icon(_ bundleID: String) -> NSImage? {
        if let cached = cache[bundleID] { return cached }
        let image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        cache[bundleID] = image
        return image
    }
}
