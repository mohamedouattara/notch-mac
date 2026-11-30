import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Usage of both subscriptions side by side: for each agent, its 5-hour and weekly windows (share, bar, time left
/// and reset time), its plan, credits or unused reset, and the page where resets are used. Tokens used in Notch
/// since launch are folded at the bottom.
struct ModelUsageView: View {
    /// Agent in use in the chat.
    var selected: AIAgent = .claudeCode
    /// The open conversation, for its consumption.
    var messages: [ChatMessage] = []
    @ObservedObject private var usage = ModelUsage.shared
    @State private var showTokens = false
    @AppStorage(UIMode.key) private var mode = UIMode.simple
    /// Simple mode: the technical view opened from "Technical details".
    @State private var details = false

    var body: some View {
        if mode == .simple && !details {
            SimpleUsageView(selected: selected, details: $details)
        } else {
            advanced
        }
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Subscription usage")).font(.system(size: 15, weight: .semibold))
                    Text(summary).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { usage.refreshNow() } label: {
                    Label(usage.refreshing ? L("Refreshing…") : L("Refresh"), systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .disabled(usage.refreshing)
                .help(L("Codex: read again from its logs. Claude: one tiny Haiku request returns the current windows."))
            }
            UsageBars(selected: selected)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.6)))
            HStack(alignment: .top, spacing: 12) {
                ForEach(AIAgent.chatAgents) { agent in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if let icon = AppIcons.icon(agent.appBundle) { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }
                            Text(agent.title).font(.system(size: 12, weight: .semibold))
                        }
                        resetInfo(agent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Menu { UsageDisplayMenu() } label: { Label(L("Header display"), systemImage: "slider.horizontal.3") }
                .menuStyle(.borderlessButton).fixedSize().font(.system(size: 11))
                        conversationUse
            DisclosureGroup(isExpanded: $showTokens) { tokens.padding(.top, 6) } label: {
                Text(L("Tokens used in Notch since launch")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 560)
        .tint(Color.notchAccent)
        .onAppear { usage.refreshFromDisk() }
    }

    /// "Claude 67 % · Codex 16 % of the 5-hour window": the overall state in one line.
    private var summary: String {
        AIAgent.chatAgents.compactMap { agent -> String? in
            guard let short = usage.windows(agent).first(where: \.isShort), let f = short.fraction else { return nil }
            return (agent == .claudeCode ? "Claude" : "Codex") + " \(Int((f * 100).rounded())) %"
        }.joined(separator: " · ") + " " + L("of the 5-hour window")
    }

    /// What this conversation cost: tokens, share from the cache, heaviest answer, answers that drained the limit.
    @ViewBuilder private var conversationUse: some View {
        let turns = messages.compactMap(\.tokens).filter { $0.total > 0 }
        if !turns.isEmpty {
            let input = turns.reduce(0) { $0 + $1.input }, cached = turns.reduce(0) { $0 + $1.cached }
            let output = turns.reduce(0) { $0 + $1.output }
            let heaviest = turns.max { $0.total < $1.total }!
            let alerts = messages.filter { $0.tokenAlert != nil }.count
            VStack(alignment: .leading, spacing: 4) {
                Label(L("This conversation"), systemImage: "chart.pie").font(.system(size: 12, weight: .semibold))
                Text(String(format: L("%d answers · %@ tokens · %d %% read from the cache · heaviest answer %@"), turns.count,
                            (input + output).formatted(.number.notation(.compactName)),
                            input > 0 ? Int((Double(cached) / Double(input) * 100).rounded()) : 0,
                            heaviest.total.formatted(.number.notation(.compactName))))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                if alerts > 0 {
                    Label(String(format: L("%d answers used much more than usual: the cache was lost"), alerts), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11)).foregroundStyle(Color.notchWarning)
                }
            }
        }
    }

    @ViewBuilder private var tokens: some View {
        if usage.counts.isEmpty {
            Text(L("Usage appears after the first model response.")).font(.caption).foregroundStyle(.secondary)
        }
        ForEach(usage.counts.keys.sorted { ($0.agent.rawValue, $0.name) < ($1.agent.rawValue, $1.name) }) { model in
            if let counts = usage.counts[model] {
                HStack {
                    Text((model.agent == .claudeCode ? "Claude · " : "Codex · ") + (model.name.isEmpty ? L("Default model") : model.name))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text(String(format: L("%@ input · %@ output · %@ cached"),
                                counts.input.formatted(), counts.output.formatted(), counts.cached.formatted()))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Resets and credits: what the CLIs expose, and the provider page where a reset is used.
    @ViewBuilder private func resetInfo(_ agent: AIAgent) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if agent == .claudeCode {
                switch usage.claudeUnusedReset {
                case true?: Label(L("An unused limit reset is available"), systemImage: "gift").foregroundStyle(Color.notchSuccess)
                case false?: Label(L("No unused limit reset"), systemImage: "gift")
                case nil: Label(L("Reset balance: not reported by Claude Code"), systemImage: "gift")
                }
            } else if let plan = usage.codexPlan {
                Label([plan.plan.map { L("Plan") + " " + $0.capitalized }, plan.credits.map { String(format: L("Credits: %@"), $0) }]
                        .compactMap { $0 }.joined(separator: " · "), systemImage: "creditcard")
            }
            Link(destination: URL(string: agent == .codex ? "https://chatgpt.com/codex/settings/usage" : "https://claude.ai/settings/usage")!) {
                Label(L("Manage usage and resets"), systemImage: "arrow.up.right.square")
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func window(_ value: String) -> String {
        switch value {
        case "300", "five_hour": L("5-hour window")
        case "10080", "seven_day": L("Weekly window")
        case "seven_day_sonnet": L("Weekly · Sonnet")
        case "seven_day_opus": L("Weekly · Opus")
        case "":
            L("Current window")
        default:
            if let minutes = Int(value) { String(format: L("%d-minute window"), minutes) }
            else { value.replacingOccurrences(of: "_", with: " ") }
        }
    }
}

/// Brings forward the Chrome tab the agent is using instead of opening the page again in a new tab.
@MainActor
enum ChromeTabs {
    static func show(_ url: URL) {
        if focus(url) { return }
        NSWorkspace.shared.open(url)   // the tab was closed, or Chrome is not the browser in use
    }

    /// The tab whose address is this page (ignoring a final slash and the fragment): selected, its window in front.
    private static func focus(_ url: URL) -> Bool {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").first != nil else { return false }
        func key(_ s: String) -> String {
            var t = s.components(separatedBy: "#").first ?? s
            while t.hasSuffix("/") { t.removeLast() }
            return t
        }
        let wanted = key(url.absoluteString).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        on norm(u)
            set AppleScript's text item delimiters to "#"
            set u to text item 1 of u
            set AppleScript's text item delimiters to ""
            repeat while u ends with "/"
                set u to text 1 thru -2 of u
            end repeat
            return u
        end norm
        tell application "Google Chrome"
            repeat with w in windows
                set i to 0
                repeat with t in tabs of w
                    set i to i + 1
                    if my norm(URL of t) is "\(wanted)" then
                        set active tab index of w to i
                        set index of w to 1
                        activate
                        return "ok"
                    end if
                end repeat
            end repeat
        end tell
        return "none"
        """
        var error: NSDictionary?
        return NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue == "ok"
    }
}

/// The page the agent is using in the browser, in its answer: the user follows along without switching to Chrome.
/// Updated after each action of the agent (no polling); "Live" while the answer runs.
struct BrowserViewCard: View {
    let view: BrowserView
    let live: Bool
    @State private var image: NSImage?

    private var host: String? { view.page.flatMap { URL(string: $0)?.host() } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "macwindow.and.cursorarrow").foregroundStyle(ToolTint.browser)
                Text(view.title?.isEmpty == false ? view.title! : (host ?? L("Browser")))
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if let host, view.title?.isEmpty == false {
                    Text(host).font(.system(size: 11)).foregroundStyle(.ink.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 6)
                if live {
                    Label(L("Live"), systemImage: "circle.fill")
                        .labelStyle(.titleAndIcon).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ToolTint.browser)
                        .symbolEffect(.pulse, options: .repeating, isActive: !Motion.reduced)
                }
                if let page = view.page, let url = URL(string: page) {
                    Button { ChromeTabs.show(url) } label: { Image(systemName: "arrow.up.right.square") }
                        .buttonStyle(.plain).foregroundStyle(.ink.opacity(0.6))
                        .help(L("Show this tab in Chrome"))
                        .accessibilityLabel(L("Show this tab in Chrome"))
                }
            }
            .padding(.horizontal, 10).frame(height: 30)
            Divider()
            Button { ArtifactViewer.show(image: view.url) } label: {
                Group {
                    if let image { Image(nsImage: image).resizable().scaledToFit() }
                    else { Color.clear.frame(height: 120) }
                }
                .frame(maxWidth: .infinity, maxHeight: 260, alignment: .top)
                .clipped()
            }
            .buttonStyle(.plain)
            .help(L("See the page full size"))
            .accessibilityLabel(String(format: L("Page seen by the agent: %@"), view.title ?? view.page ?? ""))
        }
        .frame(maxWidth: 480)
        .background(.ink.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ToolTint.browser.opacity(0.35), lineWidth: 1))
        .task(id: view.date) {
            let url = view.url
            image = await Task.detached(priority: .utility) { () -> NSImage? in
                guard let cg = ChatImage.thumbnail(url, maxPixel: 1000) else { return nil }
                return NSImage(cgImage: cg, size: .zero)
            }.value
        }
    }
}

struct ChatImagePreview: View {
    let artifact: ChatImage
    @Environment(\.messageContext) private var messageContext
    @ObservedObject private var pins = ChatPins.shared
    @State private var saving = false
    @State private var saveError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { ArtifactViewer.show(image: artifact.url) } label: {
                ChatImageView(url: artifact.url)
                    .frame(maxWidth: 480).frame(height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .help(String(format: L("Open %@"), artifact.name))
            .accessibilityLabel(String(format: L("Open %@"), artifact.name))
            HStack(spacing: 12) {
                Button { ArtifactViewer.show(image: artifact.url) } label: {
                    Label(artifact.name, systemImage: "arrow.up.right.square").lineLimit(1)
                }
                Spacer(minLength: 4)
                if let context = messageContext {
                    Button { pins.toggle(image: artifact.url, context: context) } label: {
                        let pinned = pins.isPinned(artifact.url.path, in: context.conversation)
                        Label(pinned ? L("Pinned") : L("Pin"), systemImage: pinned ? "pin.fill" : "pin")
                            .foregroundStyle(pinned ? Color.notchAccent : .primary)
                    }
                }
                Button(action: download) {
                    Label(L("Download"), systemImage: "arrow.down.to.line")
                }
                .disabled(saving)
            }
            .font(.caption).buttonStyle(.plain)
            .frame(maxWidth: 480)
            if saveError {
                Label(L("Could not save the generated image."), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Color.notchWarning)
            }
        }
    }

    private func download() {
        let source = artifact.url
        let panel = NSSavePanel()
        panel.nameFieldStringValue = artifact.name
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        if let type = UTType(filenameExtension: source.pathExtension) { panel.allowedContentTypes = [type] }
        saving = true
        saveError = false
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { saving = false; return }
            Task {
                let saved = await Task.detached(priority: .userInitiated) {
                    do {
                        try Data(contentsOf: source).write(to: destination, options: .atomic)
                        return true
                    } catch {
                        return false
                    }
                }.value
                saving = false
                saveError = !saved
            }
        }
    }
}

private struct ChatImageView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let image = NSImageView()
        // A vector image has a small nominal size: let it fill the frame.
        let vector = ChatImage.isSVG(url)
        image.imageScaling = vector ? .scaleProportionallyUpOrDown : .scaleProportionallyDown
        image.image = vector ? ChatImage.thumbnail(url, maxPixel: 1600, opaque: true).map { NSImage(cgImage: $0, size: .zero) }
                             : NSImage(contentsOf: url)
        if vector {
            image.wantsLayer = true
            image.layer?.backgroundColor = NSColor.white.cgColor   // SVG drawings assume a white page
        }
        image.animates = url.pathExtension.lowercased() == "gif" && !Motion.reduced
        return image
    }

    func updateNSView(_ view: NSImageView, context: Context) {}
    static func dismantleNSView(_ view: NSImageView, coordinator: ()) { view.animates = false }
}
