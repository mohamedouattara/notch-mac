import SwiftUI

/// What the agent is doing, animated as in Apple's apps: a living symbol for the kind of work (searching the web,
/// using the browser, running a command, waiting for you), and a light sweeping across the words while it lasts.
/// Each change of step slides in; with Reduce Motion, everything stays still.
struct ActivityIndicator: View {
    enum Kind: Equatable { case web, browser, terminal, approval, thinking }

    let text: String
    let kind: Kind
    var size: CGFloat = 13

    private var symbol: String {
        switch kind {
        case .web: "globe"
        case .browser: "macwindow.and.cursorarrow"
        case .terminal: "terminal"
        case .approval: "hand.raised.fill"
        case .thinking: "sparkles"
        }
    }

    private var tint: Color {
        switch kind {
        case .web: Color(nsColor: .systemBlue)
        case .browser: Color(nsColor: .systemTeal)
        case .terminal, .approval: Color(nsColor: .systemOrange)
        case .thinking: Color(nsColor: .systemPurple)
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            icon
                .font(.system(size: size + 1, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: size + 8)
                .contentTransition(.symbolEffect(.replace.downUp))
            ShimmerText(text: text, size: size)
                .id(text)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)))
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: text)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: kind)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(tint.opacity(0.10)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.18), lineWidth: 1))
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    @ViewBuilder private var icon: some View {
        let still = Motion.reduced
        switch kind {
        case .web, .thinking:
            Image(systemName: symbol).symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: !still)
        case .approval:
            Image(systemName: symbol).symbolEffect(.bounce, options: .repeating.speed(0.6), value: still ? 0 : 1)
                .symbolEffect(.pulse, options: .repeating, isActive: !still)
        default:
            Image(systemName: symbol).symbolEffect(.pulse, options: .repeating, isActive: !still)
        }
    }
}

/// Text with a soft highlight sweeping across it, as Apple does for work in progress.
struct ShimmerText: View {
    let text: String
    var size: CGFloat = 13
    @State private var phase: CGFloat = -1

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(.ink.opacity(0.55))
            .overlay {
                if !Motion.reduced {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .ink.opacity(0.95), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.45)
                            .offset(x: phase * geo.size.width * 1.45 - geo.size.width * 0.45)
                    }
                    .mask(Text(text).font(.system(size: size, weight: .medium)))
                    .allowsHitTesting(false)
                }
            }
            .lineLimit(1)
            .onAppear {
                guard !Motion.reduced else { return }
                phase = -0.1
                withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { phase = 1 }
            }
    }
}
