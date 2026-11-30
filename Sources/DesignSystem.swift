import SwiftUI

/// The few rules every screen of Notch follows, so the chat, its panels, the home and the settings read as one app:
/// the same spacing, the same section titles, the same cards and the same chips.
enum DS {
    /// Space around a screen's content, and between its blocks.
    static let gutter: CGFloat = 16
    static let gap: CGFloat = 12
    /// Corners: cards and panels, rows inside them.
    static let cardRadius: CGFloat = 12
    static let rowRadius: CGFloat = 9
    /// Fills on the ink color: resting, hovered, selected.
    static let rest = 0.05, hover = 0.08, selected = 0.14
}

/// A section's title, the same everywhere: small capitals, an optional symbol, and its actions on the right.
struct SectionTitle<Trailing: View>: View {
    let title: String
    var symbol: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.4)
            Spacer(minLength: 6)
            trailing()
        }
        .foregroundStyle(.ink.opacity(0.5))
        .accessibilityAddTraits(.isHeader)
    }
}

extension SectionTitle where Trailing == EmptyView {
    init(_ title: String, symbol: String? = nil) {
        self.init(title: title, symbol: symbol) { EmptyView() }
    }
}

/// A card: content on a soft fill with a hairline, lit on hover.
struct CardBackground: ViewModifier {
    var hovered = false
    var radius: CGFloat = DS.cardRadius

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ink.opacity(hovered ? DS.hover : DS.rest)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.ink.opacity(0.08), lineWidth: 1))
            .animation(.easeOut(duration: Motion.reduced ? 0 : 0.15), value: hovered)
    }
}

extension View {
    func card(hovered: Bool = false, radius: CGFloat = DS.cardRadius) -> some View {
        modifier(CardBackground(hovered: hovered, radius: radius))
    }
}

/// A chip of the chat header (pins, files, knowledge): a symbol, a count, the feature's color.
struct HeaderChip: View {
    let symbol: String
    var count: Int? = nil
    let tint: Color
    var busy = false
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if busy { ProgressView().controlSize(.mini) }
                Image(systemName: symbol)
                    .symbolEffect(.pulse, options: .repeating, isActive: busy && !Motion.reduced)
                if let count { Text("\(count)").monospacedDigit() }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7).frame(height: 22)
            .background(Capsule().fill(tint.opacity(0.14)))
        }
        .buttonStyle(.plain).fixedSize()
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A suggestion under the composer: a capsule with a symbol, one tap.
struct SuggestionChip: View {
    let symbol: String
    let title: String
    var tint: Color = .notchAccent
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Label { Text(title).lineLimit(1) } icon: { Image(systemName: symbol).foregroundStyle(tint) }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.ink.opacity(0.85))
                .padding(.horizontal, 11).frame(height: 28)
                .background(Capsule().fill(.ink.opacity(hovered ? DS.hover : DS.rest)))
                .overlay(Capsule().strokeBorder(.ink.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}
