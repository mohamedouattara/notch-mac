import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Markdown block renderer for chat answers: headings, paragraphs, bullet and numbered lists, quotes,
/// tables, rules and fenced code blocks (language label and copy button). Inline syntax (bold, italic,
/// `code`, links) is handled by `AttributedString`. The text is parsed again only when it changes.
struct MarkdownView: View {
    let text: String
    /// Body size; nil follows the chat setting (⌘+ ⌘− ⌘0).
    var size: CGFloat? = nil
    var highlightCode = true
    @Environment(\.chatTextSize) private var chatTextSize
    @Environment(\.findTerm) private var findTerm

    private var base: CGFloat { size ?? chatTextSize }
    private var lineSpacing: CGFloat { ChatTypography.lineSpacing(base) }

    var body: some View {
        VStack(alignment: .leading, spacing: (base * 0.85).rounded()) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let s):
            inline(s).font(.system(size: (base * ([1.45, 1.25, 1.1][safe: level - 1] ?? 1)).rounded(),
                                   weight: level <= 2 ? .bold : .semibold))
                .padding(.top, level <= 2 ? base * 0.5 : base * 0.2)
        case .paragraph(let s):
            inline(s)
        case .bullets(let items):
            VStack(alignment: .leading, spacing: (base * 0.4).rounded()) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: base * 0.5) {
                        Text(item.indent > 0 ? "◦" : "•").foregroundStyle(.ink.opacity(0.6))
                        inline(item.text)
                    }
                    .padding(.leading, CGFloat(item.indent) * base * 1.2 + base * 0.3)
                }
            }
        case .numbered(let items):
            VStack(alignment: .leading, spacing: (base * 0.4).rounded()) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: base * 0.4) {
                        Text(item.number + ".").monospacedDigit().foregroundStyle(.ink.opacity(0.6))
                        inline(item.text)
                    }
                    .padding(.leading, base * 0.3)
                }
            }
        case .quote(let s):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(.ink.opacity(0.35)).frame(width: 3)
                inline(s).foregroundStyle(.ink.opacity(0.75))
            }
            .fixedSize(horizontal: false, vertical: true)
        case .code(let language, let code):
            // A finished answer's SVG, HTML, Mermaid or chart block is shown live, as an artifact.
            if highlightCode, let kind = ArtifactKind(language: language, code: code) {
                ArtifactCard(kind: kind, code: code)
            } else {
                CodeBlock(language: language, code: code, highlight: highlightCode, size: base)
            }
        case .generating(let kind, let lines):
            ArtifactGenerating(kind: kind, lines: lines)
        case .table(let header, let rows):
            TableBlock(header: header, rows: rows, size: base)
        case .rule:
            Rectangle().fill(.ink.opacity(0.15)).frame(height: 1).padding(.vertical, 2)
        }
    }

    private func inline(_ s: String) -> some View {
        Text(FindTerm.mark(InlineLinks.enrich((try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
             ?? AttributedString(s)), findTerm))
            .font(.system(size: base))
            .lineSpacing(lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

enum MarkdownBlock {
    struct Item { var indent: Int; var text: String }
    struct NumberedItem { var number: String; var text: String }
    case heading(Int, String), paragraph(String), bullets([Item]), numbered([NumberedItem])
    case quote(String), code(String, String), table([String], [[String]]), rule
    /// An artifact fence still being written (streaming): shown as an animated card, not as raw code.
    case generating(ArtifactKind, Int)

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
                let body = code.joined(separator: "\n")
                if i >= lines.count, let kind = ArtifactKind(language: language, code: body.isEmpty && language.isEmpty ? "-" : body) {
                    blocks.append(.generating(kind, code.count))
                } else {
                    blocks.append(.code(language, body))
                }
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
    var size: CGFloat = CGFloat(ChatTypography.standard)
    @State private var copied = false
    @State private var colored: AttributedString?
    /// SVG blocks of a finished answer are drawn; the source stays one click away.
    @State private var drawing: NSImage?
    @State private var showSource = false

    private var svgSource: String? {
        guard highlight else { return nil }
        let lang = language.lowercased()
        let start = code.drop { $0.isWhitespace }
        let isSVG = lang == "svg" || ((lang == "xml" || lang == "html" || lang.isEmpty) && start.hasPrefix("<svg"))
        return isSVG ? code : nil
    }

    private struct HighlightRequest: Equatable {
        let language: String
        let code: String
    }

    /// The fence label, or a guess from the code: every block is colored.
    private var effectiveLanguage: String { language.isEmpty ? CodeHighlighting.guess(code) : language }

    private var highlightRequest: HighlightRequest? {
        guard highlight, code.utf8.count <= CodeHighlighting.maximumBytes else { return nil }
        return HighlightRequest(language: effectiveLanguage, code: code)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? (highlight ? effectiveLanguage : "code") : language).font(.system(size: max(11, size - 3.5), weight: .medium, design: .monospaced))
                    .foregroundStyle(.ink.opacity(0.55))
                Spacer()
                if drawing != nil {
                    headerButton(showSource ? L("Preview") : L("Source"), symbol: showSource ? "photo" : "chevron.left.forwardslash.chevron.right") {
                        showSource.toggle()
                    }
                    headerButton(L("Save SVG"), symbol: "arrow.down.to.line", action: saveSVG)
                }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? L("Copied") : L("Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: max(11, size - 3.5), weight: .semibold)).foregroundStyle(.ink.opacity(0.6))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.notch)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.ink.opacity(0.06))
            if let drawing, !showSource {
                // In the chat's vertical scroll, the height comes from the width and the drawing's proportions.
                Color.clear
                    .aspectRatio(max(drawing.size.width / max(drawing.size.height, 1), 1.6), contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 280)
                    .overlay(Image(nsImage: drawing).resizable().interpolation(.high).scaledToFit())
                    .padding(8)
                    .background(.white)
                    .onTapGesture(count: 2, perform: openSVG)
                    .help(L("Double-click to open in Preview"))
                    .accessibilityLabel(L("SVG preview"))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(colored ?? AttributedString(code)).font(.system(size: (size * 0.87).rounded(), design: .monospaced))
                        .lineSpacing((size * 0.25).rounded())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(12)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.inset))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onChange(of: highlightRequest, initial: true) { _, request in
            colored = request.map { CodeHighlighting.render($0.code, language: $0.language) }
        }
        .onChange(of: svgSource, initial: true) { _, source in
            drawing = source.flatMap { ChatImage.svg(Data($0.utf8)) }
                .flatMap { ChatImage.rasterize($0, maxPixel: 1600, opaque: true) }
                .map { NSImage(cgImage: $0, size: .zero) }
        }
    }

    private func headerButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: max(11, size - 3.5), weight: .semibold)).foregroundStyle(.ink.opacity(0.6))
        }
        .buttonStyle(.notch)
        .padding(.trailing, 8)
    }

    private func saveSVG() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "image.svg"
        panel.allowedContentTypes = [.svg]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        let data = Data(code.utf8)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Opens the drawing in the default SVG viewer from a temporary copy.
    private func openSVG() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("notch-\(abs(code.hashValue)).svg")
        guard (try? Data(code.utf8).write(to: url, options: .atomic)) != nil else { return }
        NSWorkspace.shared.open(url)
    }
}

/// Markdown table: bold header, separators, columns aligned with a grid.
struct TableBlock: View {
    let header: [String]
    let rows: [[String]]
    let size: CGFloat

    var body: some View {
        // Cells wrap inside the width of the chat: nothing is cut off at the right edge.
        Grid(alignment: .topLeading, horizontalSpacing: size, verticalSpacing: (size * 0.5).rounded()) {
            GridRow { ForEach(Array(header.enumerated()), id: \.offset) { _, h in cell(h).fontWeight(.semibold) } }
            Divider().overlay(.ink.opacity(0.25))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(0..<header.count, id: \.self) { c in cell(c < row.count ? row[c] : "") }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.ink.opacity(0.06)))
    }

    private func cell(_ s: String) -> some View {
        Text((try? AttributedString(markdown: s)) ?? AttributedString(s)).font(.system(size: size - 1)).lineSpacing(ChatTypography.lineSpacing(size - 1) / 2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Inline text made actionable: `code` stands out, file paths open in the Finder, web addresses become short links.
enum InlineLinks {
    static let fileScheme = "notch-file"
    private static let pathPattern = try! NSRegularExpression(
        pattern: #"(?<![\w/:.])(?:~|/(?:Users|Applications|Library|System|Volumes|private|tmp|opt|usr|etc|var))(?:/[^\s`'"<>()\[\]{},;]+)+/?"#)
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func enrich(_ input: AttributedString) -> AttributedString {
        var text = input
        // Inline code: a distinct color, as in the Claude and ChatGPT apps.
        for run in text.runs where run.inlinePresentationIntent?.contains(.code) == true {
            text[run.range].foregroundColor = Color(nsColor: .adaptive(light: NSColor(srgbRed: 0.75, green: 0.20, blue: 0.35, alpha: 1),
                                                                     dark: NSColor(srgbRed: 1.0, green: 0.55, blue: 0.62, alpha: 1)))
        }
        var plain = String(text.characters)
        var ns = plain as NSString
        // File paths → reveal in the Finder.
        for match in pathPattern.matches(in: plain, range: NSRange(location: 0, length: ns.length)) {
            let path = ns.substring(with: match.range).trimmingCharacters(in: CharacterSet(charactersIn: ".:"))
            guard let range = Range(NSRange(location: match.range.location, length: (path as NSString).length), in: text),
                  text[range].link == nil,
                  let url = URL(string: fileScheme + "://reveal?path=" + (path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))
            else { continue }
            text[range].link = url
            text[range].underlineStyle = .single
        }
        // Links whose text is the address itself (autolinked by Markdown): shortened the same way.
        for run in text.runs.reversed() {
            guard let url = run.link, url.scheme == "http" || url.scheme == "https" else { continue }
            let shown = String(text[run.range].characters)
            guard shown == url.absoluteString || "https://" + shown == url.absoluteString || shown.hasPrefix("http") else { continue }
            var link = AttributedString(short(url))
            link.link = url
            text.replaceSubrange(run.range, with: link)
        }
        plain = String(text.characters)
        ns = plain as NSString
        // Bare web addresses → links, long ones shortened to "domain/…/last".
        let matches = detector?.matches(in: plain, range: NSRange(location: 0, length: ns.length)) ?? []
        for match in matches.reversed() {
            guard let url = match.url, url.scheme == "http" || url.scheme == "https",
                  let range = Range(match.range, in: text), text[range].link == nil else { continue }
            var link = AttributedString(short(url))
            link.link = url
            link.foregroundColor = text[range].foregroundColor
            text.replaceSubrange(range, with: link)
        }
        return text
    }

    /// "example.com/…/page" for long addresses; short ones stay as they are (without the scheme).
    static func short(_ url: URL) -> String {
        let host = (url.host ?? url.absoluteString).replacingOccurrences(of: "www.", with: "")
        let parts = url.path.split(separator: "/")
        if parts.isEmpty { return host }
        let full = host + "/" + parts.joined(separator: "/")
        return full.count <= 42 ? full : host + "/…/" + String(parts.last!.prefix(28))
    }

    /// A .svg or .html file on this Mac (a file:// link, a bare path or a Finder link): Notch shows it itself.
    static func localVisual(_ url: URL) -> URL? {
        var path: String?
        if url.scheme == fileScheme {
            path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "path" }?.value
        } else if url.isFileURL || url.scheme == nil {
            path = url.path.removingPercentEncoding ?? url.path
        }
        guard let p = path.map({ ($0 as NSString).expandingTildeInPath }), ["svg", "html", "htm"].contains((p as NSString).pathExtension.lowercased()),
              FileManager.default.fileExists(atPath: p) else { return nil }
        return URL(fileURLWithPath: p)
    }

    /// A file or folder named by the agent: Notch shows what it can (visuals, images, Markdown and text), macOS
    /// opens the rest with its default app, a folder opens in the Finder. A relative path is read from the agents'
    /// working folder; a path that no longer exists reveals the closest existing folder.
    @MainActor static func openLocal(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
        let expanded = (trimmed as NSString).expandingTildeInPath
        var target = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded)
                                             : CLIRunner.workspace.appendingPathComponent(expanded)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isFolder) else {
            while !FileManager.default.fileExists(atPath: target.path), target.path != "/" { target.deleteLastPathComponent() }
            NSWorkspace.shared.activateFileViewerSelecting([target])
            return
        }
        let ext = target.pathExtension.lowercased()
        if isFolder.boolValue { NSWorkspace.shared.open(target) }
        else if ["svg", "html", "htm"].contains(ext) { ArtifactViewer.show(file: target) }
        else if ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp"].contains(ext) { ArtifactViewer.show(image: target) }
        else if ["md", "markdown", "txt", "text"].contains(ext) { ArtifactViewer.show(document: target) }
        else { NSWorkspace.shared.open(target) }
    }

    /// Handles the Finder links of the chat; other links open as usual.
    static let openAction = OpenURLAction { url in
        if let local = localVisual(url) { ArtifactViewer.show(file: local); return .handled }
        // A Markdown link to a file of this Mac (`[notes](</Users/…/a b.md>)`, `[notes](poc/notes.md)`, file://…):
        // handed as is to macOS, a link without a scheme fails ("The application can't be opened. -50").
        if url.isFileURL || url.scheme == nil {
            MainActor.assumeIsolated { openLocal(url.path.removingPercentEncoding ?? url.path) }
            return .handled
        }
        guard url.scheme == fileScheme,
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value
        else { return .systemAction }
        let expanded = (path as NSString).expandingTildeInPath
        var target = URL(fileURLWithPath: expanded)
        // A path that no longer exists: the closest existing folder.
        while !FileManager.default.fileExists(atPath: target.path), target.path != "/" { target.deleteLastPathComponent() }
        NSWorkspace.shared.activateFileViewerSelecting([target])
        return .handled
    }
}

/// The word searched in the conversation (⌘F): marked in the answers' text.
enum FindTerm {
    static func mark(_ text: AttributedString, _ term: String) -> AttributedString {
        guard term.count >= 2 else { return text }
        var result = text
        let plain = String(text.characters)
        var start = plain.startIndex
        while let r = plain.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], range: start..<plain.endIndex) {
            let lower = plain.distance(from: plain.startIndex, to: r.lowerBound), length = plain.distance(from: r.lowerBound, to: r.upperBound)
            let a = result.index(result.startIndex, offsetByCharacters: lower)
            let b = result.index(a, offsetByCharacters: length)
            result[a..<b].backgroundColor = Color.yellow.opacity(0.45)
            start = r.upperBound
        }
        return result
    }
}

private struct FindTermKey: EnvironmentKey { static let defaultValue = "" }
extension EnvironmentValues {
    var findTerm: String {
        get { self[FindTermKey.self] }
        set { self[FindTermKey.self] = newValue }
    }
}
