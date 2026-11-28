import SwiftUI
import AppKit

/// Light and dark island. Open, the island follows the system appearance (or the user's choice) and changes with it;
/// folded, it stays black to blend with the notch. Colors resolve against the SwiftUI color scheme of the view.
enum IslandAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    static let key = "islandAppearance"

    var title: String {
        switch self {
        case .system: L("Match system")
        case .light: L("Light appearance")
        case .dark: L("Dark appearance")
        }
    }

    func scheme(system: ColorScheme) -> ColorScheme {
        switch self {
        case .system: system
        case .light: .light
        case .dark: .dark
        }
    }
}

extension NSColor {
    static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }
}

extension ShapeStyle where Self == Color {
    /// Text, icons and translucent fills: white on the dark island, near-black on the light one.
    static var ink: Color { Color(nsColor: .adaptive(light: NSColor(white: 0.1, alpha: 1), dark: .white)) }
    /// Surface of the open island.
    static var islandBackground: Color { Color(nsColor: .adaptive(light: NSColor(white: 0.975, alpha: 1), dark: .black)) }
    /// Sunken surfaces: code blocks, commands to approve, the palette.
    static var inset: Color {
        Color(nsColor: .adaptive(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 0, alpha: 0.4)))
    }
}

/// Temporary chat icon, as in ChatGPT: a round speech bubble drawn with a dashed outline.
struct EphemeralBubble: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) * 0.42
        let center = CGPoint(x: rect.midX + rect.width * 0.03, y: rect.minY + rect.height * 0.45)
        var p = Path()
        // From the tail's top edge around the circle (clockwise on screen), then the tail down to the left.
        p.addArc(center: center, radius: r, startAngle: .degrees(150), endAngle: .degrees(118), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.maxY - rect.height * 0.04))
        p.closeSubpath()
        return p
    }
}

/// An SF Symbol, or one of Notch's own drawn icons ("notch.ephemeral").
struct ChatIcon: View {
    let name: String
    var size: CGFloat = 15

    var body: some View {
        if name == "notch.ephemeral" {
            EphemeralBubble()
                .stroke(style: StrokeStyle(lineWidth: max(1.3, size / 10), lineCap: .round, lineJoin: .round, dash: [size / 6, size / 7.5]))
                .frame(width: size * 1.05, height: size * 1.05)
        } else {
            Image(systemName: name).font(.system(size: size, weight: .medium))
        }
    }
}

/// The palette of Notch, used everywhere instead of scattered system colors.
/// - Accent: Notch itself, selections and every switch that is on.
/// - States: success, warning (attention, terminal), danger (limits, deletion), info (web).
/// - Agents: Claude and Codex, in debates and usage.
extension Color {
    /// The accent chosen in the settings (violet by default).
    static var notchAccent: Color { AccentChoice.current.color }
    /// A second color paired with the accent (its harmonious counterpart), so Notch is not all one hue:
    /// artifacts, highlights next to the accent, gradients.
    static var notchSecondary: Color { AccentChoice.current.secondary }
    static let notchSuccess = Color(nsColor: .systemGreen)
    static let notchWarning = Color(nsColor: .systemOrange)
    static let notchDanger = Color(nsColor: .systemRed)
    static let notchInfo = Color(nsColor: .systemBlue)
    static let claudeColor = Color(nsColor: .adaptive(light: NSColor(srgbRed: 0.80, green: 0.42, blue: 0.29, alpha: 1),
                                                     dark: NSColor(srgbRed: 0.91, green: 0.55, blue: 0.42, alpha: 1)))
    static let codexColor = Color(nsColor: .adaptive(light: NSColor(srgbRed: 0.05, green: 0.56, blue: 0.43, alpha: 1),
                                                    dark: NSColor(srgbRed: 0.25, green: 0.78, blue: 0.62, alpha: 1)))

    static func agent(_ agent: AIAgent) -> Color { agent == .codex ? .codexColor : .claudeColor }
}

/// Each composer option has its own color when it is on, so you can tell at a glance what is active.
enum ToolTint {
    static let web = Color(nsColor: .systemBlue)
    static let terminal = Color(nsColor: .systemOrange)
    static let browser = Color(nsColor: .systemTeal)
    static let ephemeral = Color(nsColor: .systemIndigo)
    static let clipboard = Color(nsColor: .systemGreen)
    static let image = Color(nsColor: .systemPink)
    static let attachment = Color(nsColor: .systemMint)
    static var assistant: Color { .notchAccent }
}

/// Accent colors to choose from (settings › Appearance › Color): each with a light and a dark tone.
enum AccentChoice: String, CaseIterable, Identifiable {
    case violet, blue, green, orange, pink, graphite
    var id: String { rawValue }
    static let key = "notchAccent"
    static var current: AccentChoice { AccentChoice(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .violet }

    var title: String {
        switch self {
        case .violet: L("Violet")
        case .blue: L("Blue")
        case .green: L("Green")
        case .orange: L("Orange")
        case .pink: L("Pink")
        case .graphite: L("Graphite")
        }
    }

    var color: Color {
        func tone(_ l: (CGFloat, CGFloat, CGFloat), _ d: (CGFloat, CGFloat, CGFloat)) -> Color {
            Color(nsColor: .adaptive(light: NSColor(srgbRed: l.0, green: l.1, blue: l.2, alpha: 1),
                                     dark: NSColor(srgbRed: d.0, green: d.1, blue: d.2, alpha: 1)))
        }
        switch self {
        case .violet: return tone((0.55, 0.27, 0.82), (0.76, 0.55, 0.99))
        case .blue: return tone((0.10, 0.45, 0.90), (0.39, 0.66, 1.00))
        case .green: return tone((0.13, 0.58, 0.33), (0.36, 0.80, 0.52))
        case .orange: return tone((0.86, 0.45, 0.08), (1.00, 0.64, 0.30))
        case .pink: return tone((0.84, 0.20, 0.50), (1.00, 0.47, 0.70))
        case .graphite: return tone((0.35, 0.37, 0.41), (0.70, 0.72, 0.76))
        }
    }

    /// The counterpart of each accent: close enough to match, far enough to bring some variety.
    var secondary: Color {
        func tone(_ l: (CGFloat, CGFloat, CGFloat), _ d: (CGFloat, CGFloat, CGFloat)) -> Color {
            Color(nsColor: .adaptive(light: NSColor(srgbRed: l.0, green: l.1, blue: l.2, alpha: 1),
                                     dark: NSColor(srgbRed: d.0, green: d.1, blue: d.2, alpha: 1)))
        }
        switch self {
        case .violet: return tone((0.05, 0.56, 0.60), (0.30, 0.82, 0.84))    // teal
        case .blue: return tone((0.90, 0.38, 0.30), (1.00, 0.56, 0.48))      // coral
        case .green: return tone((0.36, 0.33, 0.85), (0.58, 0.56, 1.00))     // indigo
        case .orange: return tone((0.12, 0.47, 0.80), (0.42, 0.68, 1.00))    // blue
        case .pink: return tone((0.40, 0.30, 0.85), (0.64, 0.55, 1.00))      // violet
        case .graphite: return tone((0.10, 0.45, 0.90), (0.39, 0.66, 1.00))  // blue
        }
    }
}

/// How every clickable thing in Notch responds: the pointing hand on hover, a soft highlight (icon buttons), and a
/// slight press when clicked, so it is always clear what can be clicked and that the click was taken.
struct NotchButtonStyle: ButtonStyle {
    /// Icon-only buttons: a rounded background appears on hover.
    var highlight = false

    func makeBody(configuration: Configuration) -> some View {
        Pressable(configuration: configuration, highlight: highlight)
    }

    private struct Pressable: View {
        let configuration: ButtonStyle.Configuration
        let highlight: Bool
        @State private var hovering = false
        @State private var cursorPushed = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .background {
                    if highlight {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.ink.opacity(configuration.isPressed ? 0.14 : hovering && enabled ? 0.08 : 0))
                    }
                }
                .scaleEffect(configuration.isPressed && !Motion.reduced ? 0.95 : 1)
                .opacity(configuration.isPressed ? 0.8 : 1)
                .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .contentShape(Rectangle())
                .onHover { inside in
                    hovering = inside
                    if inside && enabled && !cursorPushed { NSCursor.pointingHand.push(); cursorPushed = true }
                    else if !inside && cursorPushed { NSCursor.pop(); cursorPushed = false }
                }
                .onDisappear { if cursorPushed { NSCursor.pop(); cursorPushed = false } }
        }
    }
}

extension ButtonStyle where Self == NotchButtonStyle {
    static var notch: NotchButtonStyle { NotchButtonStyle() }
    static var notchIcon: NotchButtonStyle { NotchButtonStyle(highlight: true) }
}
