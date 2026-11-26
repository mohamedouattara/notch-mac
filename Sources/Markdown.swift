import SwiftUI
import AppKit

/// Markdown block renderer for chat answers: headings, paragraphs, bullet and numbered lists, quotes,
/// tables, rules and fenced code blocks (language label and copy button). Inline syntax (bold, italic,
/// `code`, links) is handled by `AttributedString`. The text is parsed again only when it changes.
struct MarkdownView: View {
    let text: String
    var size: CGFloat = 12.5
    var highlightCode = true

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let s):
            inline(s).font(.system(size: size + CGFloat(max(0, 4 - level)) * 1.5 + 1, weight: .bold))
                .padding(.top, level <= 2 ? 3 : 1)
        case .paragraph(let s):
            inline(s)
        case .bullets(let items):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.indent > 0 ? "◦" : "•").foregroundStyle(.white.opacity(0.6))
                        inline(item.text)
                    }
                    .padding(.leading, CGFloat(item.indent) * 14)
                }
            }
        case .numbered(let items):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.number + ".").monospacedDigit().foregroundStyle(.white.opacity(0.6))
                        inline(item.text)
                    }
                }
            }
        case .quote(let s):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(.white.opacity(0.35)).frame(width: 3)
                inline(s).foregroundStyle(.white.opacity(0.75))
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let language, let code):
            CodeBlock(language: language, code: code, highlight: highlightCode)
        case .table(let header, let rows):
            TableBlock(header: header, rows: rows, size: size)
        case .rule:
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1).padding(.vertical, 2)
        }
    }

    private func inline(_ s: String) -> Text {
        Text((try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
             ?? AttributedString(s))
    }
}

enum MarkdownBlock {
    struct Item { var indent: Int; var text: String }
    struct NumberedItem { var number: String; var text: String }
    case heading(Int, String), paragraph(String), bullets([Item]), numbered([NumberedItem])
    case quote(String), code(String, String), table([String], [[String]]), rule

    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        var paragraph: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
        }
        func cells(_ line: String) -> [String] {
            var s = line.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("|") { s.removeFirst() }
            if s.hasSuffix("|") { s.removeLast() }
            return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        while i < lines.count {
            let line = lines[i]
            let t = line.trimmingCharacters(in: .whitespaces)
            // Fenced code (an unfinished fence while streaming runs to the end).
            if t.hasPrefix("```") {
                flush()
                let language = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.append(lines[i]); i += 1 }
                blocks.append(.code(language, code.joined(separator: "\n")))
                i += 1
                continue
            }
            if t.isEmpty { flush(); i += 1; continue }
            if let level = t.firstIndex(where: { $0 != "#" }).map({ t.distance(from: t.startIndex, to: $0) }),
               (1...6).contains(level), t.dropFirst(level).first == " " {
                flush(); blocks.append(.heading(level, String(t.dropFirst(level + 1)))); i += 1; continue
            }
            if t.count >= 3, Set(t.replacingOccurrences(of: " ", with: "")).count == 1, ["-", "*", "_"].contains(t.first!) {
                flush(); blocks.append(.rule); i += 1; continue
            }
            // Table: a row of cells followed by a separator row (|---|---|).
            if t.contains("|"), i + 1 < lines.count {
                let sep = lines[i + 1].trimmingCharacters(in: .whitespaces)
                if sep.contains("-"), sep.allSatisfy({ "|-: ".contains($0) }) {
                    flush()
                    let header = cells(t)
                    var rows: [[String]] = []
                    i += 2
                    while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                        rows.append(cells(lines[i])); i += 1
                    }
                    blocks.append(.table(header, rows))
                    continue
                }
            }
            if t.hasPrefix(">") {
                flush()
                var q: [String] = []
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    q.append(String(lines[i].trimmingCharacters(in: .whitespaces).dropFirst()).trimmingCharacters(in: .whitespaces)); i += 1
                }
                blocks.append(.quote(q.joined(separator: "\n")))
                continue
            }
            if bullet(line) != nil {
                flush()
                var items: [Item] = []
                while i < lines.count, let b = bullet(lines[i]) { items.append(b); i += 1 }
                blocks.append(.bullets(items))
                continue
            }
            if numbered(t) != nil {
                flush()
                var items: [NumberedItem] = []
                while i < lines.count, let n = numbered(lines[i].trimmingCharacters(in: .whitespaces)) { items.append(n); i += 1 }
                blocks.append(.numbered(items))
                continue
            }
            paragraph.append(t)
            i += 1
        }
        flush()
        return blocks
    }

    private static func bullet(_ line: String) -> Item? {
        let indent = line.prefix(while: { $0 == " " }).count
        let t = line.dropFirst(indent)
        guard let first = t.first, "-*•+".contains(first), t.dropFirst().first == " " else { return nil }
        return Item(indent: indent / 2, text: String(t.dropFirst(2)))
    }

    private static func numbered(_ t: String) -> NumberedItem? {
        let digits = t.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = t.dropFirst(digits.count)
        guard let mark = rest.first, mark == "." || mark == ")", rest.dropFirst().first == " " else { return nil }
        return NumberedItem(number: String(digits), text: String(rest.dropFirst(2)))
    }
}

/// Fenced code block: language label, copy button, monospaced text that scrolls horizontally.
struct CodeBlock: View {
    let language: String
    let code: String
    let highlight: Bool
    @State private var copied = false
    @State private var colored: AttributedString?

    private struct HighlightRequest: Equatable {
        let language: String
        let code: String
    }

    private var highlightRequest: HighlightRequest? {
        guard highlight, !language.isEmpty, code.utf8.count <= CodeHighlighting.maximumBytes else { return nil }
        return HighlightRequest(language: language, code: code)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language).font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? L("Copied") : L("Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.white.opacity(0.06))
            ScrollView(.horizontal, showsIndicators: false) {
                Text(colored ?? AttributedString(code)).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(9)
            }
        }
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.4)))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onChange(of: highlightRequest, initial: true) { _, request in
            colored = request.map { CodeHighlighting.render($0.code, language: $0.language) }
        }
    }
}

/// Markdown table: bold header, separators, columns aligned with a grid.
struct TableBlock: View {
    let header: [String]
    let rows: [[String]]
    let size: CGFloat

    var body: some View {
        // Cells wrap inside the width of the chat: nothing is cut off at the right edge.
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 5) {
            GridRow { ForEach(Array(header.enumerated()), id: \.offset) { _, h in cell(h).fontWeight(.semibold) } }
            Divider().overlay(.white.opacity(0.25))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(0..<header.count, id: \.self) { c in cell(c < row.count ? row[c] : "") }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.06)))
    }

    private func cell(_ s: String) -> some View {
        Text((try? AttributedString(markdown: s)) ?? AttributedString(s)).font(.system(size: size - 1))
            .fixedSize(horizontal: false, vertical: true)
    }
}
