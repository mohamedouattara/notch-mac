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
