import SwiftUI

/// Under an answer, as in Claude and ChatGPT: what the agent used to produce it (searches, pages, browser,
/// commands, files), folded into one line; a click shows each step and its result.
struct ToolsUsedView: View {
    let tools: [ToolTrace]
    @State private var open = false
    @State private var shown: Set<Int> = []
    @Environment(\.chatTextSize) private var size

    enum Kind: CaseIterable {
        case search, page, browser, command, file, other

        var symbol: String {
            switch self {
            case .search: "magnifyingglass"
            case .page: "doc.richtext"
            case .browser: "macwindow.and.cursorarrow"
            case .command: "terminal"
            case .file: "doc.badge.gearshape"
            case .other: "wrench.and.screwdriver"
            }
        }

        func label(_ n: Int) -> String {
            switch self {
            case .search: String(format: L(n == 1 ? "%d web search" : "%d web searches"), n)
            case .page: String(format: L(n == 1 ? "%d page read" : "%d pages read"), n)
            case .browser: String(format: L(n == 1 ? "%d browser action" : "%d browser actions"), n)
            case .command: String(format: L(n == 1 ? "%d command" : "%d commands"), n)
            case .file: String(format: L(n == 1 ? "%d file" : "%d files"), n)
            case .other: String(format: L(n == 1 ? "%d tool" : "%d tools"), n)
            }
        }

        static func of(_ t: ToolTrace) -> Kind {
            let s = t.summary
            if s.hasPrefix("Web search") { return .search }
            if s.hasPrefix("Read web page") { return .page }
            if s.hasPrefix("Browser") || s.contains("notch_browser") || s.contains("cua_repl") { return .browser }
            if s.hasPrefix("Command") { return .command }
            if s.hasPrefix("Changed file") || s.hasPrefix("Read file") || s.hasPrefix("Searched files") { return .file }
            return .other
        }
    }

    private var counts: [(Kind, Int)] {
        Kind.allCases.compactMap { kind in
            let n = tools.filter { Kind.of($0) == kind }.count
            return n > 0 ? (kind, n) : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    ForEach(counts, id: \.0) { kind, _ in Image(systemName: kind.symbol) }
                    Text(counts.map { $0.0.label($0.1) }.joined(separator: " · "))
                    Image(systemName: "chevron.right").font(.system(size: max(9, size - 6), weight: .bold))
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .font(.system(size: max(11, size - 3), weight: .medium))
                .foregroundStyle(.ink.opacity(0.55))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(.ink.opacity(0.06)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(open ? L("Hide the tools used") : L("Show the tools used for this answer"))
            .accessibilityLabel(L("Tools used") + " : " + counts.map { $0.0.label($0.1) }.joined(separator: ", "))
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(tools.enumerated()), id: \.offset) { i, tool in
                        if i > 0 { Divider().overlay(.ink.opacity(0.06)) }
                        step(i, tool)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.inset))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// "Command: git status" with the command colored; paths and addresses made clickable.
    static func styled(_ summary: String) -> AttributedString {
        if summary.hasPrefix("Command: ") {
            var head = AttributedString("Command: ")
            head.foregroundColor = .secondary
            return head + CodeHighlighting.render(String(summary.dropFirst("Command: ".count)), language: "bash")
        }
        return InlineLinks.enrich(AttributedString(summary))
    }

    private func step(_ i: Int, _ tool: ToolTrace) -> some View {
        let kind = Kind.of(tool)
        let expanded = shown.contains(i)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: kind.symbol).frame(width: 16).foregroundStyle(.ink.opacity(0.55))
                Text(Self.styled(tool.summary)).font(.system(size: max(11, size - 3))).foregroundStyle(.ink.opacity(0.8))
                    .lineLimit(expanded ? nil : 1).truncationMode(.middle).textSelection(.enabled)
                Spacer(minLength: 4)
                if tool.output != nil {
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.ink.opacity(0.4))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
            }
            if expanded, let output = tool.output {
                Text(output).font(.system(size: max(10, size - 4), design: .monospaced)).foregroundStyle(.ink.opacity(0.65))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 24)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture {
            guard tool.output != nil else { return }
            withAnimation(.easeOut(duration: 0.2)) { if expanded { shown.remove(i) } else { shown.insert(i) } }
        }
    }
}
