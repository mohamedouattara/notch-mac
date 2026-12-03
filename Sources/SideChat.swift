import SwiftUI

/// A side chat beside the conversation: ask about a term or a detail without adding anything to the main thread.
/// Each question is answered with the whole conversation as context, by the conversation's agent on its light model.
struct SideChatPanel: View {
    @ObservedObject var chat: ChatSession
    let close: () -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool
    @Environment(\.chatTextSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                SectionTitle(title: L("Side chat"), symbol: "text.bubble") {
                    HStack(spacing: 6) {
                        if !chat.side.isEmpty {
                            Button(action: chat.clearSide) { Image(systemName: "trash") }
                                .buttonStyle(.notchIcon).help(L("Clear the side chat"))
                        }
                        Button(action: close) { Image(systemName: "xmark") }
                            .buttonStyle(.notchIcon).help(L("Close (Esc)")).keyboardShortcut(.cancelAction)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)
            Text(L("Knows the whole conversation; nothing you ask here is added to it."))
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.bottom, 8)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if chat.side.isEmpty {
                            Text(L("Ask what a term means, or a detail of the answer."))
                                .font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 8)
                        }
                        ForEach(Array(chat.side.enumerated()), id: \.offset) { i, m in
                            if m.role == .user {
                                Text(m.text).font(.system(size: max(12, size - 1), weight: .semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.notchSecondary.opacity(0.14)))
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            } else if m.text.isEmpty && chat.sideBusy && i == chat.side.count - 1 {
                                WorkingLine(activity: nil, since: Date())
                            } else {
                                MarkdownView(text: m.text, size: max(12, size - 1)).textSelection(.enabled)
                            }
                        }
                        Color.clear.frame(height: 1).id("side-end")
                    }
                    .padding(14)
                }
                .onChange(of: chat.side.last?.text) { _, _ in proxy.scrollTo("side-end", anchor: .bottom) }
            }
            Divider()
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L("Ask aside…"), text: $draft, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...5)
                    .focused($focused)
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 22))
                        .foregroundStyle(draft.isEmpty || chat.sideBusy ? Color.ink.opacity(0.3) : Color.notchSecondary)
                }
                .buttonStyle(.plain).disabled(draft.isEmpty || chat.sideBusy)
                .help(L("Send"))
            }
            .padding(12)
        }
        .frame(width: 340)
        .frame(maxHeight: .infinity)
        .background(Color.islandBackground)
        .overlay(alignment: .leading) { Rectangle().fill(.ink.opacity(0.1)).frame(width: 1) }
        .onAppear { focused = true }
    }

    private func send() {
        guard !chat.sideBusy else { return }
        chat.askSide(draft)
        draft = ""
    }
}
