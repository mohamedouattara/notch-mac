import SwiftUI

/// Reading comfort of the chat, as in the Claude and ChatGPT apps: 15 pt body text, airy lines and a
/// centered column of about 70 characters. The size is adjustable with ⌘+ ⌘− ⌘0 and remembered.
enum ChatTypography {
    static let key = "chatTextSize"
    static let standard: Double = 15
    static let range: ClosedRange<Double> = 12...22

    static var current: Double { clamp(UserDefaults.standard.object(forKey: key) as? Double ?? standard) }
    static func clamp(_ value: Double) -> Double { min(max(value, range.lowerBound), range.upperBound) }
    static func step(_ delta: Double) { UserDefaults.standard.set(clamp(current + delta), forKey: key) }
    static func reset() { UserDefaults.standard.removeObject(forKey: key) }

    /// Space between lines of a paragraph.
    static func lineSpacing(_ size: CGFloat) -> CGFloat { (size * 0.38).rounded() }
    /// Width of the reading column (720 pt at 15 pt in Standard): longer lines tire the eye.
    static func columnWidth(_ size: CGFloat, _ width: ChatWidth = .standard) -> CGFloat { size * width.factor }

    static let fontKey = "chatFont"
    static let widthKey = "chatColumnWidth"
    static let bubbleKey = "chatBubbleStyle"
}

/// Typeface of the chat text (code stays monospaced).
enum ChatFont: String, CaseIterable, Identifiable {
    case system, rounded, serif
    var id: String { rawValue }
    var design: Font.Design { self == .rounded ? .rounded : self == .serif ? .serif : .default }
    var title: String { self == .system ? L("System font") : self == .rounded ? L("Rounded font") : L("Serif font") }
}

/// Width of the reading column; Full uses the whole chat.
enum ChatWidth: String, CaseIterable, Identifiable {
    case narrow, standard, wide, full
    var id: String { rawValue }
    var factor: CGFloat { switch self { case .narrow: 40; case .standard: 48; case .wide: 60; case .full: 10_000 } }
    var title: String {
        switch self {
        case .narrow: L("Narrow column")
        case .standard: L("Standard column")
        case .wide: L("Wide column")
        case .full: L("Full width")
        }
    }
}

/// Color of your messages: neutral gray as in Claude and ChatGPT, or the macOS accent color.
enum ChatBubbleStyle: String, CaseIterable, Identifiable {
    case neutral, accent
    var id: String { rawValue }
    var fill: Color { self == .accent ? Color(nsColor: .controlAccentColor) : .white.opacity(0.13) }
    var title: String { self == .accent ? L("Accent-colored messages") : L("Gray messages") }
}

private struct ChatTextSizeKey: EnvironmentKey { static let defaultValue = CGFloat(ChatTypography.standard) }

extension EnvironmentValues {
    /// Body size of the chat text; code, tables and captions derive from it.
    var chatTextSize: CGFloat {
        get { self[ChatTextSizeKey.self] }
        set { self[ChatTextSizeKey.self] = newValue }
    }
}
