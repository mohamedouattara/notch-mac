import SwiftUI
import AppKit

/// What you just copied, ready to use: read when the island or the chat opens (no polling), hidden once used or
/// dismissed until something new is copied.
@MainActor
final class ClipboardWatcher: ObservableObject {
    static let shared = ClipboardWatcher()
    @Published private(set) var text: String?
    private var seenCount = -1
    private var dismissedCount = -1

    func refresh() {
        let board = NSPasteboard.general
        guard board.changeCount != seenCount else { return }
        seenCount = board.changeCount
        let value = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
        text = board.changeCount == dismissedCount || value?.isEmpty != false ? nil : value
    }

    /// Hidden until the clipboard changes.
    func dismiss() {
        dismissedCount = NSPasteboard.general.changeCount
        text = nil
    }
}

/// The clipboard card: a preview of the copied text and one-click actions (summarize, translate, rephrase, explain,
/// and in the chat, ask about it).
struct ClipboardCard: View {
    @ObservedObject var clipboard = ClipboardWatcher.shared
    let onAction: (AIAction) -> Void
    var onAsk: (() -> Void)? = nil
    var compact = false

    var body: some View {
        if let text = clipboard.text {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "doc.on.clipboard.fill").foregroundStyle(Color(nsColor: .systemPurple))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("In your clipboard")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.ink.opacity(0.5))
                        Text(text.replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 12)).foregroundStyle(.ink.opacity(0.85)).lineLimit(compact ? 1 : 2)
                    }
                    Spacer(minLength: 4)
                    Text(String(format: L("%d characters"), text.count)).font(.system(size: 10)).foregroundStyle(.ink.opacity(0.4))
                    Button { withAnimation(.easeOut(duration: 0.2)) { clipboard.dismiss() } } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                    }
                    .buttonStyle(.plain).foregroundStyle(.ink.opacity(0.45)).help(L("Hide until the next copy"))
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if let onAsk { chip(L("Ask about it"), "text.bubble", prominent: true, action: onAsk) }
                        ForEach(AIAction.allCases) { action in chip(action.title, action.symbol) { onAction(action) } }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .systemPurple).opacity(0.09)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(nsColor: .systemPurple).opacity(0.22), lineWidth: 1))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func chip(_ title: String, _ symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .foregroundStyle(prominent ? Color.white : .ink.opacity(0.85))
                .background(Capsule().fill(prominent ? Color(nsColor: .systemPurple) : .ink.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }
}
