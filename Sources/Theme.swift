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
