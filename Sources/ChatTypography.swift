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
    /// Width of the reading column (720 pt at 15 pt): longer lines tire the eye.
    static func columnWidth(_ size: CGFloat) -> CGFloat { size * 48 }
}

private struct ChatTextSizeKey: EnvironmentKey { static let defaultValue = CGFloat(ChatTypography.standard) }

extension EnvironmentValues {
    /// Body size of the chat text; code, tables and captions derive from it.
    var chatTextSize: CGFloat {
        get { self[ChatTextSizeKey.self] }
        set { self[ChatTextSizeKey.self] = newValue }
    }
}
