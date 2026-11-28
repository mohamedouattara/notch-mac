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
        // Passwords and one-time codes: password managers mark them concealed or transient; never shown.
        let types = Set(board.types?.map(\.rawValue) ?? [])
        let secret = types.contains("org.nspasteboard.ConcealedType") || types.contains("org.nspasteboard.TransientType")
        text = board.changeCount == dismissedCount || secret || value?.isEmpty != false ? nil : value
    }

    /// A copy simulated by the bus (tests): shown as if it came from the clipboard, which is not touched.
    func simulate(_ value: String) { text = value }

    /// Hidden until the clipboard changes.
    func dismiss() {
        dismissedCount = NSPasteboard.general.changeCount
        text = nil
    }
}

/// Settings of the proposal shown when text is copied.
enum ClipboardOffer {
    static let enabledKey = "clipboardOffer"
    static let secondsKey = "clipboardOfferSeconds"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var seconds: Double { UserDefaults.standard.object(forKey: secondsKey) as? Double ?? 10 }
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
                // Every action visible: labels when they fit, icons only otherwise (names in the tooltips).
                ViewThatFits(in: .horizontal) {
                    chips(labels: true)
                    chips(labels: false)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .systemPurple).opacity(0.09)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(nsColor: .systemPurple).opacity(0.22), lineWidth: 1))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func chips(labels: Bool) -> some View {
        HStack(spacing: 5) {
            if let onAsk { chip(L("Ask about it"), "text.bubble", prominent: true, labels: labels, action: onAsk) }
            ForEach(AIAction.allCases) { action in chip(action.title, action.symbol, labels: labels) { onAction(action) } }
        }
        .fixedSize()
    }

    private func chip(_ title: String, _ symbol: String, prominent: Bool = false, labels: Bool = true,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if labels { Label(title, systemImage: symbol) } else { Image(systemName: symbol) }
            }
            .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, labels ? 8 : 9).padding(.vertical, 5)
                .foregroundStyle(prominent ? Color.white : .ink.opacity(0.85))
                .background(Capsule().fill(prominent ? Color(nsColor: .systemPurple) : .ink.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(title)
    }
}
