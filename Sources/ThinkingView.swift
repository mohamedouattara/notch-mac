import SwiftUI

/// The agent's reasoning, as in Claude and ChatGPT: a "Thinking" line with a brain, alive while the agent thinks,
/// then "Thought for 12 s". Unfolded, it shows the reasoning as it comes.
struct ThinkingView: View {
    let text: String
    let seconds: Double?
    /// The agent is still thinking (no answer text yet).
    let active: Bool
    @State private var open = false
    @Environment(\.chatTextSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "brain")
                        .symbolEffect(.pulse, options: .repeating, isActive: active && !Motion.reduced)
                        .foregroundStyle(Color(nsColor: .systemPurple).opacity(0.85))
                    if active {
                        ShimmerText(text: L("Thinking…"), size: max(11, size - 3))
                    } else {
                        Text(seconds.map { String(format: L("Thought for %@"), Self.duration($0)) } ?? L("Thinking"))
                            .font(.system(size: max(11, size - 3), weight: .medium)).foregroundStyle(.ink.opacity(0.55))
                    }
                    Image(systemName: "chevron.right").font(.system(size: max(9, size - 6), weight: .bold))
                        .foregroundStyle(.ink.opacity(0.4))
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? L("Hide the reasoning") : L("Show the reasoning"))
            .accessibilityLabel(active ? L("Thinking…") : L("Thinking"))
            if open {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(text)
                            .font(.system(size: max(11, size - 2.5)))
                            .foregroundStyle(.ink.opacity(0.6))
                            .lineSpacing(ChatTypography.lineSpacing(size) / 2)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("end")
                    }
                    .frame(maxHeight: 260)
                    .onChange(of: text) { _, _ in if active { proxy.scrollTo("end", anchor: .bottom) } }
                }
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1).fill(.ink.opacity(0.15)).frame(width: 2)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    static func duration(_ s: Double) -> String {
        s < 60 ? "\(Int(s.rounded())) s" : "\(Int(s) / 60) min \(Int(s) % 60) s"
    }
}
