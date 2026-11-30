import SwiftUI
import WebKit
import UniformTypeIdentifiers

/// Visual artifacts in the chat, as in Claude: SVG (interactive: hover, tooltips, CSS, scripts), HTML pages,
/// Mermaid diagrams and Vega-Lite charts (```visualize too) are shown live in the conversation, from a code block
/// or from a .svg/.html file the agent wrote. The web view is sealed: no file access, links open in the browser.
enum ArtifactKind: String {
    case svg, html, mermaid, vega

    init?(language: String, code: String) {
        let lang = language.lowercased().trimmingCharacters(in: .whitespaces)
        let start = code.drop { $0.isWhitespace }
        switch lang {
        case "svg": self = .svg
        case "html", "htm": self = start.hasPrefix("<svg") ? .svg : .html
        case "xml": guard start.hasPrefix("<svg") else { return nil }; self = .svg
        case "mermaid", "mmd": self = .mermaid
        case "vega", "vega-lite", "vegalite", "visualize", "chart": self = .vega
        case "": guard start.hasPrefix("<svg") else { return nil }; self = .svg
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .svg: L("Drawing (SVG)")
        case .html: L("Page (HTML)")
        case .mermaid: L("Diagram (Mermaid)")
        case .vega: L("Chart")
        }
    }
    var symbol: String {
        switch self {
        case .svg: "scribble.variable"
        case .html: "safari"
        case .mermaid: "point.3.connected.trianglepath.dotted"
        case .vega: "chart.bar.xaxis"
        }
    }
    var fileExtension: String { self == .svg ? "svg" : "html" }

    /// A full page around the artifact, in the chat's theme; it reports its height to fit the card.
    func page(_ code: String, dark: Bool) -> String {
        let fg = dark ? "#f2f2f2" : "#1a1a1a", bg = dark ? "#1c1c1e" : "#ffffff"
        // Sealed: no network calls, forms, frames or plugins; scripts only inline and from the pinned chart libraries.
        let csp = "default-src 'none'; script-src 'unsafe-inline' https://cdn.jsdelivr.net/npm/mermaid@10.9.1/ https://cdn.jsdelivr.net/npm/vega@5.25.0 https://cdn.jsdelivr.net/npm/vega-lite@5.16.3 https://cdn.jsdelivr.net/npm/vega-embed@6.24.0; style-src 'unsafe-inline'; img-src data:; font-src data:; connect-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'none'; object-src 'none'"
        let head = """
        <meta http-equiv="Content-Security-Policy" content="\(csp)">
        <meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>:root{color-scheme:\(dark ? "dark" : "light")}html,body{margin:0;padding:12px;background:\(bg);color:\(fg);
        font:14px -apple-system,system-ui,sans-serif}svg{max-width:100%;height:auto;display:block;margin:auto}</style>
        <script>function report(){window.webkit.messageHandlers.size.postMessage(document.documentElement.scrollHeight)}
        window.addEventListener('load',()=>{report();new ResizeObserver(report).observe(document.body)})</script>
        """
        switch self {
        case .svg:
            return "<!doctype html><html><head>\(head)</head><body>\(code)</body></html>"
        case .html:
            let lower = code.lowercased()
            if lower.contains("<html") {
                // The agent's own page: the size reporter is added in its head.
                return code.replacingOccurrences(of: "<head>", with: "<head>" + head, options: .caseInsensitive)
            }
            return "<!doctype html><html><head>\(head)</head><body>\(code)</body></html>"
        case .mermaid:
            return """
            <!doctype html><html><head>\(head)
            <script src="https://cdn.jsdelivr.net/npm/mermaid@10.9.1/dist/mermaid.min.js"></script></head>
            <body><pre class="mermaid">\(code.replacingOccurrences(of: "<", with: "&lt;"))</pre>
            <script>mermaid.initialize({startOnLoad:true,theme:'\(dark ? "dark" : "default")'});
            mermaid.run().then(report)</script></body></html>
            """
        case .vega:
            return """
            <!doctype html><html><head>\(head)
            <script src="https://cdn.jsdelivr.net/npm/vega@5.25.0"></script>
            <script src="https://cdn.jsdelivr.net/npm/vega-lite@5.16.3"></script>
            <script src="https://cdn.jsdelivr.net/npm/vega-embed@6.24.0"></script></head>
            <body><div id="v"></div><script>
            vegaEmbed('#v', \(code), {actions:false, theme:'\(dark ? "dark" : "excel")'}).then(report)
              .catch(e=>{document.body.innerText='Chart error: '+e.message;report()});
            </script></body></html>
            """
        }
    }
}

/// A live web view of one artifact, as tall as its content (within limits).
struct ArtifactWebView: NSViewRepresentable {
    let html: String
    @Binding var height: CGFloat
    /// In the full-size viewer: pinch and the zoom controls enlarge the visual.
    var zoom: ZoomController? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "size")
        config.websiteDataStore = .nonPersistent()          // no cookies or storage kept
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        zoom?.attach(view)
        view.loadHTMLString(html, baseURL: nil)
        context.coordinator.loaded = html
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.loaded != html else { return }
        context.coordinator.loaded = html
        view.loadHTMLString(html, baseURL: nil)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: ArtifactWebView
        var loaded = ""
        init(_ parent: ArtifactWebView) { self.parent = parent }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let value = message.body as? Double ?? (message.body as? Int).map(Double.init) else { return }
            DispatchQueue.main.async { self.parent.height = min(max(CGFloat(value) + 4, 80), 900) }
        }

        /// Links the artifact opens go to the browser; the artifact itself never navigates away.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url,
               url.scheme == "https" || url.scheme == "http" {
                NSWorkspace.shared.open(url)
                return decisionHandler(.cancel)
            }
            // Only the artifact's own page (loaded from a string: about:blank); no redirect, form or file.
            decisionHandler(action.request.url?.absoluteString == "about:blank" && action.navigationType == .other ? .allow : .cancel)
        }
    }
}

/// The artifact card: title, preview or code, expand, open in the browser, save.
struct ArtifactCard: View {
    let kind: ArtifactKind
    let code: String
    var file: URL? = nil
    /// Live in the last answer only; older ones wait for a click (each live preview runs a web engine).
    @Environment(\.artifactsLive) private var liveByDefault
    @Environment(\.messageContext) private var messageContext
    @ObservedObject private var pins = ChatPins.shared
    @State private var opened = false
    @State private var height: CGFloat = 260
    @State private var showCode = false
    @State private var expanded = false
    @State private var savedName: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.chatTextSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).foregroundStyle(Color.notchSecondary)
                Text(file?.lastPathComponent ?? kind.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.ink.opacity(0.8))
                    .lineLimit(1)
                Spacer()
                button(showCode ? L("Preview") : L("Code"), showCode ? "eye" : "chevron.left.forwardslash.chevron.right") { showCode.toggle() }
                button(expanded ? L("Reduce") : L("Expand"), expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
                }
                if let context = messageContext {
                    PinButton(pinned: pins.isPinned(ChatPins.key(code: code), in: context.conversation)) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            pins.toggle(kind: kind, code: code, context: context, name: file?.lastPathComponent)
                        }
                    }
                }
                button(L("Full screen in Notch"), "rectangle.expand.vertical") {
                    ArtifactViewer.show(kind: kind, code: code, title: file?.lastPathComponent ?? kind.title)
                }
                if let savedName {
                    Label(L("In Downloads"), systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.notchSuccess)
                        .help(savedName).transition(.opacity)
                } else {
                    button(L("Save to Downloads"), "arrow.down.to.line", action: save)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.ink.opacity(0.06))
            if showCode {
                ScrollView([.horizontal, .vertical]) {
                    Text(CodeHighlighting.render(code, language: kind == .svg ? "html" : kind == .vega ? "json" : kind.rawValue))
                        .font(.system(size: max(11, size - 3), design: .monospaced)).textSelection(.enabled)
                        .padding(12).fixedSize()
                }
                .frame(maxHeight: 320)
            } else if liveByDefault || opened {
                ArtifactWebView(html: kind.page(code, dark: scheme == .dark), height: $height)
                    .frame(height: expanded ? max(height, 600) : min(height, 460))
            } else {
                Button { opened = true } label: {
                    Label(L("Show the preview"), systemImage: "play.rectangle").font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 70)
                }
                .buttonStyle(.notch).foregroundStyle(Color.notchAccent)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.inset))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.ink.opacity(0.1), lineWidth: 1))
    }

    private func button(_ help: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 24, height: 22) }
            .buttonStyle(.notchIcon).foregroundStyle(.ink.opacity(0.65)).help(help).accessibilityLabel(help)
    }

    /// One click, no dialog and nothing opens: the file goes to Downloads and the card says so; the artifact
    /// stays viewable here.
    private func save() {
        guard let url = ArtifactViewer.saveToDownloads(kind: kind, code: code, name: file?.lastPathComponent) else { return }
        withAnimation(.easeOut(duration: 0.2)) { savedName = url.path }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { withAnimation { savedName = nil } }
    }
}

/// .svg and .html files an answer mentions (written by the agent): shown as artifacts under it.
enum ArtifactFiles {
    private static let pattern = try! NSRegularExpression(pattern: #"(?:~|/(?:Users|private|tmp|var|Volumes))[^\s`'"<>()\[\]]*?\.(?:svg|html?)\b"#)

    /// The answer shows a visual as a finished block (```svg, ```mermaid…).
    static func hasInline(_ text: String) -> Bool {
        guard text.contains("```") else { return false }
        return MarkdownBlock.parse(text).contains {
            if case .code(let language, let code) = $0 { return ArtifactKind(language: language, code: code) != nil }
            return false
        }
    }

    /// The last tool of the answer in progress writes a .svg or .html file.
    static func beingWritten(_ tools: [ToolTrace]?) -> ArtifactKind? {
        guard let summary = tools?.last?.summary.lowercased() else { return nil }
        if summary.contains(".svg") { return .svg }
        if summary.contains(".html") { return .html }
        return nil
    }

    static func find(in text: String) -> [URL] {
        let ns = text as NSString
        var seen = Set<String>()
        return pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let path = (ns.substring(with: m.range) as NSString).expandingTildeInPath
            guard !seen.contains(path), FileManager.default.fileExists(atPath: path),
                  ((try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0) ?? 0 < 2_000_000 else { return nil }
            seen.insert(path)
            return URL(fileURLWithPath: path)
        }
    }
}

private struct ArtifactsLiveKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Artifacts of this answer render live (the last answer); others show a button.
    var artifactsLive: Bool {
        get { self[ArtifactsLiveKey.self] }
        set { self[ArtifactsLiveKey.self] = newValue }
    }
}

/// While the agent writes a visual, as in ChatGPT: a card with a light sweeping across a sketch of the result,
/// and the lines written so far. The animation is a single Core Animation layer and stops with the block.
struct ArtifactGenerating: View {
    let kind: ArtifactKind
    let lines: Int
    @State private var sweep = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).foregroundStyle(Color.notchSecondary)
                    .symbolEffect(.pulse, options: .repeating, isActive: !Motion.reduced)
                Text(String(format: L("Creating %@…"), kind.title))
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.ink.opacity(0.8))
                Spacer()
                if lines > 0 {
                    Text(String(format: L("%d lines"), lines)).font(.system(size: 11)).monospacedDigit().foregroundStyle(.ink.opacity(0.5))
                        .contentTransition(.numericText())
                }
            }
            // A sketch of a chart or a diagram, revealed by the moving light.
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(LinearGradient(colors: [Color.notchAccent.opacity(0.22), Color.notchSecondary.opacity(0.22)],
                                             startPoint: .bottom, endPoint: .top))
                        .frame(height: [44, 70, 56, 92, 64, 80][i])
                }
            }
            .frame(height: 100, alignment: .bottom)
            .overlay {
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.4)
                        .offset(x: sweep ? geo.size.width : -geo.size.width * 0.4)
                }
                .blendMode(.plusLighter)
                .clipped()
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.inset))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.notchAccent.opacity(0.5), Color.notchSecondary.opacity(0.5)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        .onAppear {
            guard !Motion.reduced else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { sweep = true }
        }
        .accessibilityLabel(String(format: L("Creating %@…"), kind.title))
    }
}

/// The artifact large, in a Notch window: nothing to open elsewhere. Code, save and close in the toolbar.
@MainActor
enum ArtifactViewer {
    private static var window: NSWindow?

    static func show(file: URL) {
        guard let code = try? String(contentsOf: file, encoding: .utf8) else { return }
        let kind: ArtifactKind = file.pathExtension.lowercased() == "svg" ? .svg : .html
        show(kind: kind, code: code, title: file.lastPathComponent)
    }

    static func show(kind: ArtifactKind, code: String, title: String) {
        present(ArtifactViewerContent(kind: kind, code: code, title: title) { window?.close() }, title: title)
    }

    /// An image of the conversation (attached or generated), full size in Notch's viewer.
    static func show(image url: URL) {
        present(ImageViewerContent(url: url), title: url.lastPathComponent)
    }

    /// A Markdown or text file, read in Notch with the chat's typography.
    static func show(document url: URL) {
        present(DocumentViewerContent(url: url), title: url.lastPathComponent)
    }

    private static func present<Content: View>(_ content: Content, title: String) {
        if let window {
            window.contentView = NSHostingView(rootView: content)
            window.title = title
        } else {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 680),
                             styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
            w.level = .floating
            w.contentView = NSHostingView(rootView: content)
            w.title = title
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Writes the artifact in Downloads under a free name (never replaces a file) and returns it.
    static func saveToDownloads(kind: ArtifactKind, code: String, name: String?) -> URL? {
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return nil }
        let base = ((name ?? "artifact.\(kind.fileExtension)") as NSString).deletingPathExtension
        let ext = kind.fileExtension
        var url = downloads.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = downloads.appendingPathComponent("\(base) \(n).\(ext)"); n += 1 }
        let content = kind == .svg ? code : kind.page(code, dark: false)
        return (try? Data(content.utf8).write(to: url, options: .withoutOverwriting)) != nil ? url : nil
    }
}

private struct DocumentViewerContent: View {
    let url: URL
    @State private var text: String?
    @AppStorage(ChatTypography.key) private var textSize = ChatTypography.standard

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text").foregroundStyle(Color.notchSecondary)
                Text(url.lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                Button { NSWorkspace.shared.open(url) } label: { Label(L("Open with the default app"), systemImage: "arrow.up.forward.app") }
                    .buttonStyle(.notch)
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Label(L("Show in Finder"), systemImage: "folder") }
                    .buttonStyle(.notch)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.leading, 80).padding(.trailing, 14).frame(height: 38)
            Divider()
            ScrollView {
                Group {
                    if let text {
                        if ["md", "markdown"].contains(url.pathExtension.lowercased()) { MarkdownView(text: text) }
                        else { Text(text).font(.system(size: textSize - 1, design: .monospaced)).textSelection(.enabled) }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: ChatTypography.columnWidth(textSize), alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .environment(\.chatTextSize, textSize)
            .environment(\.openURL, InlineLinks.openAction)
        }
        .frame(minWidth: 480, minHeight: 320)
        .background(Color.islandBackground)
        .task(id: url) {
            text = await Task.detached(priority: .userInitiated) {
                (try? String(contentsOf: url, encoding: .utf8)) ?? L("This file could not be read as text.")
            }.value
        }
    }
}

private struct ImageViewerContent: View {
    let url: URL
    @State private var image: NSImage?
    @StateObject private var zoom = ZoomController()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "photo").foregroundStyle(Color.notchSecondary)
                Text(url.lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if let image {
                    Text("\(Int(image.size.width)) × \(Int(image.size.height))")
                        .font(.system(size: 11)).foregroundStyle(.ink.opacity(0.6))
                }
                Spacer()
                if image != nil { ZoomControls(zoom: zoom) }
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Label(L("Show in Finder"), systemImage: "folder")
                }
                .buttonStyle(.notch)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.leading, 80).padding(.trailing, 14).frame(height: 38)
            Divider()
            Group {
                if let image {
                    // Pinch, ⌘-scroll or double-click to zoom; drag or scroll to move.
                    ZoomableImage(image: image, zoom: zoom)
                        .help(L("Pinch or ⌘-scroll to zoom, double-click to switch between fitted and actual size, drag to move"))
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 480, minHeight: 320)
        .background(Color.islandBackground)
        .task(id: url) {
            image = await Task.detached(priority: .userInitiated) { NSImage(contentsOf: url) }.value
        }
    }
}

private struct ArtifactViewerContent: View {
    let kind: ArtifactKind
    let code: String
    let title: String
    let close: () -> Void
    @State private var height: CGFloat = 400
    @StateObject private var zoom = ZoomController()
    @State private var showCode = false
    @State private var saved = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: kind.symbol).foregroundStyle(Color.notchSecondary)
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                if !showCode { ZoomControls(zoom: zoom, canFit: false) }
                Button { showCode.toggle() } label: {
                    Label(showCode ? L("Preview") : L("Code"), systemImage: showCode ? "eye" : "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(.notch)
                Button {
                    saved = ArtifactViewer.saveToDownloads(kind: kind, code: code, name: title) != nil
                } label: {
                    Label(saved ? L("In Downloads") : L("Save to Downloads"), systemImage: saved ? "checkmark.circle.fill" : "arrow.down.to.line")
                }
                .buttonStyle(.notch).foregroundStyle(saved ? Color.notchSuccess : .ink)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.leading, 80).padding(.trailing, 14).frame(height: 38)
            Divider()
            if showCode {
                ScrollView([.horizontal, .vertical]) {
                    Text(CodeHighlighting.render(code, language: kind == .svg ? "html" : kind == .vega ? "json" : kind.rawValue))
                        .font(.system(size: 12, design: .monospaced)).textSelection(.enabled).padding(16).fixedSize()
                }
            } else {
                ArtifactWebView(html: kind.page(code, dark: scheme == .dark), height: $height, zoom: zoom)
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        .background(Color.islandBackground)
    }
}
